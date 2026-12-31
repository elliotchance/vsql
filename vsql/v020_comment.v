// v020_comment.v contains COMMENT, which is not part of the standard. It
// sets or removes the comment of an object. Each kind of object has its own
// form (see comment_statement), such as:
//
//   COMMENT ON TABLE <table name> IS <comment>
//   COMMENT ON COLUMN <table name> . <column name> IS <comment>
//   COMMENT ON VIEW <table name> IS <comment>
//
//   <comment> ::= <character string literal> | NULL
//
// PostgreSQL, Oracle and H2 have the same statement for tables and columns.
// COMMENT is not a key word. A NULL or an empty string removes the comment. An
// object has at most one comment, so a new comment replaces the old one.
//
// A comment is the COMMENT property of the object (see
// v606_object_properties.v), so VSQL.OBJECT_PROPERTIES has the comments of the
// catalog. SQLTables and SQLColumns of libvsql show them in REMARKS.
module vsql

import time

// CommentStatement is a COMMENT ON for one object.
struct CommentStatement {
	// object_type is the kind of object, which is TABLE, COLUMN, or a kind
	// that object_owners has.
	object_type string
	// name is the name of the object. For a COLUMN, it is the name of the
	// table, and column_name is the column.
	name        Identifier
	column_name string
	// comment is empty to remove the comment.
	comment string
}

// comment_statement is COMMENT ON with the kind of object, the name of the
// object, and the comment. Each kind of object has its own feature (V020-01
// to V020-10). The name of a column has its table, and can also have the
// schema and the catalog (F651).
fn (mut p Parser) comment_statement() !Stmt {
	// COMMENT is not a key word.
	p.pos++
	p.expect(token_on)!
	mut object_type := ''
	mut name := Identifier{}
	mut column_name := ''
	if p.accept(token_table) {
		p.flag(vsql_comment_on_table)
		object_type = 'TABLE'
		name = p.table_name()!
	} else if p.accept(token_column) {
		p.flag(vsql_comment_on_column)
		object_type = 'COLUMN'
		mut parts := [p.identifier()!.identifier]
		p.expect(token_operator_period)!
		parts << p.identifier()!.identifier
		for parts.len < 4 && p.accept(token_operator_period) {
			parts << p.identifier()!.identifier
		}
		if parts.len == 4 {
			p.flag('F651')
		}
		column := new_column_identifier(parts.join('.'))!
		name = Identifier{
			catalog_name: column.catalog_name
			schema_name:  column.schema_name
			entity_name:  column.entity_name
		}
		column_name = column.sub_entity_name
	} else if p.accept(token_view) {
		p.flag(vsql_comment_on_view)
		object_type = 'VIEW'
		name = p.table_name()!
	} else if p.accept(token_index) {
		p.flag(vsql_comment_on_index)
		object_type = 'INDEX'
		name = new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!
	} else if p.accept(token_schema) {
		p.flag(vsql_comment_on_schema)
		object_type = 'SCHEMA'
		name = p.schema_name()!
	} else if p.accept(token_sequence) {
		p.flag(vsql_comment_on_sequence)
		object_type = 'SEQUENCE'
		name = p.sequence_generator_name()!
	} else if p.accept(token_function) {
		p.flag(vsql_comment_on_function)
		object_type = 'FUNCTION'
		name = new_function_identifier(p.local_or_schema_qualified_name()!.identifier)!
	} else if p.accept(token_character) {
		p.expect(token_set)!
		p.flag(vsql_comment_on_character_set)
		object_type = 'CHARACTER SET'
		name = p.schema_character_set_name()!
	} else if p.accept(token_collation) {
		p.flag(vsql_comment_on_collation)
		object_type = 'COLLATION'
		name = new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!
	} else {
		p.expect(token_translation)!
		p.flag(vsql_comment_on_translation)
		object_type = 'TRANSLATION'
		name = p.transliteration_name(true)!
	}
	p.expect(token_is)!
	comment := if p.accept(token_null) { '' } else { p.character_string()! }

	return Stmt(CommentStatement{object_type, name, column_name, comment})
}

