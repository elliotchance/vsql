// v006_show_storage.v contains SHOW STORAGE, which is not part of the
// standard. It shows how much of the file each table and index uses.

module vsql

import time

// ShowStorageKind is one type of object of a SHOW STORAGE.
enum ShowStorageKind {
	tables
	indexes
	large_objects
	catalog
}

// object_type is the OBJECT_TYPE of VSQL.LAST_VACUUM_ANALYZE for the kind.
fn (k ShowStorageKind) object_type() string {
	return match k {
		.tables { 'TABLE' }
		.indexes { 'INDEX' }
		.large_objects { 'LARGE OBJECTS' }
		.catalog { 'FILE' }
	}
}

// feature is the extension that SHOW STORAGE flags for the kind.
fn (k ShowStorageKind) feature() string {
	return match k {
		.tables { vsql_show_storage_tables }
		.indexes { vsql_show_storage_indexes }
		.large_objects { vsql_show_storage_large_objects }
		.catalog { vsql_show_storage_catalog }
	}
}

// str is the kind as it is in FOR.
fn (k ShowStorageKind) str() string {
	return match k {
		.tables { 'TABLES' }
		.indexes { 'INDEXES' }
		.large_objects { 'LARGE OBJECTS' }
		.catalog { 'CATALOG' }
	}
}

// ShowStorageStatement is a SHOW STORAGE, which has options in any order:
//
//   SHOW STORAGE [ FOR { ALL | <kind> [ { , <kind> }... ] } ]
//     [ IN { CURRENT_SCHEMA | <schema name> } ] [ LIKE <pattern> ]
//   SHOW STORAGE FOR CATALOG
//
//   <kind> ::= TABLES | INDEXES | LARGE OBJECTS
//
// It does a VACUUM ANALYZE of the schema (the current schema without IN), and
// returns a row for each object, ordered by OBJECT_NAME and then OBJECT_TYPE:
//
// - OBJECT_NAME and OBJECT_TYPE are the table or index, as in
//   VSQL.LAST_VACUUM_ANALYZE. The large values of a table are a different
//   object (LARGE OBJECTS). FOR only returns the kinds in its list. ALL (the
//   default) is all three kinds.
// - TOTAL_SIZE is TOTAL_BYTES, as FORMAT_SIZE makes it.
// - UTILIZATION is USED_BYTES divided by TOTAL_BYTES, to 3 decimal places. It
//   is NULL for an object without pages. A small object can share a page with
//   another object, which the page is counted for, so it can be more than 1.
// - RECLAIMABLE is the size that VACUUM COMPACT can remove (TOTAL_BYTES minus
//   TOTAL_BYTES_AFTER_COMPACT), as FORMAT_SIZE makes it.
// - EXPIRED_VERSIONS is the same as in VSQL.LAST_VACUUM_ANALYZE.
//
// FOR CATALOG only returns one row for the current catalog, which is its file
// (the FILE row of VSQL.LAST_VACUUM_ANALYZE). OBJECT_NAME is the name of the
// catalog, and OBJECT_TYPE is CATALOG. The catalog is not an object of a
// schema, so no other FOR (also ALL) returns it. It does a VACUUM ANALYZE of
// the whole catalog, because the analyze of a schema does not have the
// USED_BYTES of the file. It cannot have other options.
//
// LIKE only returns the objects whose name matches the pattern, which is a
// <character string literal>. It does not use the case of the letters (like
// ILIKE). The rows of VSQL.LAST_VACUUM_ANALYZE do not change.
//
// Each kind is flagged as its own extension: TABLES V006-01, INDEXES V006-02,
// LARGE OBJECTS V006-03 and CATALOG V006-04. ALL (or no FOR) is flagged as the
// three kinds that it returns.
//
// The result is for people to read first, thus the sizes are text (a client
// can read them with PARSE_SIZE).
struct ShowStorageStatement {
	// kinds is empty for ALL.
	kinds []ShowStorageKind
	// schema is empty for the current schema.
	schema  Identifier
	pattern ?string
}

// show_storage_columns are the columns of the result of a SHOW STORAGE.
fn show_storage_columns() []Column {
	return [
		show_storage_column('OBJECT_NAME', new_type('VARCHAR', 0, 0)),
		show_storage_column('OBJECT_TYPE', new_type('VARCHAR', 0, 0)),
		show_storage_column('TOTAL_SIZE', new_type('VARCHAR', 0, 0)),
		show_storage_column('UTILIZATION', new_type('NUMERIC', 0, 3)),
		show_storage_column('RECLAIMABLE', new_type('VARCHAR', 0, 0)),
		show_storage_column('EXPIRED_VERSIONS', new_type('BIGINT', 0, 0)),
	]
}

fn show_storage_column(name string, typ Type) Column {
	return Column{
		name: Identifier{
			sub_entity_name: name
		}
		typ:  typ
	}
}

