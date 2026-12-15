module vsql

// ISO/IEC 9075-2:2023, 10.7, <collate clause>
//
// This file contains the COLLATE of a value, such as "name COLLATE
// UCS_BASIC_CI", and the names of collations.

// collate_clause is a <collate clause>, which is flagged with F690. The
// collation has the explicit collation derivation. Only the collations of
// INFORMATION_SCHEMA are supported (see builtin_collations).
fn (mut p Parser) collate_clause() !Collation {
	p.expect(token_collate)!
	p.flag('F690')

	return builtin_collation(p.collation_name()!)! | collation_explicit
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

// A CollateExpression is a value with a <collate clause>, such as "name
// COLLATE UCS_BASIC_CI". The value must be a character string. Its collation
// derivation is explicit.
//
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 4
struct CollateExpression {
	expr      &ValueExpressionPrimary
	collation Collation
}

fn (e &CollateExpression) pstr(params map[string]Value) string {
	return '${e.expr.pstr(params)} COLLATE ${e.collation}'
}

fn (e &CollateExpression) compile(mut c Compiler) !BoundExpr {
	compiled := e.expr.compile(mut c)!
	if !compiled.typ.typ.is_string() {
		return sqlstate_42804('COLLATE needs a character string', 'CHARACTER VARYING',
			compiled.typ.str())
	}

	return with_collation(compiled, e.collation)
}

// with_collation is the expression e with a different collation (and collation
// derivation). Its values have the collation, which compare uses (see
// runtime_collation).
fn with_collation(e BoundExpr, collation Collation) BoundExpr {
	if e.typ.collation == collation {
		return e
	}

	return BoundExpr{
		...e
		eval_fn: eval_collate
		op:      'COLLATE'
		args:    [e]
		data:    NoData{}
		typ:     Type{
			...e.typ
			collation: collation
		}
	}
}

fn eval_collate(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!

	return Value{
		...value
		typ: Type{
			...value.typ
			collation: e.typ.collation
		}
	}
}
