// v012_show_create.v contains SHOW CREATE, which is not part of the standard.
// It returns the SQL that creates an object again.

module vsql

import strings
import time

// ShowCreateKind is the kind of object of a SHOW CREATE.
enum ShowCreateKind {
	schema
	sequence
	table
	view
}

// ShowCreateStatement is a SHOW CREATE. Each kind of object has its own Feature
// ID: SCHEMA is V012-01, SEQUENCE is V013-01, TABLE is V014-01 and VIEW is
// V015-01.
//
//   SHOW CREATE { SCHEMA <schema name> | SEQUENCE <sequence generator name>
//     | TABLE <table name> | VIEW <table name> }
//
// It returns one row, which has the SQL that creates the object again, in a
// DEFINITION column. vsql makes the SQL from the object as it is now, like
// "vsql out" (see Connection.dump). Thus, the SQL has the same meaning as the
// statement that created the object, but it can look different. It can have a
// different layout and quoted names. It can also have values that were not in
// that statement, such as the defaults of a sequence. The name of an object
// always has its schema.
//
// - TABLE is CREATE TABLE, with all of its constraints and FOREIGN KEYs, and
//   then a CREATE INDEX for each of its indexes (but not the index of a
//   constraint, which the CREATE TABLE makes).
// - VIEW is CREATE VIEW.
// - SEQUENCE is CREATE SEQUENCE. The position of the sequence is not in it.
// - SCHEMA is CREATE SCHEMA, and then each object in the schema, in an order
//   that can run (like "vsql out" with only the schema), without empty lines.
//   The rows are not in it.
struct ShowCreateStatement {
	kind ShowCreateKind
	name Identifier
}

// show_create_column is the column of the result of a SHOW CREATE.
fn show_create_column() Column {
	return Column{
		name: Identifier{
			sub_entity_name: 'DEFINITION'
		}
		typ:  new_type('VARCHAR', 0, 0)
	}
}

// show_create_statement is SHOW CREATE (after SHOW).
fn (mut p Parser) show_create_statement() !Stmt {
	p.expect(token_create)!
	token := p.peek()
	p.pos++

	return match token {
		token_schema {
			p.flag(vsql_show_create_schema)
			ShowCreateStatement{.schema, p.schema_name()!}
		}
		token_sequence {
			p.flag(vsql_show_create_sequence)
			ShowCreateStatement{.sequence, p.sequence_generator_name()!}
		}
		token_table {
			p.flag(vsql_show_create_table)
			ShowCreateStatement{.table, p.table_name()!}
		}
		token_view {
			p.flag(vsql_show_create_view)
			ShowCreateStatement{.view, p.table_name()!}
		}
		else {
			p.pos--
			unhandled()
		}
	}
}

// ShowCreateWriter has the output of Connection.dump for SHOW CREATE SCHEMA,
// without the empty lines between the statements (like TABLE). dump writes an
// empty line as its own write, or at the end of a write. Thus, a string in a
// statement keeps its empty lines.
struct ShowCreateWriter {
mut:
	sb strings.Builder = strings.new_builder(1024)
}

fn (mut w ShowCreateWriter) write(buf []u8) !int {
	if buf.len > 0 && buf != [u8(`\n`)] {
		end := if buf.len > 1 && buf[buf.len - 2] == `\n` && buf[buf.len - 1] == `\n` {
			buf.len - 1
		} else {
			buf.len
		}
		w.sb.write(buf[..end])!
	}

	return buf.len
}

fn (stmt ShowCreateStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	definition := stmt.definition(mut conn)!

	return new_result([show_create_column()], [
		new_row({
			'DEFINITION': new_varchar_value(definition)
		}),
	], elapsed_parse, t.elapsed())
}

// definition is the SQL that creates the object again.
fn (stmt ShowCreateStatement) definition(mut conn Connection) !string {
	if stmt.kind == .schema {
		return stmt.schema_definition(mut conn)!
	}

	name := conn.resolve_schema_identifier(stmt.name)!
	id := name.storage_id()
	mut catalog := conn.catalog_for(name)
	match stmt.kind {
		.sequence {
			return catalog.storage.sequence(name)!.str()
		}
		.view {
			view := catalog.storage.views[id] or {
				if id in catalog.storage.tables {
					return sqlstate_42601('${name} is a table, not a view')
				}
				return sqlstate_42p01('view', name.str()) // view does not exist
			}

			return view.bytes().bytestr() + ';'
		}
		else {
			table := catalog.storage.tables[id] or {
				if id in catalog.storage.views {
					return sqlstate_42601('${name} is a view, not a table')
				}
				return sqlstate_42p01('table', name.str()) // table does not exist
			}
			mut sb := strings.new_builder(1024)
			sb.write_string(without_catalog_qualifiers(table.str())!)
			for index in catalog.indexes(name.schema_name)! {
				if index.table_name.storage_id() == id && !table.is_constraint_index(index) {
					sb.write_string('\n${index}')
				}
			}

			return sb.str()
		}
	}
}

// schema_definition is the SQL of SHOW CREATE SCHEMA.
fn (stmt ShowCreateStatement) schema_definition(mut conn Connection) !string {
	ident := conn.resolve_catalog_identifier(stmt.name)!
	if ident.schema_name !in conn.catalog_for(ident).storage.schemas {
		return sqlstate_3f000(ident.schema_name) // schema does not exist
	}
	mut w := ShowCreateWriter{}
	conn.dump(mut w, only_schema: ident, schema_only: true, create_public_schema: true)!

	return w.sb.str().trim_right('\n')
}
