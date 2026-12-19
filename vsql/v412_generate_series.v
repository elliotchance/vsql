module vsql

// V412: GENERATE_SERIES.
//
// GENERATE_SERIES(start, stop [, step]) is a table in FROM with one row for
// each value from start to stop (inclusive). Each value is the value before it
// plus step (1 by default). It is a table function of PostgreSQL and DuckDB.
// The table functions of the standard (T326) are different, and use
// "TABLE (...)".
//
// It is not LATERAL. The arguments cannot refer to the other tables of the
// same FROM. But they can refer to the columns of an outer query.

// TableFunction is a function call in FROM, such as "GENERATE_SERIES(1, 3)".
// They are GENERATE_SERIES, EXPLAIN (see ExplainOperation) and READ_DIR (see
// v416_file_functions.v).
struct TableFunction {
	name Identifier
	args []ValueExpression
}

fn (e TableFunction) pstr(params map[string]Value) string {
	return '${e.name}(${e.args.map(it.pstr(params)).join(', ')})'
}

// table_function_plan plans a function in FROM, such as GENERATE_SERIES(1, 3)
// AS t (n). Without a correlation name, the range variable has the name of the
// function.
//
// It is @[manualfree], because the plan owns the subplan (see
// add_correlation_plan), and -autofree must not free it.
@[manualfree]
fn table_function_plan(mut plan Plan, f TableFunction, correlation Correlation, params map[string]Value, mut conn Connection) !Table {
	if f.name.entity_name == 'EXPLAIN' {
		if f.args.len != 1 {
			return sqlstate_42883('function does not exist: EXPLAIN with ${f.args.len} arguments')
		}
		table_name := if correlation.name.sub_entity_name != '' {
			correlation.name
		} else {
			new_column_identifier('EXPLAIN')!
		}
		// The function is manualfree, and the plan has its own copy of the
		// name.
		defer {
			$if autofree {
				drop_identifier(&table_name)
			}
		}
		operation := new_explain_operation(f.args[0], params, conn)
		return add_correlation_plan(mut plan, table_name, &Plan{
			operations: [PlanOperation(operation)]
		}, correlation, params, mut conn)!
	}
	operation := match f.name.entity_name {
		'GENERATE_SERIES' {
			PlanOperation(new_generate_series_operation(f.args, params, mut conn)!)
		}
		'READ_DIR' {
			PlanOperation(new_read_dir_operation(f.args, params, mut conn)!)
		}
		else {
			// The function is manualfree, so it frees the texts.
			name := f.name.str()
			message := 'table function does not exist: ${name}'
			e := sqlstate_42883(message)
			unsafe {
				free_unfreed_string(name)
				free_unfreed_string(message)
			}
			return e
		}
	}

	if conn.flagging {
		// Not an if expression, because it would copy the constant, and the
		// function is manualfree.
		if f.name.entity_name == 'READ_DIR' {
			conn.flag(vsql_read_dir)
		} else {
			conn.flag(vsql_generate_series)
		}
	}

	table_name := if correlation.name.sub_entity_name != '' {
		correlation.name
	} else {
		new_column_identifier(f.name.entity_name)!
	}
	// The function is manualfree, and the plan has its own copy of the name.
	defer {
		$if autofree {
			drop_identifier(&table_name)
		}
	}

	return add_correlation_plan(mut plan, table_name, &Plan{
		operations: [operation]
	}, correlation, params, mut conn)!
}

struct GenerateSeriesOperation {
	args   []ValueExpression
	params map[string]Value
	typ    Type
	// step_typ is the type that vsql casts the step to. It is the type of the
	// column for a number, or the type of the interval for a datetime.
	step_typ Type
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &GenerateSeriesOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &GenerateSeriesOperation) connection() &Connection {
	return o.conn
}

// table_function_compiler compiles the arguments of a table function, which
// cannot contain NEXT VALUE FOR. clause is the table function.
fn table_function_compiler(conn &Connection, params map[string]Value, clause Clause) Compiler {
	return Compiler{
		conn:              conn
		params:            params
		clause:            clause
		aggregation_query: values_aggregation_query(conn)
	}
}

// new_generate_series_operation finds the type of the column from the
// arguments. For numbers, it is the combined type of all of the arguments
// (9.5), which must be exact. Thus, GENERATE_SERIES(1, 2, 0.5) is a NUMERIC.
// For a DATE or a TIMESTAMP, the step is necessary and must be an interval.
// The column has the type of the datetime plus the interval.
fn new_generate_series_operation(args []ValueExpression, params map[string]Value, mut conn Connection) !&GenerateSeriesOperation {
	mut c := table_function_compiler(conn, params, .generate_series)
	// The capacity, because -autofree does not free the buffer that an array
	// outgrows.
	mut types := []Type{cap: args.len}
	for arg in args {
		compiled := arg.compile(mut c)!
		check_no_aggregate(compiled.contains_agg, 'GENERATE_SERIES')!
		types << compiled.typ
	}

	// The error is made only when it is returned, because -autofree does not
	// free an error that is not returned.
	series := generate_series_types(types) or {
		listed := types_str(types, ', ')
		return sqlstate_42883('function does not exist: GENERATE_SERIES(${listed})')
	}
	typ := series.typ

	return &GenerateSeriesOperation{args, params, Type{ typ: typ.typ, size: typ.size, scale: typ.scale }, series.step_typ, conn, StepStats{}}
}

