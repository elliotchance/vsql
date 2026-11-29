// v005_virtual_table.v contains CREATE VIRTUAL TABLE, which isn't part of the
// standard. It defines the columns of a virtual table, whose rows are provided
// by a function when it's read (see Connection.register_virtual_table).

module vsql

// virtual_table_not_a_statement is the error for a CREATE VIRTUAL TABLE that's
// run as a statement, rather than registered with a function that provides its
// rows.
fn virtual_table_not_a_statement() IError {
	return sqlstate_42601('CREATE VIRTUAL TABLE can only be used to register a virtual table')
}

// parse_virtual_table parses the CREATE VIRTUAL TABLE of a virtual table. A
// CREATE TABLE isn't allowed, and neither is the form of SQLite, which has
// USING and a module instead of columns.
fn parse_virtual_table(create_table string) !TableDefinition {
	tokens := tokenize(create_table)!
	mut stack := []YYSymType{}
	stmt, _ := parse_statement(tokens, create_table, create_table, mut stack) or {
		if tokens.len > 4 && tokens[0].token == token_create && tokens[1].token == token_virtual
			&& tokens[2].token == token_table && tokens.any(it.token == token_using) {
			return sqlstate_42601('CREATE VIRTUAL TABLE has columns rather than USING, such as CREATE VIRTUAL TABLE t (x INTEGER)')
		}

		return err
	}
	if stmt is TableDefinition {
		if stmt.is_virtual {
			return stmt
		}
	}

	return sqlstate_42601('must provide a CREATE VIRTUAL TABLE statement')
}
