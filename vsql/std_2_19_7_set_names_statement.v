module vsql

import time

// ISO/IEC 9075-2:2023, 19.7, <set names statement>
//
// This file contains SET NAMES, which sets the default character set of the
// SQL-session for a <character string literal>.
//
// vsql has four character sets, and all of them use UTF-8. SET NAMES can name
// any of them. A <character string literal> without an introducer is still
// UTF8 (#2375).

struct SetNamesStatement {
	value ValueSpecification
}

fn (stmt SetNamesStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	mut c := Compiler{
		conn:   conn
		params: params
	}

	// ISO/IEC 9075-2:2023, 19.7, <set names statement>, Syntax Rules, 1
	// ISO/IEC 9075-2:2023, 19.7, <set names statement>, General Rules, 1
	value := session_name_value(mut conn, mut c, stmt.value, 'SET NAMES')!

	// The value is a <character set name>, such as 'SQL_TEXT' or
	// 'INFORMATION_SCHEMA.UTF8'. A name without a schema can also be an
	// identifier with spaces around it, or a delimited identifier.
	//
	// ISO/IEC 9075-2:2023, 19.7, <set names statement>, General Rules, 2
	name := normalize_identifier(value) or { '' }
	if name !in character_set_names {
		character_set_from_text(value.trim_space()) or { return sqlstate_2c000(value) }
	}

	return new_result_msg('SET NAMES', elapsed_parse, t.elapsed())
}

fn (stmt SetNamesStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SET NAMES')
}

// set_names_statement is a <set names statement>, which is flagged with F461
// and F761.
fn (mut p Parser) set_names_statement() !Stmt {
	p.expect(token_set)!
	p.expect(token_names)!
	p.flag('F461')
	p.flag('F761')

	return Stmt(SetNamesStatement{p.value_specification()!})
}