// GenerateSeriesTypes is the type of the values and of the step of
// GENERATE_SERIES.
struct GenerateSeriesTypes {
	typ      Type
	step_typ Type
}

// generate_series_types is the types for the types of the arguments of
// GENERATE_SERIES, or none if the function does not exist for them.
fn generate_series_types(types []Type) ?GenerateSeriesTypes {
	if types.len < 2 || types.len > 3 {
		return none
	}

	mut typ := combine_types(types[0], types[1]) or { return none }
	mut step_typ := typ
	if typ.typ.is_number() {
		if types.len == 3 {
			typ = combine_types(typ, types[2]) or { return none }
			step_typ = typ
		}
		if typ.typ !in [.is_smallint, .is_integer, .is_bigint, .is_numeric, .is_decimal] {
			return none
		}
	} else if typ.typ in [.is_date, .is_timestamp_without_time_zone, .is_timestamp_with_time_zone] {
		if types.len != 3 || !types[2].typ.is_interval() {
			return none
		}
		typ = datetime_plus_interval_type(typ, types[2]) or { return none }
		step_typ = types[2]
	} else {
		return none
	}

	return GenerateSeriesTypes{typ, step_typ}
}

fn (o &GenerateSeriesOperation) str() string {
	// Locals, because -autofree does not free a call result in an
	// interpolation. join_strings frees the array.
	columns := o.columns()
	joined := join_strings(o.args.map(it.pstr(o.params)), ', ')
	return 'GENERATE SERIES (${columns}) = ${joined}'
}

fn (o &GenerateSeriesOperation) columns() Columns {
	return [
		Column{
			name: Identifier{
				sub_entity_name: 'GENERATE_SERIES'
			}
			typ:  o.typ
		},
	]
}

// execute returns a row for each value. It has no rows when an argument is
// NULL, or when the step goes away from stop. A step of zero is an error,
// because the series would never end.
fn (mut o GenerateSeriesOperation) execute(_ []Row) ![]Row {
	o.conn.begin_row()
	mut c := table_function_compiler(o.conn, o.params, .generate_series)
	mut values := []Value{}
	for arg in o.args {
		compiled_expr := arg.compile(mut c)!
		v := compiled_expr.eval(mut o.conn, Row{}, o.params)!
		if v.is_null {
			return []Row{}
		}
		values << v
	}

	start := convert_to_combined_type(mut o.conn, values[0], o.typ)!
	stop := convert_to_combined_type(mut o.conn, values[1], o.typ)!
	step := if values.len == 3 {
		convert_to_combined_type(mut o.conn, values[2], o.step_typ)!
	} else {
		cast(mut o.conn, new_integer_value(1), o.typ)!
	}

	zero := if o.typ.typ.is_number() {
		cast(mut o.conn, new_integer_value(0), o.typ)!
	} else {
		new_interval_value(step.typ, 0)
	}
	direction := compare(o.conn, step, zero)!
	if direction == .is_equal {
		return sqlstate_22023('GENERATE_SERIES step cannot be zero')
	}
	// A value is past stop when it compares with stop the same way that step
	// compares with zero.
	past := direction

	mut rows := []Row{}
	mut value := start
	for i := i64(1); compare(o.conn, value, stop)! != past; i++ {
		rows << Row{
			data: new_row_data_from_map({
				'GENERATE_SERIES': value
			})
		}

		value = o.next_value(start, value, step, i) or {
			// An exact number that is too large for the type is past stop,
			// which is not too large.
			if o.typ.typ.is_number() && err is SQLState22003 {
				drop_error(err)
				break
			}
			return err
		}
	}

	return rows
}

// next_value is value plus step for a number. For a datetime, it is start plus
// i times step, so that an addition of months always keeps the day of start.
// When that day is not in the month, the error is 22008 (datetime field
// overflow), the same as when you add the interval to start.
fn (mut o GenerateSeriesOperation) next_value(start Value, value Value, step Value, i i64) !Value {
	if o.typ.typ.is_number() {
		next := add_numbers(mut o.conn, o.typ, value, step)!
		return convert_to_combined_type(mut o.conn, next, o.typ)!
	}

	// i times step cannot overflow, because the value before it was a datetime
	// (between the years 1 and 9999), which is far from the limits of an i64.
	return datetime_plus_interval(start, new_interval_value(step.typ, i * step.int_value()), false,
		o.typ)!
}
