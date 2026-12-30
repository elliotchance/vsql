module vsql

// ISO/IEC 9075-2:2023, 4.14, Domains
//
// A domain is a name for a predefined type. A column definition and a CAST can
// use the name instead of the type (see Parser.user_defined_type_name). The
// value has the type of the domain, so a domain does not change how a value is
// stored or compared.
//
// A domain can also have a default and constraints. The table gets its own copy
// of them for each column that uses the domain (see with_named_types). A CAST
// checks the constraints itself (see Domain.compile_constraints).
//
// vsql finds a domain by its name when it runs a statement, not when it parses
// the statement (see Connection.domain). Thus the SQL of a view, a constraint
// or a function keeps the name.
//
// ISO/IEC 9075-1:2023, 4.8.3, Domains and their components
// ISO/IEC 9075-1:2023, 4.8.3.1, Domains
// ISO/IEC 9075-1:2023, 4.8.3.2, Domain constraints
// ISO/IEC 9075-1:2023, 4.8.4, User-defined types
// ISO/IEC 9075-2:2023, 4.25.4, Domain constraints

// domains_file_format_version is the Read Version and Write Version that the
// first domain raises, because an older version of vsql cannot read a table
// that uses a domain (see "Compatibility" in the "File Format" docs).
const domains_file_format_version = u16(14)

// A DOMAIN definition, which is the domain descriptor.
pub struct Domain {
	// The tid is the transaction ID that created this domain.
	tid u64
pub:
	// name is the name of the domain, with the schema.
	name Identifier
	// typ is the data type of the domain.
	typ Type
	// default_value is the DEFAULT of the domain, if there is one. default_text
	// is its text, the same as for a Column.
	default_value ?&DefaultOption
	default_text  string
	// not_null is the NOT NULL of the domain, if there is one.
	not_null ?NotNullConstraint
	// check_constraints are the CHECK constraints of the domain, in the order
	// of the definition. The value of the domain is a column with the name
	// VALUE (see value_table).
	check_constraints []CheckConstraintDefinition
}

// str returns the CREATE DOMAIN definition (with the semicolon at the end)
// like::
//
//   CREATE DOMAIN "PUBLIC"."AGE" AS INTEGER DEFAULT 1 CHECK ("VALUE" > 0);
pub fn (d Domain) str() string {
	return d.bytes().bytestr() + ';'
}

// bytes is how the file has the domain, which is the CREATE DOMAIN statement
// without the semicolon.
fn (d Domain) bytes() []u8 {
	mut text := 'CREATE DOMAIN ${d.name.storage_sql()} AS ${d.typ}'
	if d.default_value != none {
		text += ' DEFAULT ${escape_definition_strings(d.default_text)}'
	}
	if not_null := d.not_null {
		text += ' ${constraint_name_definition(not_null.name.entity_name, '')}NOT NULL${not_null.characteristics}'
	}
	for check in d.check_constraints {
		text += ' ${constraint_name_definition(check.name.entity_name, '')}${check}'
	}

	return text.bytes()
}

// constraint_names are the names of the constraints that have a name in the
// definition of the domain.
fn (d Domain) constraint_names() []Identifier {
	mut names := d.check_constraints.map(it.name)
	if not_null := d.not_null {
		names << not_null.name
	}

	return names.filter(it.entity_name != '')
}

// value_table is a table that has the CHECK constraints of the domain and only
// the column VALUE. vsql uses it to compile the constraints of the domain
// itself, not of a column that uses the domain.
//
// The table has no name, so VALUE cannot have a qualifier.
fn (d Domain) value_table() Table {
	table_name := Identifier{
		...d.name
		entity_name: ''
	}

	return Table{
		name:              table_name
		columns:           [
			Column{
				name:          Identifier{
					...table_name
					sub_entity_name: 'VALUE'
				}
				typ:           d.typ
				default_value: d.default_value
				default_text:  d.default_text
			},
		]
		check_constraints: d.check_constraints
	}
}

