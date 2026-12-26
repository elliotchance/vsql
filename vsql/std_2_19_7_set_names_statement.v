module vsql

import time

// ISO/IEC 9075-2:2023, 19.7, <set names statement>
//
// This file contains SET NAMES, which sets the default character set of the
// SQL-session for a <character string literal>.
//
// SET NAMES can name any character set: one of the four predefined ones, or
// one that CREATE CHARACTER SET created. All of them use UTF-8. vsql keeps the
// name of a created one, so that DROP CHARACTER SET cannot drop it (see
// drop_character_set). A <character string literal> without an introducer has
// the character set of SET NAMES. Thus, after SET NAMES SQL_CHARACTER, such a
// literal can only have the characters of SQL_CHARACTER (22021).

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
	name := normalize_identifier(value) or {
		drop_error(err)
		''
	}
	mut names := ?Identifier(none)
	mut character_set := CharacterSetName{
		schema: information_schema_name
		name:   name
	}
	if name !in character_set_names {
		character_set = character_set_from_text(value.trim_space()) or {
			drop_error(err)
			return sqlstate_2c000(value)
		}
		if !character_set.is_predefined() {
			conn.character_set(character_set) or {
				drop_error(err)
				return sqlstate_2c000(value)
			}

			names = Identifier{
				catalog_name: conn.current_catalog
				schema_name:  character_set.schema
				entity_name:  character_set.name
			}
		}
	}

	// The character set is the character set of each <character string
	// literal> without an introducer in the statements that come after it.
	//
	// ISO/IEC 9075-2:2023, 19.7, <set names statement>, General Rules, 3
	conn.drop_names()
	conn.names = names
	conn.literal_character_set = if character_set.type_name() == utf8_character_set_name {
		''
	} else {
		character_set.type_name()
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

// drop_names removes the character set of SET NAMES, and frees it. -autofree
// does not free the old value of a field that is assigned through a reference.
// The function is manualfree, so the old value is freed only one time.
@[manualfree]
fn (mut conn Connection) drop_names() {
	if names := conn.names {
		drop_identifier(&names)
	}
	conn.names = none
}
