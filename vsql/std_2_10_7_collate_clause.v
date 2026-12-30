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
// in the catalog. The collations of INFORMATION_SCHEMA do not change.
//
// A collation that vsql already found can be from a different catalog, such as
// when CREATE TABLE AS copies the column of a temporary table. It is an error if
// this catalog does not have it, because vsql could not load the table again.
fn (f &Storage) resolve_collation(c Collation) !Collation {
	if c.same_collation(collation_indeterminate) {
		return c
	}
	name := c.name()
	if name.schema_name == information_schema_name {
		return c
	}
	collation := f.collations[name.storage_id()] or {
		return sqlstate_42704('collation', name.str())
	}

	return Collation(c.number() << 4) | (collation.collation & collation_behavior) | (c & collation_explicit)
}

// resolve_type is the type with its collation found in the catalog (see
// resolve_collation).
fn (f &Storage) resolve_type(t Type) !Type {
	return Type{
		...t
		collation: f.resolve_collation(t.collation)!
	}
}

// resolve_collation finds the collation of a name in a statement (see
// Storage.resolve_collation), which can be a temporary collation.
fn (conn &Connection) resolve_collation(c Collation) !Collation {
	if name := conn.temporary_object(`O`, c.name()) {
		return conn.catalog_for(name).storage.resolve_collation(c)
	}

	return conn.catalog().storage.resolve_collation(c)
}

// resolve_collation is Connection.resolve_collation, also for a CHECK constraint
// or a generation expression (see enter_definition_schema).
fn (mut c Compiler) resolve_collation(collation Collation) !Collation {
	scope := c.enter_definition_schema()
	defer {
		c.leave_definition_schema(scope)
	}

	return c.conn.resolve_collation(collation)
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

	collation := c.resolve_collation(e.collation)!
	if compiled.typ.collation == collation {
		return compiled
	}

	return with_collation(compiled, collation)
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

// resolve_column_types is the table with the domains, the distinct types and the
// collations of its columns found in the catalog (see resolve_collation). The
// distinct type of a column must be in the same catalog as the table. The file
// has the name of the type without its catalog.
fn (f &Storage) resolve_column_types(table Table) !Table {
	mut columns := []Column{cap: table.columns.len}
	for column in table.columns {
		if distinct := f.distinct_types[column.domain_name.storage_id()] {
			columns << Column{
				...column
				domain_name: Identifier{}
				typ:         distinct.data_type_in(table.name.catalog_name)
			}
			continue
		}
		if column.typ.is_distinct()
			&& column.typ.distinct_name().catalog_name != table.name.catalog_name {
			reason := if table.name.is_temporary() {
				'a temporary table cannot use a distinct type'
			} else {
				'the type is in a different catalog'
			}
			return sqlstate_42601('column ${column.name.sub_entity_name} cannot be ${column.typ}: ${reason}')
		}
		typ := if column.domain_name.entity_name == '' {
			column.typ
		} else {
			domain := f.domains[column.domain_name.storage_id()] or { Domain{} }
			domain.typ
		}
		columns << Column{
			...column
			typ: f.resolve_type(typ)!
		}
	}

	return Table{
		...table
		columns: columns
	}
}