// column_checks are the CHECK constraints of the domain for a column that uses
// it. The name of the column replaces VALUE. A constraint does not have the
// name that it has in the domain, because more than one column can use the
// domain (see Table.name_constraints).
fn (d Domain) column_checks(column_name string) ![]CheckConstraintDefinition {
	mut checks := []CheckConstraintDefinition{}
	for check in d.check_constraints {
		text := check.str()
		mut new_text := ''
		mut from := 0
		// The text of the constraint always has VALUE as a delimited
		// identifier. It is the only column, and it cannot have a qualifier.
		for token in tokenize(text)! {
			if token.token == token_literal_identifier && text[token.start..token.end] == '"VALUE"' {
				new_text += text[from..token.start] + delimit_identifier(column_name)
				from = token.end
			}
		}
		new_text += text[from..]
		stmt := parse_definition('CREATE TABLE t (c INTEGER, ${new_text})'.bytes())! as TableDefinition
		checks << stmt.table_elements[1] as CheckConstraintDefinition
	}

	return checks
}

fn new_domain_from_bytes(data []u8, tid u64) !Domain {
	stmt := parse_definition(data)! as DomainDefinition

	return Domain{
		...stmt.domain()
		tid: tid
	}
}

// domain returns the domain with the name, which can be without a schema. All
// of the domain names of a statement use it, after they look for a distinct type
// (see distinct_type). A name that is not a domain is not a data type, because
// the parser finds the predefined types first.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, General Rules, 5
fn (mut conn Connection) domain(name Identifier) !Domain {
	ident := conn.temporary_object(`D`, name) or { conn.resolve_schema_identifier(name)! }
	domain := conn.catalog_for(ident).storage.domains[ident.storage_id()] or {
		if name.entity_name in serial_type_names {
			return sqlstate_42601('${name.entity_name} is not a data type; hint: ${identity_column_hint}')
		}

		return sqlstate_42704('data type', name.str())
	}

	return Domain{
		...domain
		name: ident
	}
}

// with_named_types returns the elements with the type of each column that uses a
// distinct type. For each column that uses a domain, they have the type, the
// default and the constraints of the domain. The DEFAULT of
// the column replaces the default of the domain. The column keeps the name of
// the domain (see Column.domain_name). The domain must be in the same catalog
// as the table, because the file has the name of the domain without its
// catalog.
//
// A permanent table does not find a temporary domain. A column of a temporary
// table that uses a permanent domain does not keep the name of the domain.
//
// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 8, 13.b and 18
// ISO/IEC 9075-2:2023, 6.7, <column reference>, Syntax Rules, 5.b
// ISO/IEC 9075-2:2023, 11.5, <default clause>, General Rules, 3.c
fn (mut conn Connection) with_named_types(elements []TableElement, catalog_name string) ![]TableElement {
	in_saved_definition := conn.in_saved_definition
	conn.in_saved_definition = !is_temporary_catalog(catalog_name)
	defer {
		conn.in_saved_definition = in_saved_definition
	}

	mut new_elements := []TableElement{cap: elements.len}
	for element in elements {
		if element is Column && element.domain_name.entity_name != '' {
			if typ := conn.distinct_type(element.domain_name) {
				new_elements << TableElement(Column{
					...element
					typ:         typ.data_type()
					domain_name: Identifier{}
				})
				continue
			}
			mut domain := conn.domain(element.domain_name)!
			if is_temporary_catalog(catalog_name) && !domain.name.is_temporary() {
				domain = Domain{
					...domain
					name: Identifier{}
				}
			} else if domain.name.catalog_name != catalog_name {
				return sqlstate_42601('column ${element.name.sub_entity_name} cannot use a domain of a different catalog: ${domain.name}')
			}
			uses_default := element.default_value == none && element.identity == none
				&& element.generated == none
			column := element.name.sub_entity_name
			new_elements << TableElement(Column{
				...element
				typ:           domain.typ
				domain_name:   domain.name
				not_null:      element.not_null || domain.not_null != none
				default_value: if uses_default {
					domain.default_value
				} else {
					element.default_value
				}
				default_text:  if uses_default { domain.default_text } else { element.default_text }
			})
			if not_null := domain.not_null {
				new_elements << TableElement(NotNullConstraint{
					column:          column
					characteristics: not_null.characteristics
				})
			}
			for check in domain.column_checks(column)! {
				new_elements << TableElement(check)
			}
		} else {
			new_elements << element
		}
	}

	return new_elements
}

