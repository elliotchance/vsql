module vsql

// ISO/IEC 9075-2:2023, 4.28, SQL-schemas
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.4.9, Catalogs and schemas
// ISO/IEC 9075-1:2023, 4.4.9.2, SQL-schemas
// ISO/IEC 9075-1:2023, 4.8, SQL-schema objects
// ISO/IEC 9075-1:2023, 4.8.1, General SQL-schema object information
// ISO/IEC 9075-2:2023, 4.17.5, Unique identification of tables

// A Schema is a schema of a catalog, see CatalogConnection.schemas.
pub struct Schema {
	// The tid is the transaction ID that created this table.
	tid u64
	// character_set is the default character set of the schema (DEFAULT
	// CHARACTER SET), as Type.character_set has it. An empty name is UTF8.
	character_set string
	// is_temporary is true for the schema of a CREATE TEMPORARY SCHEMA.
	is_temporary bool
pub:
	// name is the name of the schema, which is case-sensitive.
	name string
	// is_virtual is true for a virtual schema, such as INFORMATION_SCHEMA, which
	// only has virtual tables. It is not stored in the file.
	is_virtual bool
}

// bytes is how the schema is stored in the file: its CREATE SCHEMA statement.
fn (s Schema) bytes() []u8 {
	return s.sql().bytes()
}

// sql is the CREATE SCHEMA statement of the schema, without the semicolon.
// The DEFAULT CHARACTER SET is there only if it is not UTF8.
fn (s Schema) sql() string {
	create := if s.is_temporary { 'CREATE TEMPORARY SCHEMA' } else { 'CREATE SCHEMA' }
	if s.character_set == '' {
		return '${create} ${delimit_identifier(s.name)}'
	}

	return '${create} ${delimit_identifier(s.name)} DEFAULT CHARACTER SET ${s.character_set}'
}

fn new_schema_from_bytes(data []u8, tid u64) !Schema {
	parsed := parse_definition(data)!
	stmt := parsed.stmt
	if stmt is SchemaDefinition {
		return Schema{
			tid:           tid
			name:          stmt.schema_name.schema_name
			character_set: stmt.character_set
			is_temporary:  stmt.is_temporary
		}
	}

	return sqlstate_xx001('not a schema definition: ${data.bytestr()}')
}

// str returns the CREATE SCHEMA statement for this schema, with a semicolon at
// the end.
fn (s Schema) str() string {
	return '${s.sql()};'
}
