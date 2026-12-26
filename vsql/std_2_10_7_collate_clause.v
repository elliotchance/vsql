module vsql

// ISO/IEC 9075-2:2023, 10.7, <collate clause>
//
// This file contains the COLLATE of a value, such as "name COLLATE
// UCS_BASIC_CI", and the names of collations.

// collate_clause is a <collate clause>, which is flagged with F690. The
// collation has the explicit collation derivation. A collation of
// INFORMATION_SCHEMA is known now. A different collation needs the catalog, so
// it is permitted only if user_collations is true (see resolve_collation).
fn (mut p Parser) collate_clause(user_collations bool) !Collation {
	p.expect(token_collate)!
	p.flag('F690')
	name := p.collation_name()!
	if name.schema_name == 'INFORMATION_SCHEMA' {
		return builtin_collation(name)! | collation_explicit
	}
	if !user_collations {
		return sqlstate_0a000('the collation ${name} is not supported here')
	}

	return new_collation(name, collation_unresolved | collation_explicit)
}

// collation_name is a <collation name>. A name without a schema is in
// INFORMATION_SCHEMA, also when the default schema is different. A catalog is
// not used: the collation is in the catalog of the statement.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 13.a.i
fn (mut p Parser) collation_name() !Identifier {
	name := new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!

	return Identifier{
		schema_name: if name.schema_name == '' { 'INFORMATION_SCHEMA' } else { name.schema_name }
		entity_name: name.entity_name
	}
}

// builtin_collation is the collation of INFORMATION_SCHEMA with the name.
fn builtin_collation(name Identifier) !Collation {
	for collation in builtin_collations {
		if collation.name == name.entity_name {
			return collation.collation
		}
	}

	return sqlstate_42704('collation', name.str())
}

// resolve_collation finds the collation of a name (see collation_unresolved)
// in the catalog. Other collations do not change.
fn (f &Storage) resolve_collation(c Collation) !Collation {
	if c & collation_unresolved == 0 {
		return c
	}

	name := c.name()
	collation := f.collations[name.storage_id()] or {
		return sqlstate_42704('collation', name.str())
	}

	return Collation(c.number() << 4) | (collation.collation & collation_behavior) | (c & collation_explicit)
}

// resolve_type is the type with its collation found in the catalog (see
// resolve_collation).
fn (f &Storage) resolve_type(t Type) !Type {
	// A local, because -autofree does not free the fields of a struct when a
	// later field fails.
	collation := f.resolve_collation(t.collation)!
	return Type{
		...t
		collation: collation
	}
}

// A CollateExpression is a value with a <collate clause>, such as "name
// COLLATE UCS_BASIC_CI". The value must be a character string. Its collation
// derivation is explicit.
//
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 4
struct CollateExpression {
	expr      &ValueExpressionPrimary
	collation Collation
}

fn (e CollateExpression) pstr(params map[string]Value) string {
	return '${e.expr.pstr(params)} COLLATE ${e.collation}'
}

fn (e CollateExpression) compile(mut c Compiler) !BoundExpr {
	compiled := e.expr.compile(mut c)!
	if !compiled.typ.typ.is_string() {
		return sqlstate_42804('COLLATE needs a character string', 'CHARACTER VARYING',
			compiled.typ.str())
	}

	collation := c.conn.catalog().storage.resolve_collation(e.collation)!
	if compiled.typ.collation == collation {
		return compiled
	}

	return with_collation(compiled, collation)
}

// with_collation is the expression e with a different collation (and collation
// derivation). Its values have the collation, which compare uses (see
// runtime_collation). The caller checks that collation is not the collation of
// e. It is not done here, and each field is set (no struct update of e).
// -autofree does not free the result of a function that can return its
// parameter. It also does not free the fields of e that a struct update
// replaces (https://github.com/vlang/v/issues/35768).
fn with_collation(e BoundExpr, collation Collation) BoundExpr {
	return BoundExpr{
		eval_fn:           eval_collate
		op:                'COLLATE'
		args:              [e]
		data:              NoData{}
		typ:               Type{
			...e.typ
			collation: collation
		}
		contains_agg:      e.contains_agg
		null_parameter:    e.null_parameter
		untyped_parameter: e.untyped_parameter.clone()
		parameter:         e.parameter.clone()
		constant:          e.constant
		reads_box:         e.reads_box
		is_error:          e.is_error
	}
}

fn eval_collate(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	// Set in place, because -autofree frees value, which a struct update of
	// it would share.
	mut value := e.args[0].eval(mut conn, data, params)!
	unsafe {
		value.typ.collation = e.typ.collation
	}
	return value
}

// resolve_column_collations is the columns with their collations found in the
// catalog (see resolve_collation).
fn (f &Storage) resolve_column_collations(table_columns []Column) ![]Column {
	mut columns := []Column{cap: table_columns.len}
	for i in 0 .. table_columns.len {
		// Not a struct update, because -autofree does not free the copy of the
		// type that it replaces (https://github.com/vlang/v/issues/36042). The
		// assignment frees it.
		typ := f.resolve_type(table_columns[i].typ)!
		mut column := own_value(table_columns[i])
		unsafe {
			column.typ = typ
		}
		columns << column
	}
	return columns
}
