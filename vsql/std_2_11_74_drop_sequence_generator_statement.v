module vsql

import time

// ISO/IEC 9075-2:2023, 11.74, <drop sequence generator statement>
//
// This file contains DROP SEQUENCE.

// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT. vsql does not record the objects that use a sequence (a column
// default or a view cannot use NEXT VALUE FOR), so CASCADE and RESTRICT are the
// same.
struct DropSequenceGeneratorStatement {
	sequence_name Identifier
	behavior      string // CASCADE or RESTRICT
	if_exists     bool   // V107-02, a missing sequence is not an error
}

fn (stmt DropSequenceGeneratorStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// A sequence cannot be in a schema that does not exist.
	name := conn.temporary_object(`Q`, stmt.sequence_name) or {
		conn.resolve_schema_identifier(stmt.sequence_name) or {
			if stmt.if_exists && err is SQLState3F000 {
				return new_result_msg('DROP SEQUENCE 0', elapsed_parse, t.elapsed())
			}

			return err
		}
	}
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	// ISO/IEC 9075-2:2023, 11.74, <drop sequence generator statement>, Syntax Rules, 2
	sequence := catalog.storage.sequence(name) or {
		if stmt.if_exists && err is SQLState42P01 {
			return new_result_msg('DROP SEQUENCE 0', elapsed_parse, t.elapsed())
		}

		return err
	}
	// ISO/IEC 9075-2:2023, 11.74, <drop sequence generator statement>, General Rules, 2
	catalog.storage.delete_sequence(name, sequence.tid)!

	return new_result_msg('DROP SEQUENCE 1', elapsed_parse, t.elapsed())
}

fn (stmt DropSequenceGeneratorStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP SEQUENCE')
}

// drop_sequence_generator_statement is a <drop sequence generator statement>,
// which is flagged with T176. Without a <drop behavior>, the behavior is
// RESTRICT (V107-01). IF EXISTS is not in the standard (V107-02).
fn (mut p Parser) drop_sequence_generator_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_sequence)!
	if_exists := p.if_exists()
	if if_exists {
		p.flag(vsql_drop_sequence_if_exists)
	}
	name := p.sequence_generator_name()!
	p.flag('T176')
	behavior := p.optional_drop_behavior() or {
		p.flag(vsql_drop_sequence_behavior)
		'RESTRICT'
	}

	return Stmt(DropSequenceGeneratorStatement{
		sequence_name: name
		behavior:      behavior
		if_exists:     if_exists
	})
}
