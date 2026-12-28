module vsql

// ISO/IEC 9075-2:2023, 4.14, Domains
//
// A domain is a name for a predefined type. A column definition and a CAST can
// use the name instead of the type (see Parser.domain_name_as_type). The
// value has the type of the domain, so a domain does not change how a value is
// stored or compared.
//
// vsql finds a domain by its name when it runs a statement, not when it parses
// the statement (see Connection.domain). Thus the SQL of a view, a constraint
// or a function keeps the name.
//
// ISO/IEC 9075-1:2023, 4.8.4, User-defined types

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
}

// str returns the CREATE DOMAIN definition (with the semicolon at the end)
// like::
//
//   CREATE DOMAIN "PUBLIC"."EMAIL" AS CHARACTER VARYING(100);
pub fn (d Domain) str() string {
	return d.bytes().bytestr() + ';'
}

// bytes is how the file has the domain, which is the CREATE DOMAIN statement
// without the semicolon.
fn (d Domain) bytes() []u8 {
	return 'CREATE DOMAIN ${d.name.storage_sql()} AS ${d.typ}'.bytes()
}

fn new_domain_from_bytes(data []u8, tid u64) !Domain {
	stmt := parse_definition(data)! as DomainDefinition

	return Domain{
		tid:  tid
		name: stmt.name
		typ:  stmt.typ
	}
}

// domain returns the domain with the name, which can be without a schema. All
// of the domain names of a statement use it. A name that is not a domain is
// also not a data type, because the parser finds the predefined types first.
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

// with_domain_types returns the elements with the type of the domain for each
// column that uses a domain. The column keeps the name of the domain (see
// Column.domain_name). The domain must be in the same catalog as the table,
// because the file has the name of the domain without its catalog.
//
// A permanent table does not find a temporary domain. A column of a temporary
// table that uses a permanent domain has only its type.
//
// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 8, 13.b and 18
// ISO/IEC 9075-2:2023, 6.7, <column reference>, Syntax Rules, 5.b
fn (mut conn Connection) with_domain_types(elements []TableElement, catalog_name string) ![]TableElement {
	in_saved_definition := conn.in_saved_definition
	conn.in_saved_definition = !is_temporary_catalog(catalog_name)
	defer {
		conn.in_saved_definition = in_saved_definition
	}

	mut new_elements := []TableElement{cap: elements.len}
	for element in elements {
		if element is Column && element.domain_name.entity_name != '' {
			mut domain := conn.domain(element.domain_name)!
			if is_temporary_catalog(catalog_name) && !domain.name.is_temporary() {
				domain = Domain{
					...domain
					name: Identifier{}
				}
			} else if domain.name.catalog_name != catalog_name {
				return sqlstate_42601('column ${element.name.sub_entity_name} cannot use a domain of a different catalog: ${domain.name}')
			}
			new_elements << TableElement(Column{
				...element
				typ:         domain.typ
				domain_name: domain.name
			})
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

// domain_type returns the type of the domain that a CAST uses. In a CHECK
// constraint or a generation expression, a name without a schema is in the
// schema of the table. This is the same as for the name of a function (see
// find_function).
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 16
fn (mut c Compiler) domain_type(name Identifier) !Type {
	scope := c.enter_definition_schema()
	defer {
		c.leave_definition_schema(scope)
	}

	return c.conn.domain(name)!.typ
}

// cast_uses_domain is true if a CAST in the definition of a schema object uses
// the domain. A domain without a schema is in schema, which is the schema of
// the object.
fn cast_uses_domain(definition []u8, schema string, name Identifier) !bool {
	text := definition.bytestr()
	mut p := Parser{
		tokens: tokenize(text)!
		text:   text
	}
	p.start()!

	return p.cast_domains.any(it.entity_name == name.entity_name
		&& (it.schema_name == name.schema_name
			|| (it.schema_name == '' && schema == name.schema_name)))
}
