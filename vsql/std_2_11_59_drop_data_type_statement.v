module vsql

import time

// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>
//
// This file contains DROP TYPE.

// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT. A column can use a distinct type, so RESTRICT fails when one does.
// CASCADE drops these columns (see drop_distinct_type).
struct DropUserDefinedTypeStatement {
	type_name Identifier
	behavior  string // CASCADE or RESTRICT
}

fn (stmt DropUserDefinedTypeStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := conn.resolve_schema_identifier(stmt.type_name)!
	// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, Syntax Rules, 1 and 3
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	drop_distinct_type(mut conn, mut catalog, name, stmt.behavior)!

	return new_result_msg('DROP TYPE 1', elapsed_parse, t.elapsed())
}

// drop_distinct_type drops the distinct type of a catalog. DROP TYPE and DROP
// SCHEMA use it. With RESTRICT, it fails if a column uses the type. With
// CASCADE, it drops these columns.
fn drop_distinct_type(mut conn Connection, mut catalog CatalogConnection, name Identifier, behavior string) ! {
	// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, Syntax Rules, 3
	typ := catalog.storage.distinct_type(name)!

	// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, Syntax Rules, 4.b
	mut columns := []Identifier{}
	mut table_names := catalog.storage.tables.keys()
	table_names.sort()
	for table_name in table_names {
		table := catalog.storage.table(table_name)
		for column in table.columns {
			if column.typ.distinct_name == name.storage_sql() {
				columns << Identifier{
					schema_name:     table.name.schema_name
					entity_name:     table.name.entity_name
					sub_entity_name: column.name.sub_entity_name
				}
			}
		}
	}
	if columns.len > 0 && behavior == 'RESTRICT' {
		return sqlstate_2bp01('column ${columns[0]} uses type ${name}')
	}

	// A view or a constraint can reference the type through a column, which is
	// checked above. One that references it without a column is not checked.
	//
	// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, Syntax Rules, 4.f.i and 4.f.ii
	for column in columns {
		table := catalog.storage.table(Identifier{
			schema_name: column.schema_name
			entity_name: column.entity_name
		}.storage_id())
		// A previous DROP COLUMN can drop this column with CASCADE, such as
		// when two columns have the same generated expression.
		if _ := table.column(column.sub_entity_name) {
			DropColumnDefinition{column, 'CASCADE'}.execute(mut conn, mut catalog, table)!
		}
	}

	// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, General Rules, 9
	catalog.storage.delete_distinct_type(name, typ.tid)!
}

fn (stmt DropUserDefinedTypeStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP TYPE')
}

// drop_user_defined_type_statement is a <drop data type statement>, which is
// flagged with S011. Without a <drop behavior>, the behavior is RESTRICT.
fn (mut p Parser) drop_user_defined_type_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_type)!
	name := p.distinct_type_name()!
	p.flag('S011')
	// CASCADE needs Feature F032, which vsql supports.
	//
	// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, Conformance Rules, 1
	behavior := p.optional_drop_behavior() or { 'RESTRICT' }

	return Stmt(DropUserDefinedTypeStatement{
		type_name: name
		behavior:  behavior
	})
}