// show_storage_statement is SHOW STORAGE (after SHOW). Each option can only be
// there one time.
fn (mut p Parser) show_storage_statement() !Stmt {
	p.pos++ // STORAGE
	mut stmt := ShowStorageStatement{}
	mut has_for := false
	mut has_in := false
	for {
		if !has_for && p.accept(token_for) {
			has_for = true
			if !p.accept(token_all) {
				stmt = ShowStorageStatement{
					...stmt
					kinds: p.show_storage_kinds()!
				}
			}
		} else if !has_in && p.accept(token_in) {
			has_in = true
			p.flag(vsql_show_storage_in)
			if !p.accept(token_current_schema) {
				stmt = ShowStorageStatement{
					...stmt
					schema: p.schema_name()!
				}
			}
		} else if stmt.pattern == none && p.accept(token_like) {
			p.flag(vsql_show_storage_like)
			stmt = ShowStorageStatement{
				...stmt
				pattern: p.character_string_literal()!.string_value()
			}
		} else {
			break
		}
	}
	if ShowStorageKind.catalog in stmt.kinds
		&& (stmt.kinds.len > 1 || has_in || stmt.pattern != none) {
		return sqlstate_42601('SHOW STORAGE FOR CATALOG cannot have other options')
	}
	kinds := if stmt.kinds.len == 0 {
		[ShowStorageKind.tables, .indexes, .large_objects]
	} else {
		stmt.kinds
	}
	for kind in kinds {
		p.flag(kind.feature())
	}

	return stmt
}

// show_storage_kinds is the list of kinds after FOR (but not ALL). Each kind
// can only be in the list one time.
fn (mut p Parser) show_storage_kinds() ![]ShowStorageKind {
	mut kinds := []ShowStorageKind{}
	for {
		kind := if p.accept(token_indexes) {
			ShowStorageKind.indexes
		} else if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'TABLES') {
			p.pos++
			ShowStorageKind.tables
		} else if p.accept(token_large) {
			p.expect(token_objects)!
			ShowStorageKind.large_objects
		} else if p.accept(token_catalog) {
			ShowStorageKind.catalog
		} else {
			return unhandled()
		}
		if kind in kinds {
			return sqlstate_42601('SHOW STORAGE FOR cannot have ${kind} more than one time')
		}
		kinds << kind
		if !p.accept(token_operator_comma) {
			return kinds
		}
	}
}

fn (stmt ShowStorageStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	schema := if stmt.schema.schema_name == '' {
		Identifier{
			schema_name: conn.current_schema
		}
	} else {
		stmt.schema
	}
	pattern := if p := stmt.pattern {
		ilike_pattern(like_pattern(p, none)!)
	} else {
		[]LikeChar{}
	}

	// The VACUUM ANALYZE replaces the rows of VSQL.LAST_VACUUM_ANALYZE, so they
	// are put back after it.
	last_vacuum_analyze := conn.last_vacuum_analyze
	defer {
		conn.last_vacuum_analyze = last_vacuum_analyze
	}
	is_catalog := ShowStorageKind.catalog in stmt.kinds
	analyze := VacuumStatement{
		objects: [
			if is_catalog {
				VacuumObject{
					kind: .catalog
				}
			} else {
				VacuumObject{
					kind: .schema
					name: schema
				}
			},
		]
		analyze: true
	}
	analyze.analyze(mut conn, 0)!

	// The columns of VSQL.LAST_VACUUM_ANALYZE (see register_vsql_schema).
	types := if stmt.kinds.len == 0 {
		['TABLE', 'INDEX', 'LARGE OBJECTS']
	} else {
		stmt.kinds.map(it.object_type())
	}
	mut objects := conn.last_vacuum_analyze.filter(it[3].string_value() in types)
	if stmt.pattern != none {
		objects = objects.filter(like_matches(ilike_value(it[2].string_value()), pattern))
	}
	// By OBJECT_NAME, then OBJECT_TYPE.
	objects.sort_with_compare(fn (a &[]Value, b &[]Value) int {
		name := (*a)[2].string_value().compare((*b)[2].string_value())
		return if name != 0 {
			name
		} else {
			(*a)[3].string_value().compare((*b)[3].string_value())
		}
	})

	mut rows := []Row{}
	for object in objects {
		total := object[6].int_value()
		utilization := if total == 0 {
			new_null_value(.is_numeric)
		} else {
			// Rounded half away from zero, to 3 decimal places.
			thousandths := (object[7].int_value() * 1000 + total / 2) / total
			new_numeric_value('${thousandths / 1000}.${thousandths % 1000:03}')
		}
		rows << new_row({
			'OBJECT_NAME':      if is_catalog { object[0] } else { object[2] }
			'OBJECT_TYPE':      if is_catalog { new_varchar_value('CATALOG') } else { object[3] }
			'TOTAL_SIZE':       show_storage_size(total)!
			'UTILIZATION':      utilization
			'RECLAIMABLE':      show_storage_size(total - object[15].int_value())!
			'EXPIRED_VERSIONS': new_bigint_value(object[9].int_value())
		})
	}

	return new_result(show_storage_columns(), rows, elapsed_parse, t.elapsed())
}

// show_storage_size is a number of bytes, as FORMAT_SIZE makes it.
fn show_storage_size(bytes i64) !Value {
	return func_format_size(FunctionContext{ conn: unsafe { nil } }, [new_bigint_value(bytes)])!
}
