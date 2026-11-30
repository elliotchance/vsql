module vsql

// ISO/IEC 9075-2:2023, 7.13, <group by clause>
//
// Specify a grouped table derived by the application of the <group by clause>
// to the result of the previously specified clause.
//
// The concept is described by:
//
// ISO/IEC 9075-2:2023, 4.17.14, Grouped tables

struct GroupOperation {
	// select_exprs contains the original SELECT expressions, both the aggregate
	// and non-aggrgate expressions, such as "a, count(*)".
	//
	// It only works with []DerivedColumn because other forms of SelectList are
	// impossible to use with GROUP BY.
	select_exprs []DerivedColumn
	// group_exprs contains the expressions for the GROUP BY itself, such as
	// "a".
	//
	// The SQL standard doesn't actually allow anything other than a identifer
	// to be used in GROUP BY expressions, but well keep them as []Identifier
	// because it's easier.
	group_exprs []Identifier
	// having is also used to find aggregate functions that need to be calculated
	// for each group, such as "COUNT(*)" in "HAVING COUNT(*) > 1".
	having ?BooleanValueExpression

	params  map[string]Value
	columns Columns
	tables  map[string]&Table
mut:
	conn &Connection
	// sort_keys is the ORDER BY of the query, which may also use aggregate
	// functions that aren't in the select list.
	sort_keys []SortSpecification
	// result_columns are the names of the select list, which a sort key can use.
	result_columns map[string][]ValueExpression
}

fn new_group_operation(select_exprs []DerivedColumn, group_exprs []Identifier, having ?BooleanValueExpression, params map[string]Value, mut conn Connection, tables map[string]&Table) !&GroupOperation {
	mut columns := []Column{}

	for expr in group_exprs {
		column := group_column(expr, tables)!
		check_grouping_operand(column.typ, 'column ${requote_identifier(expr.sub_entity_name)} in GROUP BY')!
		columns << column
	}

	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
	}
	for expr in select_exprs {
		compiled_expr := expr.expr.compile(mut c)!
		if compiled_expr.contains_agg {
			columns << Column{
				name:     Identifier{
					custom_id:  expr.expr.pstr(params)
					custom_typ: compiled_expr.typ
				}
				typ:      compiled_expr.typ
				not_null: false
			}
		}
	}

	return &GroupOperation{select_exprs, group_exprs, having, params, columns, tables, conn, [], map[string][]ValueExpression{}}
}

// group_column finds the column for a GROUP BY expression in the tables of the
// FROM clause. A qualified name (such as "b.x") must match the table name.
//
// ISO/IEC 9075-2:2023, 7.13, <group by clause>, Syntax Rules, 1
fn group_column(expr Identifier, tables map[string]&Table) !Column {
	// An unqualified column name must only be in one of the tables.
	//
	// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 9.a.ii.2
	if expr.entity_name == '' {
		mut tables_with_column := map[string]bool{}
		for _, table in tables {
			if _ := table.column(expr.sub_entity_name) {
				tables_with_column[table.name.id()] = true
			}
		}
		if tables_with_column.len > 1 {
			return sqlstate_42702(expr.sub_entity_name)
		}
	}

	for _, table in tables {
		if expr.entity_name != '' && expr.entity_name != table.name.entity_name
			&& expr.entity_name != table.name.sub_entity_name {
			continue
		}

		if column := table.column(expr.sub_entity_name) {
			return column
		}
	}

	return sqlstate_42703(Identifier{}, expr.sub_entity_name) // column does not exist
}

fn (o &GroupOperation) str() string {
	return 'GROUP BY (${o.columns()})'
}

fn (o &GroupOperation) columns() Columns {
	return o.columns
}

