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

// ShowStorageColumn is a column of the result of a SHOW STORAGE, which ORDER BY
// can sort by.
enum ShowStorageColumn {
	object_name
	object_type
	estimated_rows
	total_size
	utilization
	reclaimable
}

// show_storage_column_names are the names of each ShowStorageColumn, in order.
const show_storage_column_names = ['OBJECT_NAME', 'OBJECT_TYPE', 'ESTIMATED_ROWS', 'TOTAL_SIZE',
	'UTILIZATION', 'RECLAIMABLE']

// ShowStorageSortKey is a column of the ORDER BY of a SHOW STORAGE.
struct ShowStorageSortKey {
	column ShowStorageColumn
	desc   bool
}

// ShowStorageObject is a row of a SHOW STORAGE, before the sizes are text.
struct ShowStorageObject {
	name Value
	typ  Value
	// estimated_rows is none for LARGE OBJECTS and CATALOG.
	estimated_rows ?i64
	total_bytes    i64
	used_bytes     i64
	reclaimable    i64
}

// ShowStorageStatement is a SHOW STORAGE, which has options in any order:
//
//   SHOW STORAGE [ FOR { ALL | <kind> [ { , <kind> }... ] } ]
//     [ IN { CURRENT_SCHEMA | <schema name> } ] [ LIKE <pattern> ]
//     [ ORDER BY <column> [ ASC | DESC ] [ { , <column> [ ASC | DESC ] }... ] ]
//   SHOW STORAGE FOR CATALOG
//
//   <kind> ::= TABLES | INDEXES | LARGE OBJECTS
//
// It does a VACUUM ANALYZE of the schema (the current schema without IN), and
// returns a row for each object, ordered by OBJECT_NAME and then OBJECT_TYPE
// (after the columns of ORDER BY, if there are any):
//
// - OBJECT_NAME and OBJECT_TYPE are the table or index, as in
//   VSQL.LAST_VACUUM_ANALYZE. The large values of a table are a different
//   object (LARGE OBJECTS). FOR only returns the kinds in its list. ALL (the
//   default) is all three kinds.
// - ESTIMATED_ROWS is VERSIONS minus EXPIRED_VERSIONS of a table (its rows) or
//   an index (its entries). It is an estimate. The new rows of a transaction
//   that has not committed are counted, and its deleted rows are also counted.
//   It is NULL for LARGE OBJECTS and CATALOG.
// - TOTAL_SIZE is TOTAL_BYTES, as FORMAT_SIZE makes it.
// - UTILIZATION is USED_BYTES divided by TOTAL_BYTES, to 3 decimal places. It
//   is NULL for an object without pages. A small object can share a page with
//   another object, which the page is counted for, so it can be more than 1.
// - RECLAIMABLE is the size that VACUUM COMPACT can remove (TOTAL_BYTES minus
//   TOTAL_BYTES_AFTER_COMPACT), as FORMAT_SIZE makes it.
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
// ORDER BY is not an expression. It is only the names of the columns of the
// result, and each column can be in the list only one time. Each column is ASC
// (the default) or DESC. TOTAL_SIZE and RECLAIMABLE are sorted by their bytes,
// not their text. For ESTIMATED_ROWS and the ratio of used bytes, NULL is less
// than any other value (as in a query). ORDER BY is flagged as V006-07.
//
// Each kind is flagged as its own extension: TABLES V006-01, INDEXES V006-02,
// LARGE OBJECTS V006-03 and CATALOG V006-04. ALL (or no FOR) is flagged as the
// three kinds that it returns.
//
// The result is for people to read first, thus the sizes are text (a client
// can read them with PARSE_SIZE).
struct ShowStorageStatement {
mut:
	// kinds is empty for ALL.
	kinds []ShowStorageKind
	// schema is empty for the current schema.
	schema  Identifier
	pattern ?string
	// order is empty without ORDER BY.
	order []ShowStorageSortKey
}