// uses_domain is true if the domain with the storage_id is the type of the
// column.
fn (c Column) uses_domain(id string) bool {
	return c.domain_name.entity_name != '' && c.domain_name.storage_id() == id
}

// cast_domain returns the domain that a CAST uses. In a CHECK constraint or a
// generation expression, a name without a schema is in the schema of the table.
// This is the same as for the name of a function (see find_function).
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 16
fn (mut c Compiler) cast_domain(name Identifier) !Domain {
	scope := c.enter_definition_schema()
	defer {
		c.leave_definition_schema(scope)
	}

	domain := c.conn.domain(name)!
	if domain.name == c.conn.altered_domain {
		return sqlstate_42601('a CHECK of domain ${domain.name} cannot use the same domain')
	}

	return domain
}

// DomainData is the BoundData of a CAST to a domain that has CHECK constraints.
// The search conditions read the column VALUE of the value_table. The
// constraints are a reference because they are large (see BoundData).
struct DomainData {
	name        Identifier
	constraints &CheckConstraints
}

// compile_constraints returns an expression that has the value of cast, which
// is a CAST to the type of the domain. It returns an error if the value does
// not satisfy a CHECK constraint of the domain.
//
// The expression is not constant, because a CHECK can use the current date (see
// compile_retrospective).
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 23
fn (d Domain) compile_constraints(mut c Compiler, cast BoundExpr) !BoundExpr {
	if d.check_constraints.len == 0 {
		return cast
	}

	mut conn := c.conn
	constraints := new_check_constraints(mut conn, d.value_table())!

	return bound_expr('CAST AS DOMAIN ${d.name}', cast.typ, [cast], DomainData{d.name, &constraints},
		eval_domain_constraints)
}

// eval_domain_constraints is the value of a CAST to a domain. NULL always
// satisfies the domain, because the CAST of NULL is NULL and no other rule
// applies to it. Thus a CAST does not check a NOT NULL. vsql always checks the
// constraints immediately, also if they are DEFERRABLE.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 2.a, 2.c and 23
fn eval_domain_constraints(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := e.data as DomainData
	value := e.args[0].eval(mut conn, data, params)!
	if value.is_null {
		return value
	}

	table := d.constraints.table
	row := new_row({
		table.columns[0].name.id(): value
	})
	for i, constraint in d.constraints.constraints {
		result := constraint.eval(mut conn, row, map[string]Value{})!
		if !result.is_null && result.bool_value() == .is_false {
			definition := table.check_constraints[i]
			return sqlstate_23514('${definition} on domain ${d.name}', table.constraint_identifier(definition.name.entity_name),
				Identifier{})
		}
	}

	return value
}

// cast_uses_type is true if a CAST in the definition of a schema object uses the
// domain or the distinct type with the name. A name without a schema is in
// schema, which is the schema of the object.
fn cast_uses_type(definition []u8, schema string, name Identifier) !bool {
	text := definition.bytestr()
	mut p := Parser{
		tokens: tokenize(text)!
		text:   text
	}
	p.start()!

	return p.cast_type_names.any(it.entity_name == name.entity_name
		&& (it.schema_name == name.schema_name
			|| (it.schema_name == '' && schema == name.schema_name)))
}
