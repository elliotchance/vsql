module vsql

// ISO/IEC 9075-2:2023, 4.14, Domains
//
// A domain is a data type with a name. It has a base data type, and can have a
// default value and constraints (NOT NULL and CHECK). A column can use a domain
// as its data type (see Parser.data_type). The type of the column is then the
// base type of the domain, with the default and constraints of the domain (see
// TableDefinition.resolve_domain_constraints).
//
// ISO/IEC 9075-1:2023, 4.8.4, User-defined types
// ISO/IEC 9075-2:2023, 11.34, <domain definition>

// A DOMAIN definition, which is the domain descriptor.
pub struct Domain {
mut:
	// The tid is the transaction ID that created this domain.
	tid u64
pub mut:
	// name is the name of the domain, with the schema.
	name Identifier
	// typ is the base data type of the domain.
	typ Type
	// default_value is the DEFAULT of the domain, if there is one, and
	// default_text is its text as the SQL has it.
	default_value ?&DefaultOption
	default_text  string
	// not_null is true when the domain has a NOT NULL constraint, which has
	// the name not_null_name (which is empty when it is unnamed).
	not_null                 bool
	not_null_name            string
	not_null_characteristics ConstraintCharacteristics
	// check_constraints are the CHECK constraints of the domain, in the order
	// they were defined.
	check_constraints []CheckConstraintDefinition
}

// str returns the CREATE DOMAIN definition (with the semicolon at the end)
// like::
//
//   CREATE DOMAIN "PUBLIC"."POSITIVE" AS INTEGER DEFAULT 1 NOT NULL CHECK (VALUE > 0);
pub fn (d Domain) str() string {
	return d.definition_sql() + ';'
}

// definition_sql returns the CREATE DOMAIN definition without the semicolon,
// which is how the domain is stored in the file.
fn (d Domain) definition_sql() string {
	mut parts := ['CREATE DOMAIN ${d.name.storage_sql()} AS ${d.typ}']
	if d.default_value != none {
		parts << 'DEFAULT ${d.default_text}'
	}
	if d.not_null {
		parts << '${constraint_name_definition(d.not_null_name, '')}NOT NULL${d.not_null_characteristics}'
	}
	for constraint in d.check_constraints {
		parts << '${constraint_name_definition(constraint.name.entity_name, '')}${constraint}'
	}

	return parts.join(' ')
}

// definition_bytes is how the domain is stored in the file: its CREATE DOMAIN
// statement (without the semicolon).
fn (d Domain) definition_bytes() []u8 {
	return d.definition_sql().bytes()
}

// constraint_names are the names of the constraints of the domain that have
// one: the NOT NULL (if it is named), and each CHECK.
fn (d Domain) constraint_names() []string {
	mut names := []string{}
	if d.not_null && d.not_null_name != '' {
		names << d.not_null_name
	}
	for constraint in d.check_constraints {
		names << constraint.name.entity_name
	}

	return names
}

// DomainConstraintKind is the kind of a constraint of a domain.
enum DomainConstraintKind {
	check
	not_null
}

// find_constraint returns the kind of the constraint of the domain that has
// the name, and its position (the index of a CHECK). If the domain does not
// have the constraint, it returns an error.
fn (d Domain) find_constraint(name string) !(DomainConstraintKind, int) {
	if d.not_null && d.not_null_name == name {
		return .not_null, 0
	}
	for i, constraint in d.check_constraints {
		if constraint.name.entity_name == name {
			return .check, i
		}
	}

	return sqlstate_42704('constraint', '${name} on ${d.name}')
}

// check_for_column returns the CHECK constraint of the domain for a column of a
// table, where VALUE is the column. The constraint is parsed again with the
// name of the column, so that the table has it like a CHECK on the column.
fn (d Domain) check_for_column(check CheckConstraintDefinition, column_name string) !CheckConstraintDefinition {
	text := check.search_condition.pstr(map[string]Value{})
	tokens := tokenize(text)!
	mut new_text := ''
	mut from := 0
	for token in tokens {
		// The parser reads VALUE as a column reference, so it prints as the
		// key word (VALUE) or as a delimited identifier ("VALUE").
		name := match token.token {
			token_value { 'VALUE' }
			token_literal_identifier { token.identifier(text).trim('"') }
			else { '' }
		}
		if name == 'VALUE' {
			new_text += text[from..token.start] + delimit_identifier(column_name)
			from = token.end
		}
	}
	new_text += text[from..]
	stmt := parse_definition('CREATE TABLE t (c INTEGER CHECK (${new_text}))'.bytes())!
	for element in (stmt as TableDefinition).table_elements {
		if element is CheckConstraintDefinition {
			// The name of a domain constraint is in the schema of the domain,
			// not of the table, and two columns can use the same domain. Thus,
			// the table constraint has no name (Table.name_constraints gives
			// it one).
			return CheckConstraintDefinition{
				...element
				column_name: column_name
			}
		}
	}

	return sqlstate_42601('invalid CHECK constraint of domain ${d.name}: ${check}')
}

fn new_domain_from_bytes(data []u8, tid u64) !Domain {
	stmt := parse_definition(data)!
	if stmt is DomainDefinition {
		mut domain := stmt.domain(stmt.name)!
		domain.tid = tid

		return domain
	}

	return sqlstate_xx001('not a domain definition: ${data.bytestr()}')
}
