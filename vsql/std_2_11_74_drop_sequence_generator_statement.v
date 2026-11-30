module vsql

import time

// ISO/IEC 9075-2:2023, 11.74, <drop sequence generator statement>
//
// Destroy an external sequence generator.

// The behavior is RESTRICT when it's not provided (the standard requires it).
// Nothing can depend on a sequence yet (such as a column default), so CASCADE
// and RESTRICT are the same.
struct DropSequenceGeneratorStatement {
	sequence_name Identifier
	behavior      string // CASCADE or RESTRICT
	if_exists     bool   // V107-02, a sequence that doesn't exist isn't an error
}

fn (stmt DropSequenceGeneratorStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// A sequence can't exist in a schema that doesn't exist.
	name := conn.resolve_schema_identifier(stmt.sequence_name) or {
		if stmt.if_exists && err is SQLState3F000 {
			return new_result_msg('DROP SEQUENCE 0', elapsed_parse, t.elapsed())
		}

		return err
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
// which is flagged with T176. Without a <drop behavior> it's RESTRICT
// (V103-05), and IF EXISTS isn't in the standard (V103-06).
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
