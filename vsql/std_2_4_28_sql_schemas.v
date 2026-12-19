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
pub:
	// name is the name of the schema, which is case-sensitive.
	name string
	// is_virtual is true for a virtual schema, such as INFORMATION_SCHEMA, which
	// only has virtual tables. It is not stored in the file.
	is_virtual bool
}

// bytes is how the schema is stored in the file: its CREATE SCHEMA statement.
fn (s Schema) bytes() []u8 {
	// Locals, because -autofree does not free a call result in an
	// interpolation, or a string that is only the receiver of a call.
	name := delimit_identifier(s.name)
	text := 'CREATE SCHEMA ${name}'
	return text.bytes()
}

fn new_schema_from_bytes(data []u8, tid u64) !Schema {
	stmt := parse_definition(data)!
	if stmt is SchemaDefinition {
		return Schema{
			tid:  tid
			name: stmt.schema_name.schema_name
		}
	}

	return sqlstate_xx001('not a schema definition: ${data.bytestr()}')
}

// str returns the CREATE SCHEMA statement for this schema, with the ';' at the
// end.
fn (s Schema) str() string {
	return 'CREATE SCHEMA ${delimit_identifier(s.name)};'
}
