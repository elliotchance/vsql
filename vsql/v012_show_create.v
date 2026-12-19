// v012_show_create.v contains SHOW CREATE, which is not part of the standard.
// It returns the SQL that creates an object again.

module vsql

import strings
import time

// ShowCreateKind is the kind of object of a SHOW CREATE.
enum ShowCreateKind {
	sequence
	table
	view
}

// ShowCreatePart is a kind of part of a table, for SHOW CREATE TABLE with
// ONLY (V013-02) or WITHOUT (V013-03). Each part of the table is one kind.
@[flag]
enum ShowCreatePart {
	columns
	primary_key
	unique
	foreign_keys
	checks
	indexes
}

// show_create_all_parts are all of the kinds of ShowCreatePart. SHOW CREATE
// TABLE without ONLY or WITHOUT has all of them.
const show_create_all_parts = ShowCreatePart.columns | .primary_key | .unique | .foreign_keys | .checks | .indexes

// ShowCreateStatement is a SHOW CREATE. Each kind of object has its own Feature
// ID: SEQUENCE is V012-01, TABLE is V013-01 and VIEW is V014-01.
//
//   SHOW CREATE { SEQUENCE <sequence generator name>
//     | TABLE <table name> [ { ONLY | WITHOUT } <part> [ , <part> ]... ]
//     | VIEW <table name> }
//
//   <part> ::= COLUMNS | PRIMARY KEY | UNIQUE | FOREIGN KEYS | CHECKS
//     | CONSTRAINTS | INDEXES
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
//
// TABLE with ONLY has only the parts of the table of those kinds (see
// table_definition). TABLE with WITHOUT has the parts of all of the other
// kinds. CONSTRAINTS is PRIMARY KEY, UNIQUE, FOREIGN KEYS and CHECKS.
struct ShowCreateStatement {
	kind  ShowCreateKind
	name  Identifier
	parts ShowCreatePart = show_create_all_parts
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
		token_sequence {
			p.flag(vsql_show_create_sequence)
			ShowCreateStatement{
				kind: .sequence
				name: p.sequence_generator_name()!
			}
		}
		token_table {
			p.flag(vsql_show_create_table)
			// A local, because -autofree frees a local when the error
			// returns, but not a field of a struct literal that the error
			// stops.
			name := p.table_name()!
			parts := p.show_create_parts()!
			ShowCreateStatement{
				kind:  .table
				name:  name
				parts: parts
			}
		}
		token_view {
			p.flag(vsql_show_create_view)
			ShowCreateStatement{
				kind: .view
				name: p.table_name()!
			}
		}
		else {
			p.pos--
			unhandled()
		}
	}
}

// show_create_parts are the kinds of parts of a SHOW CREATE TABLE:
//
// - With ONLY (V013-02), the kinds in the list.
// - With WITHOUT (V013-03), all of the kinds that are not in the list.
// - Without ONLY or WITHOUT, all of the kinds.
fn (mut p Parser) show_create_parts() !ShowCreatePart {
	if p.accept(token_only) {
		p.flag(vsql_show_create_only)
		return p.show_create_part_list()!
	}
	if p.accept(token_without) {
		p.flag(vsql_show_create_without)
		mut parts := show_create_all_parts
		parts.clear(p.show_create_part_list()!)
		return parts
	}

	return show_create_all_parts
}

// show_create_part_list is the list of kinds of parts after ONLY or WITHOUT. A
// kind can be in the list only one time.
fn (mut p Parser) show_create_part_list() !ShowCreatePart {
	mut parts := ShowCreatePart.zero()
	for {
		part := p.show_create_part()!
		if parts.has(part) {
			return sqlstate_42601('a kind of part is in the list more than one time')
		}
		parts.set(part)
		if !p.accept(token_operator_comma) {
			return parts
		}
	}
}

// show_create_part is one kind of part in the list after ONLY or WITHOUT.
// CONSTRAINTS is more than one kind.
fn (mut p Parser) show_create_part() !ShowCreatePart {
	token := p.peek()
	p.pos++
	match token {
		token_columns {
			return .columns
		}
		token_primary {
			p.expect(token_key)!
			return .primary_key
		}
		token_unique {
			return .unique
		}
		token_foreign {
			p.expect(token_keys)!
			return .foreign_keys
		}
		token_constraints {
			return .primary_key | .unique | .foreign_keys | .checks
		}
		token_indexes {
			return .indexes
		}
		else {
			// CHECKS is not a keyword.
			if token == token_literal_identifier && p.tokens[p.pos - 1].is_word(p.text, 'CHECKS') {
				return .checks
			}
			p.pos--
			return unhandled()
		}
	}
}

fn (stmt ShowCreateStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	definition := stmt.definition(mut conn)!

	// Locals, because -autofree does not free an array literal or a call
	// result that is an argument (see ShowStorageStatement.execute).
	mut rows := []Row{cap: 1}
	rows << new_row({
		'DEFINITION': new_varchar_value(definition)
	})
	columns := [show_create_column()]
	return new_result(columns, rows, elapsed_parse, t.elapsed())
}

