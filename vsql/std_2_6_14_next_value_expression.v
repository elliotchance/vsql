module vsql

// ISO/IEC 9075-2:2023, 6.14, <next value expression>
//
// This file contains NEXT VALUE FOR, which returns the next value of a
// sequence.

// NextValueExpression for "NEXT VALUE FOR <sequence generator name>"
struct NextValueExpression {
	name Identifier
}

fn (e NextValueExpression) pstr(_ map[string]Value) string {
	return 'NEXT VALUE FOR ${e.name}'
}

fn (e NextValueExpression) compile(mut c Compiler) !BoundExpr {
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 2
	if c.distinct {
		return sqlstate_42601('NEXT VALUE FOR cannot be used in SELECT DISTINCT')
	}

	name := c.conn.resolve_catalog_identifier(e.name)!
	mut catalog := c.conn.catalog_for(name)

	// The value depends on how many times (and in which order) vsql evaluates a
	// search condition, sort key or aggregate argument. Thus, NEXT VALUE FOR is
	// permitted only where vsql evaluates it one time for each row of the
	// result.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 2
	if c.next_value_not_allowed != '' {
		return sqlstate_42601('NEXT VALUE FOR cannot be used in ${c.next_value_not_allowed}')
	}
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 1
	if c.conn.next_value_not_allowed != '' {
		return sqlstate_42601('NEXT VALUE FOR cannot be used in ${c.conn.next_value_not_allowed}')
	}
	if c.conn.subquery_scopes.len > 0 {
		return sqlstate_42601('NEXT VALUE FOR cannot be used in a subquery')
	}
	if c.in_aggregate {
		return sqlstate_42601('NEXT VALUE FOR cannot be used in an aggregate function')
	}
	if _ := c.grouping_columns {
		return sqlstate_42601('NEXT VALUE FOR cannot be used in a grouped query')
	}

	c.uses_next_value = true

	// The value has the data type of the sequence.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 3
	// A local, because -autofree does not free a call result that only a field
	// is read from.
	sequence := catalog.storage.sequence(name)!
	typ := sequence.typ

	// NEXT VALUE FOR has no op, because each row has a new value.
	return BoundExpr{
		eval_fn:      eval_next_value
		data:         NextValueData{name, typ, catalog}
		typ:          typ
		contains_agg: false
	}
}

// NextValueData is the sequence of a NEXT VALUE FOR. catalog is a borrow of
// the catalog of the connection, which vsql changes through it.
struct NextValueData {
	name Identifier
	typ  Type
mut:
	catalog &CatalogConnection
}

fn eval_next_value(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	mut d := unsafe { &(e.data as NextValueData) }
	// Multiple NEXT VALUE FOR the same sequence in the same row must return
	// the same value.
	key := d.name.id()
	if value := data.data.get(sequence_value_key(key)) {
		return sequence_value(mut conn, value.as_int(), d.typ)
	}
	if next := conn.row_sequence_values[key] {
		return sequence_value(mut conn, next, d.typ)
	}

	if conn.dry_run {
		sequence := d.catalog.storage.sequence(d.name)!
		return sequence_value(mut conn, sequence.current_value, d.typ)
	}

	next := d.catalog.storage.sequence_next_value(d.name)!
	// vsql keeps the maps between statements (see Connection.begin_row).
	h := arena_pause()
	conn.row_sequence_values[key.clone()] = next
	conn.sequence_currvals[key.clone()] = next
	arena_resume(h)
	conn.lastval = next

	return sequence_value(mut conn, next, d.typ)
}

// sequence_value is a value of a sequence with the data type typ, which is
// always within the range of the type (see Sequence.min and Sequence.max).
fn sequence_value(mut conn Connection, value i64, typ Type) !Value {
	if typ.typ == .is_bigint {
		return new_bigint_value(value)
	}

	return cast(mut conn, 'for NEXT VALUE FOR', new_bigint_value(value), typ)
}

// sequence_value_key is where SequenceValuesOperation keeps the value of a
// sequence generator in a row.
fn sequence_value_key(sequence string) string {
	return '\x00${sequence}'
}

// A SequenceValuesOperation takes the next values of the sequence generators
// for each row. Thus, a sort key and the select list see the same value. Also,
// the sort does not change the number of values that the statement uses. A
// sort key can use a NEXT VALUE FOR only with the name of a column of the
// result.
//
// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 2
// ISO/IEC 9075-2:2023, 4.29.2, Operations involving sequence generators
struct SequenceValuesOperation {
	params  map[string]Value
	exprs   []ValueExpression
	columns Columns
	tables  map[string]&Table
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

// new_sequence_values_operation gets a value of each NEXT VALUE FOR in exprs for
// each row. The operation has its own copy of each argument, so that Plan.free
// can free it.
fn new_sequence_values_operation(params map[string]Value, exprs []ValueExpression, columns Columns, tables map[string]&Table, conn &Connection) &SequenceValuesOperation {
	return &SequenceValuesOperation{
		params:  params
		exprs:   exprs
		columns: columns
		tables:  tables
		conn:    conn
	}
}

fn (o &SequenceValuesOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &SequenceValuesOperation) str() string {
	// A local, because -autofree does not free a call result in an
	// interpolation.
	joined := join_strings(o.exprs.map(it.pstr(o.params)), ', ')
	return 'SEQUENCE VALUES (${joined})'
}

fn (o &SequenceValuesOperation) columns() Columns {
	return o.columns
}

fn (mut o SequenceValuesOperation) execute(rows []Row) ![]Row {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	mut new_rows := []Row{cap: rows.len}
	// Each expression is compiled on the first row, then kept for the rows
	// after it.
	mut compiled := []BoundExpr{cap: o.exprs.len}

	for row in rows {
		o.conn.begin_row()
		if compiled.len == 0 {
			for expr in o.exprs {
				compiled << expr.compile(mut c)!
			}
		}
		for result in compiled {
			result.eval(mut o.conn, row, o.params)!
		}

		mut data := row.data.clone()
		for sequence, value in o.conn.row_sequence_values {
			data.set(sequence_value_key(sequence), new_bigint_value(value))
		}
		new_rows << Row{
			...row
			data: data
		}
	}

	return new_rows
}

// next_value_expression is a <next value expression>, which is flagged with
// T176.
fn (mut p Parser) next_value_expression() !NextValueExpression {
	p.expect(token_next)!
	p.expect(token_value)!
	p.expect(token_for)!
	p.flag('T176')

	return NextValueExpression{
		name: p.sequence_generator_name()!
	}
}