fn (mut o GroupOperation) execute(rows []Row) ![]Row {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}

	// Create the grouped sets.
	mut sets := [][]Row{}

	// Without a GROUP BY the whole table is a single group, even if it has no
	// rows. For example, "SELECT COUNT(*) FROM t" must always return one row.
	if rows.len > 0 || o.group_exprs.len == 0 {
		sets << []Row{}
	}

	for row in rows {
		if sets[sets.len - 1].len == 0 {
			sets[sets.len - 1] << row
			continue
		}

		mut equal := true
		for expr in o.group_exprs {
			left := expr.compile(mut c)!.run(mut o.conn,
				sets[sets.len - 1][sets[sets.len - 1].len - 1], o.params)!
			right := expr.compile(mut c)!.run(mut o.conn, row, o.params)!

			if left.is_null && right.is_null {
				continue
			}

			cmp := compare(o.conn, left, right)!
			if cmp != .is_equal {
				equal = false
				break
			}
		}

		if equal {
			sets[sets.len - 1] << row
		} else {
			sets << [row]
		}
	}

	// Each set will produce one row. An empty set (only possible without a GROUP
	// BY) has no row to store the aggregate results in.
	//
	// The data is cloned because the aggregate results are added to it below.
	// Otherwise the map would be shared with set[0], and growing it can lose
	// the values of set[0] before the next aggregate function reads them.
	mut final_rows := []Row{}
	for set in sets {
		final_rows << if set.len > 0 {
			Row{
				data: set[0].data.clone()
			}
		} else {
			new_row(map[string]Value{})
		}
	}

	// Perform the aggregations functions. An expression may contain several
	// aggregate functions (such as "MIN(x) * AVG(x)"), each result is stored in
	// the row so that it can be used when the expression is evaluated. The
	// HAVING and ORDER BY may also use aggregate functions that are not in the
	// select list.
	// The argument source of each aggregate function is the set of rows of the
	// group, or only the rows that its <filter clause> is True for (see
	// filter_rows). COUNT(*) is the number of rows, and any other function is
	// applied to the values of its argument.
	//
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 1.d, 4.b and 5
	mut agg_c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	for expr in o.select_exprs {
		expr.expr.compile(mut agg_c)!
	}
	if having := o.having {
		having.compile(mut agg_c)!
	}
	agg_c.result_columns = o.result_columns.clone()
	for spec in o.sort_keys {
		spec.expr.compile(mut agg_c)!
	}

	mut null_eliminated := false
	for aggregate in agg_c.aggregates {
		key := aggregate.pstr(o.params)
		for i, group in sets {
			match aggregate {
				AggregateFunctionCount {
					set := filter_rows(mut c, aggregate.filter, group)!
					final_rows[i].data.set(key, new_integer_value(set.len))
				}
				ListaggSetFunction {
					set := filter_rows(mut c, aggregate.filter, group)!
					value, eliminated := aggregate.eval(mut c, set)!
					if eliminated {
						null_eliminated = true
					}
					final_rows[i].data.set(key, value)
				}
				OrderedSetFunction {
					set := filter_rows(mut c, aggregate.filter, group)!
					value, eliminated := aggregate.eval(mut c, final_rows[i], set)!
					if eliminated {
						null_eliminated = true
					}
					final_rows[i].data.set(key, value)
				}
				RoutineInvocation {
					set := filter_rows(mut c, aggregate.filter, group)!
					arg := aggregate.args[0].compile(mut c)!

					// A row of ARG_MIN or ARG_MAX is eliminated if its key is
					// NULL, but not if only its value is (V405-07 and V405-08).
					if aggregate.function_name in arg_extreme_functions {
						key_arg := aggregate.args[1].compile(mut c)!
						mut values := []Value{}
						mut keys := []Value{}
						for row in set {
							k := key_arg.run(mut o.conn, row, o.params)!
							if k.is_null {
								null_eliminated = true
								continue
							}
							values << arg.run(mut o.conn, row, o.params)!
							keys << k
						}

						final_rows[i].data.set(key, eval_arg_extreme(o.conn, aggregate.function_name,
							values, keys, arg.typ)!)
						continue
					}

					// A row of a binary set function is eliminated if either of its
					// values is NULL (GR 8.a).
					if aggregate.args.len == 2 {
						arg2 := aggregate.args[1].compile(mut c)!
						mut ys := []Value{}
						mut xs := []Value{}
						for row in set {
							y := arg.run(mut o.conn, row, o.params)!
							x := arg2.run(mut o.conn, row, o.params)!
							if y.is_null || x.is_null {
								null_eliminated = true
								continue
							}
							ys << y
							xs << x
						}

						typ := binary_set_function_type(aggregate.function_name, [
							arg.typ,
							arg2.typ,
						])
						final_rows[i].data.set(key, eval_binary_set_function(mut o.conn, aggregate.function_name,
							ys, xs, typ)!)
						continue
					}

					mut values := []Value{}
					for row in set {
						value := arg.run(mut o.conn, row, o.params)!
						if value.is_null {
							null_eliminated = true
						}
						values << value
					}

					if aggregate.distinct {
						values = distinct_values(mut o.conn, values, arg.typ)!
					}

					final_rows[i].data.set(key, eval_set_function(mut o.conn, aggregate.function_name,
						values, arg.typ)!)
				}
			}
		}
	}

	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 7.a
	if null_eliminated {
		o.conn.add_warning(sqlstate_01003())
	}

	return final_rows
}

// grouping_element_list is the <grouping element>s of a <group by clause>,
// which are only column references. There's no ROLLUP, CUBE, GROUPING SETS or
// empty grouping set (T431), and no GROUP BY DISTINCT (T434).
fn (mut p Parser) grouping_element_list() ![]Identifier {
	mut list := []Identifier{}
	list << p.column_reference()!
	for p.accept(token_operator_comma) {
		list << p.column_reference()!
	}

	return list
}
