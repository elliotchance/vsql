module vsql

// ISO/IEC 9075-2:2023, 7.13, <group by clause>
//
// This file contains GROUP BY, which puts the rows into groups.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.17.14, Grouped tables

struct GroupOperation {
	// select_exprs has the SELECT expressions of the query, with and without
	// aggregate functions, such as "a, count(*)".
	//
	// It only works with []DerivedColumn because other forms of SelectList are
	// impossible to use with GROUP BY.
	select_exprs []DerivedColumn
	// group_exprs has the grouping columns of the GROUP BY, such as "a". The
	// standard permits only column references in a GROUP BY (see
	// grouping_element_list), so they are Identifiers.
	group_exprs []Identifier
	// having is also used to find aggregate functions that need to be calculated
	// for each group, such as "COUNT(*)" in "HAVING COUNT(*) > 1".
	having ?BooleanValueExpression

	params  map[string]Value
	columns Columns
	tables  map[string]&Table
mut:
	conn &Connection
	// sort_keys is the ORDER BY of the query, which can also use aggregate
	// functions that are not in the select list.
	sort_keys []SortSpecification
	// result_columns are the names of the select list, which a sort key can use.
	result_columns map[string][]ValueExpression
	// order sorts the groups by the grouping columns (see group_rows). It is
	// none without a GROUP BY.
	order ?&OrderOperation
	// stats are counted when the step runs, see StepStats.
	stats StepStats
	// kept_aggregates are the aggregate functions that the next execute uses
	// (see compiled_can_be_kept). It is none until then.
	kept_aggregates ?[]GroupAggregate
}

fn (o &GroupOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &GroupOperation) connection() &Connection {
	return o.conn
}

fn new_group_operation(select_exprs []DerivedColumn, group_exprs []Identifier, having ?BooleanValueExpression, params map[string]Value, mut conn Connection, tables map[string]&Table) !&GroupOperation {
	mut columns := []Column{}

	for expr in group_exprs {
		column := group_column(expr, tables)!
		check_grouping_operand(mut conn, column.typ, 'column ${requote_identifier(expr.sub_entity_name)} in GROUP BY')!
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

	return conn.own_operation(&GroupOperation{select_exprs, group_exprs, having, params, columns, tables, conn, [], map[string][]ValueExpression{}, none, StepStats{}, none})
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

// aggregates are the aggregate functions of the select list, HAVING and ORDER
// BY. A kept plan keeps them for the next time that it runs (see
// kept_aggregates).
fn (mut o GroupOperation) aggregates() ![]GroupAggregate {
	aggregates, can_be_kept := o.compile_aggregates()!
	if can_be_kept {
		o.kept_aggregates = aggregates
	}

	return aggregates
}

// compile_aggregates compiles the select list, HAVING and ORDER BY. It returns
// their aggregate functions, and whether a kept plan can keep them (see
// compiled_can_be_kept).
fn (o &GroupOperation) compile_aggregates() !([]GroupAggregate, bool) {
	warnings := o.conn.warning_count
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

	return agg_c.aggregates, agg_c.compiled_can_be_kept(warnings)
}

// only_counts is true when each aggregate function is COUNT(*) without a
// FILTER. Then the result is only the number of rows (see execute_count). A
// GROUP BY uses a column, so Plan.count_rows_in_scan does not call this for one.
fn (o &GroupOperation) only_counts() !bool {
	aggregates, _ := o.compile_aggregates()!
	if aggregates.len == 0 {
		return false
	}
	for aggregate in aggregates {
		f := aggregate.func
		if f !is AggregateFunctionCount {
			return false
		}
		if (f as AggregateFunctionCount).filter != none {
			return false
		}
	}

	return true
}

// execute_count is execute for count rows, when only_counts is true. It does
// not need the rows, because each aggregate function is the number of rows.
fn (mut o GroupOperation) execute_count(count int) ![]Row {
	mut row := new_row(map[string]Value{})
	aggregates := o.kept_aggregates or { o.aggregates()! }
	for aggregate in aggregates {
		row.data.set(aggregate.key, new_integer_value(count))
	}

	return [row]
}

fn (mut o GroupOperation) execute(rows []Row) ![]Row {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}

	// Create the grouped sets.
	sets := o.group_rows(rows)!

	// Each set makes one row. An empty set (possible only without a GROUP BY)
	// has no row for the aggregate results, so it gets a new row.
	//
	// vsql copies the data, because it adds the aggregate results to it below.
	// Without a copy, set[0] has the same map. When the map grows, set[0] can
	// lose its values before the next aggregate function reads them.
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

	// Calculate the aggregate functions. An expression can have more than one
	// aggregate function (such as "MIN(x) * AVG(x)"). The row keeps each
	// result, so that the evaluation of the expression can use it. The HAVING
	// and ORDER BY can also use aggregate functions that are not in the select
	// list.
	//
	// The argument source of each aggregate function is the rows of the
	// group, or the rows for which its <filter clause> is True (see
	// filter_rows). COUNT(*) is the number of rows. All other functions use the
	// values of their argument.
	//
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 1.d, 4.b and 5
	aggregates := o.kept_aggregates or { o.aggregates()! }

	mut null_eliminated := false
	// Aggregate functions with the same key have the same result (see
	// aggregate_key), so vsql calculates it one time.
	mut calculated := map[string]bool{}
	for group_aggregate in aggregates {
		key := group_aggregate.key
		if key in calculated {
			continue
		}
		calculated[key] = true
		aggregate := group_aggregate.func
		for i, group in sets {
			match aggregate {
				AggregateFunctionCount {
					set := filter_rows(mut c, aggregate.filter, group)!
					final_rows[i].data.set(key, new_integer_value(set.len))
				}
				JsonArrayAggregate {
					set := filter_rows(mut c, aggregate.filter, group)!
					final_rows[i].data.set(key, aggregate.eval(mut c, set)!)
				}
				JsonObjectAggregate {
					set := filter_rows(mut c, aggregate.filter, group)!
					final_rows[i].data.set(key, aggregate.eval(mut c, set)!)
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

					// ARG_MIN and ARG_MAX remove a row if its key is NULL,
					// but not if only its value is NULL (V405-07 and
					// V405-08).
					if aggregate.function_name in arg_extreme_functions {
						key_arg := aggregate.args[1].compile(mut c)!
						mut values := []Value{}
						mut keys := []Value{}
						for row in set {
							k := key_arg.eval(mut o.conn, row, o.params)!
							if k.is_null {
								null_eliminated = true
								continue
							}
							values << arg.eval(mut o.conn, row, o.params)!
							keys << k
						}

						final_rows[i].data.set(key, eval_arg_extreme(o.conn, aggregate.function_name,
							values, keys, arg.typ)!)
						continue
					}

					// A binary set function removes a row if one of its two
					// values is NULL (GR 8.a).
					if aggregate.args.len == 2 {
						arg2 := aggregate.args[1].compile(mut c)!
						mut ys := []Value{}
						mut xs := []Value{}
						for row in set {
							y := arg.eval(mut o.conn, row, o.params)!
							x := arg2.eval(mut o.conn, row, o.params)!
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
						value := arg.eval(mut o.conn, row, o.params)!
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
// which are only column references. There is no ROLLUP, CUBE, GROUPING SETS or
// empty grouping set (T431), and no GROUP BY DISTINCT (T434).
fn (mut p Parser) grouping_element_list() ![]Identifier {
	mut list := []Identifier{}
	list << p.column_reference()!
	for p.accept(token_operator_comma) {
		list << p.column_reference()!
	}

	return list
}