// show_storage_columns are the columns of the result of a SHOW STORAGE.
fn show_storage_columns() []Column {
	return [
		show_storage_column('OBJECT_NAME', new_type('VARCHAR', 0, 0)),
		show_storage_column('OBJECT_TYPE', new_type('VARCHAR', 0, 0)),
		show_storage_column('ESTIMATED_ROWS', new_type('BIGINT', 0, 0)),
		show_storage_column('TOTAL_SIZE', new_type('VARCHAR', 0, 0)),
		show_storage_column('UTILIZATION', new_type('NUMERIC', 0, 3)),
		show_storage_column('RECLAIMABLE', new_type('VARCHAR', 0, 0)),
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
	mut has_order := false
	for {
		if !has_for && p.accept(token_for) {
			has_for = true
			if !p.accept(token_all) {
				kinds := p.show_storage_kinds()!
				stmt.kinds = kinds
			}
		} else if !has_in && p.accept(token_in) {
			has_in = true
			p.flag(vsql_show_storage_in)
			if !p.accept(token_current_schema) {
				schema := p.schema_name()!
				stmt.schema = schema
			}
		} else if stmt.pattern == none && p.accept(token_like) {
			p.flag(vsql_show_storage_like)
			pattern := p.character_string_text()!
			stmt.pattern = pattern
		} else if !has_order && p.accept(token_order) {
			p.expect(token_by)!
			has_order = true
			p.flag(vsql_show_storage_order_by)
			order := p.show_storage_sort_keys()!
			stmt.order = order
		} else {
			break
		}
	}
	if ShowStorageKind.catalog in stmt.kinds
		&& (stmt.kinds.len > 1 || has_in || stmt.pattern != none || has_order) {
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

// show_storage_sort_keys is the list of columns after ORDER BY. Each column can
// only be in the list one time.
fn (mut p Parser) show_storage_sort_keys() ![]ShowStorageSortKey {
	mut keys := []ShowStorageSortKey{}
	for {
		name := p.column_name()!.sub_entity_name
		index := show_storage_column_names.index(name)
		if index < 0 {
			return sqlstate_42703(Identifier{}, name)
		}
		column := unsafe { ShowStorageColumn(index) }
		if keys.any(it.column == column) {
			return sqlstate_42601('SHOW STORAGE ORDER BY cannot have ${name} more than one time')
		}
		desc := p.accept(token_desc)
		if !desc {
			p.accept(token_asc)
		}
		keys << ShowStorageSortKey{
			column: column
			desc:   desc
		}
		if !p.accept(token_operator_comma) {
			return keys
		}
	}
}

// utilization is the ratio of used bytes in the result, in thousandths. It is
// rounded half away from zero. It is none for an object without pages.
fn (o ShowStorageObject) utilization() ?i64 {
	if o.total_bytes == 0 {
		return none
	}

	return (o.used_bytes * 1000 + o.total_bytes / 2) / o.total_bytes
}

// compare is less than, equal to or more than 0 for the column of a and b.
fn (c ShowStorageColumn) compare(a ShowStorageObject, b ShowStorageObject) int {
	return match c {
		.object_name {
			a.name.string_value().compare(b.name.string_value())
		}
		.object_type {
			a.typ.string_value().compare(b.typ.string_value())
		}
		.estimated_rows {
			// NULL is less than any other value.
			compare_i64(a.estimated_rows or { -1 }, b.estimated_rows or { -1 })
		}
		.total_size {
			compare_i64(a.total_bytes, b.total_bytes)
		}
		.utilization {
			// NULL (no pages) is less than any other value. It is the value of
			// the column (to 3 decimal places), so the objects that have the same
			// value are then sorted by name.
			compare_i64(a.utilization() or { -1 }, b.utilization() or { -1 })
		}
		.reclaimable {
			compare_i64(a.reclaimable, b.reclaimable)
		}
	}
}

fn compare_i64(a i64, b i64) int {
	return if a < b {
		-1
	} else if a > b {
		1
	} else {
		0
	}
}

// show_storage_compare compares a and b by the keys of ORDER BY, and then by
// OBJECT_NAME and OBJECT_TYPE.
fn show_storage_compare(a ShowStorageObject, b ShowStorageObject, keys []ShowStorageSortKey) int {
	for key in keys {
		cmp := key.column.compare(a, b)
		if cmp != 0 {
			return if key.desc { -cmp } else { cmp }
		}
	}
	name := ShowStorageColumn.object_name.compare(a, b)
	if name != 0 {
		return name
	}

	return ShowStorageColumn.object_type.compare(a, b)
}

// show_storage_sort returns the indexes of the objects in the order of the
// keys of ORDER BY. It does not move the objects, because -autofree does not
// free an element that an assignment replaces. It is an
// insertion sort, because a schema has few objects.
fn show_storage_sort(objects []ShowStorageObject, keys []ShowStorageSortKey) []int {
	mut order := []int{len: objects.len, init: index}
	for i in 1 .. order.len {
		object := order[i]
		mut j := i
		for j > 0 && show_storage_compare(objects[order[j - 1]], objects[object], keys) > 0 {
			order[j] = order[j - 1]
			j--
		}
		order[j] = object
	}

	return order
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
		// -autofree does not free the rows that an assignment to a field
		// replaces. The free of a typed array also frees each element.
		$if autofree {
			unsafe { conn.last_vacuum_analyze.free() }
		}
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
	// -autofree does not free the list literal in the statement.
	defer {
		$if autofree {
			unsafe { analyze.objects.free() }
		}
	}
	analyze.analyze_objects(mut conn, 0, false)!

	// The columns of VSQL.LAST_VACUUM_ANALYZE (see register_vsql_schema).
	// A loop, because -autofree does not free a list literal in an if
	// expression.
	mut types := []string{cap: 3}
	if stmt.kinds.len == 0 {
		types << 'TABLE'
		types << 'INDEX'
		types << 'LARGE OBJECTS'
	} else {
		for kind in stmt.kinds {
			types << kind.object_type()
		}
	}
	mut objects := []ShowStorageObject{}
	for row in conn.last_vacuum_analyze {
		if row[3].string_value() !in types {
			continue
		}
		if stmt.pattern != none && !like_matches(ilike_value(row[2].string_value()), pattern) {
			continue
		}
		total := row[6].int_value()
		typ := row[3].string_value()
		estimated_rows := if !is_catalog && typ in ['TABLE', 'INDEX'] {
			?i64(row[8].int_value() - row[9].int_value())
		} else {
			none
		}
		objects << ShowStorageObject{
			name:           if is_catalog { row[0] } else { row[2] }
			typ:            if is_catalog { new_varchar_value('CATALOG') } else { row[3] }
			estimated_rows: estimated_rows
			total_bytes:    total
			used_bytes:     row[7].int_value()
			reclaimable:    total - row[15].int_value()
		}
	}
	order := show_storage_sort(objects, stmt.order)

	mut rows := []Row{}
	for i in order {
		object := unsafe { &objects[i] }
		utilization := if thousandths := object.utilization() {
			new_numeric_value('${thousandths / 1000}.${thousandths % 1000:03}')
		} else {
			new_null_value(.is_numeric)
		}
		estimated_rows := if n := object.estimated_rows {
			new_bigint_value(n)
		} else {
			new_null_value(.is_bigint)
		}
		total_size := show_storage_size(object.total_bytes)!
		reclaimable := show_storage_size(object.reclaimable)!
		// A local with copies, because -autofree does not free a map literal
		// that is an argument.
		data := {
			'OBJECT_NAME':    object.name.clone()
			'OBJECT_TYPE':    object.typ.clone()
			'ESTIMATED_ROWS': estimated_rows.clone()
			'TOTAL_SIZE':     total_size.clone()
			'UTILIZATION':    utilization.clone()
			'RECLAIMABLE':    reclaimable.clone()
		}
		rows << new_row(data)
	}

	// A local, because -autofree does not free a call result that is an
	// argument of a call in a return.
	columns := show_storage_columns()
	return new_result(columns, rows, elapsed_parse, t.elapsed())
}

// show_storage_size is a number of bytes, as FORMAT_SIZE makes it.
fn show_storage_size(bytes i64) !Value {
	// A local, because -autofree does not free an array literal that is an
	// argument.
	args := [new_bigint_value(bytes)]
	return func_format_size(FunctionContext{ conn: unsafe { nil } }, args)!
}