// definition is the SQL that creates the object again.
fn (stmt ShowCreateStatement) definition(mut conn Connection) !string {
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

			// Locals, because -autofree does not free a call result that is a
			// receiver.
			bytes := view.bytes()
			text := bytes.bytestr()
			return text + ';'
		}
		else {
			table := catalog.storage.tables[id] or {
				if id in catalog.storage.views {
					return sqlstate_42601('${name} is a view, not a table')
				}
				return sqlstate_42p01('table', name.str()) // table does not exist
			}
			// execute already has the read connection. Thus, the indexes come
			// from the storage, and not from CatalogConnection.indexes, which
			// opens a read connection again. On Windows, the second read
			// connection replaces the file lock of the first, and the first lock
			// then stays locked until the process stops.
			mut indexes := []Index{}
			for _, index in catalog.storage.indexes {
				if index.table_name.storage_id() == id && !table.is_constraint_index(index) {
					indexes << index
				}
			}
			indexes.sort(a.sort_key() < b.sort_key())

			return table_definition(table, indexes, stmt.parts)!
		}
	}
}

// table_definition is the SQL of SHOW CREATE TABLE, with only the parts of
// the kinds in parts:
//
// - With COLUMNS, it is a CREATE TABLE. The CREATE TABLE has the columns, and
//   the constraints of the other kinds in parts. A NOT NULL is part of its
//   column.
// - Without COLUMNS, each constraint of a kind in parts is an ALTER TABLE ADD
//   CONSTRAINT. The order is PRIMARY KEY, UNIQUE, CHECK and then FOREIGN KEY.
//   Thus a FOREIGN KEY comes after the key that it can reference.
// - With INDEXES, a CREATE INDEX for each index comes at the end.
//
// Two lists can together have all of the kinds, with no kind in both lists.
// Then their parts together are the same as the table. Each constraint keeps
// its name, also when it is a default name.
fn table_definition(table Table, indexes []Index, parts ShowCreatePart) !string {
	mut statements := []string{}
	if parts.has(.columns) {
		// An assignment does not free the field that it replaces, so each
		// replaced field is freed first. The free of a typed array also frees
		// each element.
		mut t := table
		if !parts.has(.primary_key) {
			$if autofree {
				$if !vsql_arena ? {
					unsafe { t.primary_key.free() }
				}
			}
			t.primary_key = []string{}
			t.primary_key_name = ''
			t.primary_key_characteristics = ConstraintCharacteristics{}
		}
		if !parts.has(.unique) {
			$if autofree {
				$if !vsql_arena ? {
					unsafe { t.unique_constraints.free() }
				}
			}
			t.unique_constraints = []UniqueConstraint{}
		}
		if !parts.has(.foreign_keys) {
			$if autofree {
				$if !vsql_arena ? {
					unsafe { t.foreign_keys.free() }
				}
			}
			t.foreign_keys = []ForeignKey{}
		}
		if !parts.has(.checks) {
			$if autofree {
				$if !vsql_arena ? {
					unsafe { t.check_constraints.free() }
				}
			}
			t.check_constraints = []CheckConstraintDefinition{}
		}
		statements << t.str()
	} else {
		table_name := table.name.storage_sql()
		alter := 'ALTER TABLE ${table_name} ADD CONSTRAINT'
		if parts.has(.primary_key) && table.primary_key.len > 0 {
			// Locals, because -autofree does not free a call result in an
			// interpolation.
			name := delimit_identifier(table.primary_key_name)
			mut columns := []string{cap: table.primary_key.len}
			for column in table.primary_key {
				columns << delimit_identifier(column)
			}
			joined := columns.join(', ')
			characteristics := table.primary_key_characteristics.str()
			statements << '${alter} ${name} PRIMARY KEY (${joined})${characteristics};'
		}
		if parts.has(.unique) {
			for constraint in table.unique_constraints {
				// Locals, because -autofree does not free a call result in an
				// interpolation.
				name := delimit_identifier(constraint.name)
				text := constraint.str()
				statements << '${alter} ${name} ${text};'
			}
		}
		if parts.has(.checks) {
			for constraint in table.check_constraints {
				// Locals, because -autofree does not free a call result in an
				// interpolation.
				name := delimit_identifier(constraint.name.entity_name)
				text := constraint.str()
				statements << '${alter} ${name} ${text};'
			}
		}
		if parts.has(.foreign_keys) {
			for key in table.foreign_keys {
				// Locals, because -autofree does not free a call result in an
				// interpolation.
				name := delimit_identifier(key.name)
				text := key.str()
				statements << '${alter} ${name} ${text};'
			}
		}
	}
	// Locals and a builder, because -autofree does not free a call result that
	// is an argument, or the old value of "+=".
	joined := statements.join('\n')
	without := without_catalog_qualifiers(joined)!
	mut sb := strings.new_builder(without.len)
	sb.write_string(without)
	if parts.has(.indexes) {
		for index in indexes {
			index_text := index.str()
			sb.write_u8(`\n`)
			sb.write_string(index_text)
		}
	}
	definition := sb.str()

	return definition.trim_left('\n')
}