// execute sets the comment. The object must exist, and it cannot be an object
// of the INFORMATION_SCHEMA or the VSQL schema. A table must be a base table
// (not a view), and the column must exist.
fn (stmt CommentStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	if stmt.object_type in ['TABLE', 'COLUMN'] {
		table_name := conn.resolve_table_identifier(stmt.name, false)!
		mut catalog := conn.catalog_for(table_name)
		table := catalog.storage.table(table_name.storage_id())
		mut property := property_comment
		if stmt.column_name != '' {
			_ := table.column(stmt.column_name)!
			property = column_property(stmt.column_name, property_comment)
		}
		catalog.storage.set_object_property(table_object_key(table.id), table.tid, property,
			stmt.comment)!

		return new_result_msg('COMMENT', elapsed_parse, t.elapsed())
	}

	if stmt.object_type == 'SCHEMA' {
		identifier := conn.resolve_catalog_identifier(stmt.name)!
		mut catalog := conn.catalog_for(if conn.is_temporary_schema(identifier) {
			identifier.as_temporary()
		} else {
			identifier
		})
		check_writable_schema(stmt.name)!
		schema := catalog.storage.schemas[stmt.name.schema_name] or {
			return sqlstate_3f000(stmt.name.schema_name)
		}
		catalog.storage.set_object_property(schema_object_key(schema.name), schema.tid,
			property_comment, stmt.comment)!

		return new_result_msg('COMMENT', elapsed_parse, t.elapsed())
	}

	name := match stmt.object_type {
		'INDEX' {
			conn.resolve_index_identifier(stmt.name)!
		}
		'CHARACTER SET' {
			conn.temporary_object(`H`, stmt.name) or { conn.resolve_schema_identifier(stmt.name)! }
		}
		'COLLATION' {
			conn.temporary_object(`O`, stmt.name) or { conn.resolve_schema_identifier(stmt.name)! }
		}
		'FUNCTION' {
			conn.temporary_object(`K`, stmt.name) or { conn.resolve_schema_identifier(stmt.name)! }
		}
		'SEQUENCE' {
			conn.temporary_object(`Q`, stmt.name) or { conn.resolve_schema_identifier(stmt.name)! }
		}
		'TRANSLATION' {
			conn.temporary_object(`U`, stmt.name) or { conn.resolve_schema_identifier(stmt.name)! }
		}
		'VIEW' {
			conn.temporary_relation(stmt.name) or { conn.resolve_schema_identifier(stmt.name)! }
		}
		else {
			conn.resolve_schema_identifier(stmt.name)!
		}
	}
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	key, tid := catalog.storage.commented_object(stmt.object_type, name)!
	catalog.storage.set_object_property(key, tid, property_comment, stmt.comment)!

	return new_result_msg('COMMENT', elapsed_parse, t.elapsed())
}

// commented_object returns the key and the TID of an object that is not a
// table, a column or a schema. It is an error if the object does not exist.
fn (mut f Storage) commented_object(object_type string, name Identifier) !([]u8, u64) {
	match object_type {
		'VIEW' {
			view, found := f.find_view(name.storage_id())!
			if !found {
				return sqlstate_42p01('view', name.str())
			}
			return view_object_key(name), view.tid
		}
		'INDEX' {
			index := f.all_indexes()![name.storage_id()] or {
				return sqlstate_42704('index', name.str())
			}
			return index_object_key(index.table_id, index.id), index.tid
		}
		'SEQUENCE' {
			object := f.sequence(name)!
			return sequence_object_key(name), object.tid
		}
		'FUNCTION' {
			function, found := f.find_sql_function(name)!
			if !found {
				return sqlstate_42883('function does not exist: ${name}')
			}
			return sql_function_object_key(name), function.tid
		}
		'CHARACTER SET' {
			object := f.character_set(name)!
			return character_set_key(name), object.tid
		}
		'COLLATION' {
			collation := f.collations[name.storage_id()] or {
				return sqlstate_42704('collation', name.str())
			}
			return collation_object_key(name), collation.tid
		}
		else {
			object := f.translation(name)!
			return translation_key(name), object.tid
		}
	}
}

fn (stmt CommentStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN COMMENT')
}

// object_comment returns the comment of the object with the key and the TID, or
// an empty string if it has no comment.
fn (f &Storage) object_comment(owner_key []u8, tid u64) !string {
	properties := f.object_properties(owner_key, tid)!
	comment := properties[property_comment] or { return '' }

	return comment.string_value()
}

// table_comments returns the comments of a table, by the name of the column.
// The comment of the table itself has an empty name.
fn (f &Storage) table_comments(table Table) !map[string]string {
	properties := f.object_properties(table_object_key(table.id), table.tid)!
	mut comments := map[string]string{}
	if comment := properties[property_comment] {
		comments[''] = comment.string_value()
	}
	for column in table.columns {
		name := column.name.sub_entity_name
		if comment := properties[column_property(name, property_comment)] {
			comments[name] = comment.string_value()
		}
	}

	return comments
}
