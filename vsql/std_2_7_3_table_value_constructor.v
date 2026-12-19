module vsql

// ISO/IEC 9075-2:2023, 7.3, <table value constructor>
//
// This file contains VALUES, which makes a table from rows.

// SimpleTable is also used for the other forms of a <query expression body>
// (see 7.17), which can contain a SimpleTable.
type SimpleTable = ParenthesizedQueryExpression
	| QuerySpecification
	| SetOperation
	| []RowValueConstructor

fn (e SimpleTable) pstr(params map[string]Value) string {
	match e {
		QuerySpecification, SetOperation, ParenthesizedQueryExpression {
			return e.pstr(params)
		}
		[]RowValueConstructor {
			mut rows := []string{}
			for row in e {
				rows << match row {
					CommonValueExpression, BooleanValueExpression { row.pstr(params) }
					ExplicitRowValueConstructor { 'ROW(${row.pstr(params)})' }
				}
			}

			// A local, because -autofree does not free a call result in an
			// interpolation.
			joined := rows.join(', ')
			return 'VALUES ${joined}'
		}
	}
}

// A ValuesOperation gives the rows of a VALUES (a derived implicit table).
struct ValuesOperation {
	rows        []RowValueConstructor
	correlation Correlation
	params      map[string]Value
	columns     Columns
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &ValuesOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

// values_aggregation_query returns the subquery scope of the aggregation query
// of an aggregate function without column references, in a VALUES that vsql
// plans or evaluates now. A VALUES is not a query specification, so the
// aggregation query is the innermost query specification that contains the
// VALUES. For example, the SELECT of "SELECT (VALUES COUNT(*)) FROM t". The
// result is -1 if there is no query specification. A derived table is in the
// FROM of its query specification, which cannot have an aggregate function.
// Thus, a VALUES in a derived table also cannot have one.
//
// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 6.a and 7
fn values_aggregation_query(conn &Connection) int {
	if conn.in_derived_table || conn.subquery_scopes.len == 0 {
		return -1
	}

	return conn.subquery_scopes[conn.subquery_scopes.len - 1].aggregation_query or {
		conn.subquery_scopes.len - 1
	}
}

// new_values_operation compiles the rows of a VALUES. It must return a pointer,
// because the rows can disappear without it.
fn new_values_operation(rows []RowValueConstructor, correlation Correlation, mut conn Connection, params map[string]Value) !&ValuesOperation {
	// NEXT VALUE FOR can be in the VALUES of an INSERT (a <from constructor>,
	// see InsertStatement), but not in a VALUES that is a query. Use "SELECT
	// NEXT VALUE FOR s FROM (VALUES 1) AS t" instead.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 1
	mut c := Compiler{
		conn:                   conn
		params:                 params
		next_value_not_allowed: 'VALUES'
		aggregation_query:      values_aggregation_query(conn)
	}

	// All rows must have the same number of columns, and each column has the
	// combined type of that column in every row (9.5).
	//
	// ISO/IEC 9075-2:2023, 7.3, <table value constructor>, Syntax Rules, 1 and 3
	mut compiled_rows := [][]BoundExpr{cap: rows.len}
	for row in rows {
		compiled_rows << row.compile_elements(mut c)!
	}

	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xix.1.B
	c.set_row_types(mut compiled_rows)

	mut types := []Type{}
	for i, compiled in compiled_rows {

		// An aggregate function of an outer query (which is a value here) is
		// permitted.
		//
		// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
		if compiled.any(it.contains_agg) {
			return sqlstate_42601('an aggregate function cannot be used in VALUES')
		}

		if i == 0 {
			// A loop, because -autofree does not free the result of a map().
			for column in compiled {
				types << Type{column.typ.typ, column.typ.size, column.typ.scale, false, false}
			}
			continue
		}

		if compiled.len != types.len {
			return sqlstate_42601('VALUES rows must have the same number of columns')
		}

		for j, column in compiled {
			types[j] = combine_types(types[j], column.typ) or {
				return sqlstate_42804('in row ${i + 1}, column ${j + 1} of VALUES',
					types[j].str(), column.typ.str())
			}
		}
	}

	if correlation.columns.len > 0 && correlation.columns.len != types.len {
		return sqlstate_42601('ROW provides the wrong number of columns for the correlation')
	}

	mut columns := []Column{cap: types.len}
	for i, typ in types {
		name := if correlation.columns.len > 0 {
			correlation.columns[i]
		} else {
			Identifier{
				sub_entity_name: 'COL${i + 1}'
			}
		}
		// The column names are implementation-dependent (Syntax Rule 4), unless
		// there is a correlation.
		columns << Column{
			name:    name
			typ:     typ
			unnamed: correlation.columns.len == 0
		}
	}

	return &ValuesOperation{rows, correlation, params, columns, conn, StepStats{}}
}

fn (o &ValuesOperation) str() string {
	// The capacity, because -autofree does not free the buffer that a list
	// outgrows.
	mut rows := []string{cap: o.rows.len}
	for i in 0 .. o.rows.len {
		rows << o.rows[i].pstr(o.params)
	}
	// Locals, because -autofree does not free a call result in a string
	// interpolation.
	columns := o.columns.str()
	joined := rows.join(', ')
	text := 'VALUES (${columns}) = ${joined}'
	// -autofree does not free them either.
	$if autofree {
		$if !vsql_arena ? {
			unsafe {
				columns.free()
				joined.free()
			}
		}
	}
	return text
}

fn (o &ValuesOperation) columns() Columns {
	return o.columns
}

// execute returns every row. OFFSET and FETCH are a LimitOperation.
fn (mut o ValuesOperation) execute(_ []Row) ![]Row {
	// The capacity, so that the list never grows (-autofree does not free the
	// buffer that it outgrows).
	mut rows := []Row{cap: o.rows.len}
	for row in o.rows {
		o.conn.begin_row()
		rows << row.eval_row(mut o.conn, Row{
			data: RowData{}
		}, o.params)!
	}

	// V does not free a result that it thinks is part of o, so this frees it.
	mut columns := o.columns()
	defer {
		unsafe { columns.free() }
	}
	if columns.len > 0 {
		// An index and locals, because -autofree copies each value of a for
		// loop, and does not free a call result that is an argument.
		for j in 0 .. rows.len {
			mut data := RowData{}
			for i in 1 .. rows[j].data.len() + 1 {
				column := unsafe { &columns[i - 1] }
				key := 'COL${i}'
				value := convert_to_combined_type(mut o.conn, 'in VALUES', rows[j].data.value(key),
					column.typ)!
				data.set(column.name.sub_entity_name, value)
			}

			// -autofree does not free the old row of an index assignment.
			$if autofree {
				$if !vsql_arena ? {
					drop_row(unsafe { &rows[j] })
				}
			}
			rows[j] = Row{
				data: data
			}
		}
	}

	return rows
}

// contextually_typed_table_value_constructor is a <contextually typed table
// value constructor>: VALUES and its rows. Each row after the first is
// flagged with F641.
//
// ISO/IEC 9075-2:2023, 7.3, <table value constructor>, Conformance Rules, 1
fn (mut p Parser) contextually_typed_table_value_constructor() ![]ContextuallyTypedRowValueConstructor {
	p.expect(token_values)!
	mut rows := []ContextuallyTypedRowValueConstructor{}
	rows << p.contextually_typed_row_value_constructor()!
	for p.accept(token_operator_comma) {
		p.flag('F641')
		rows << p.contextually_typed_row_value_constructor()!
	}

	return rows
}

// table_value_constructor is a <table value constructor> that is a query,
// which is flagged with F641.
//
// ISO/IEC 9075-2:2023, 7.3, <table value constructor>, Conformance Rules, 2
fn (mut p Parser) table_value_constructor() ![]RowValueConstructor {
	p.expect(token_values)!
	p.flag('F641')
	mut rows := []RowValueConstructor{}
	rows << p.row_value_constructor()!
	for p.accept(token_operator_comma) {
		rows << p.row_value_constructor()!
	}

	return rows
}
