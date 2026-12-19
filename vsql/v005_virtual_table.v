// v005_virtual_table.v contains CREATE VIRTUAL TABLE, which is not part of
// the standard. It defines the columns of a virtual table. When vsql reads the
// table, a function gives its rows (see Connection.create_virtual_table).

module vsql

// virtual_table_not_a_statement is the error for a CREATE VIRTUAL TABLE that
// you run as a statement. You can use it only to register a virtual table,
// with a function that gives its rows.
fn virtual_table_not_a_statement() IError {
	return sqlstate_42601('CREATE VIRTUAL TABLE can only be used to register a virtual table')
}

// parse_virtual_table parses the CREATE VIRTUAL TABLE of a virtual table. It
// returns an error for a CREATE TABLE, and for the form of SQLite, which has
// USING and a module instead of columns. The statement is a TableDefinition.
// The caller frees its nodes with free_ast_boxes after it copies them.
fn parse_virtual_table(create_table string) !ParsedSQL {
	tokens := tokenize(create_table)!
	parsed := parse_statement_boxes(tokens, create_table, create_table, true) or {
		if tokens.len > 4 && tokens[0].token == token_create && tokens[1].token == token_virtual
			&& tokens[2].token == token_table && tokens.any(it.token == token_using) {
			drop_error(err)
			return sqlstate_42601('CREATE VIRTUAL TABLE has columns rather than USING, such as CREATE VIRTUAL TABLE t (x INTEGER)')
		}

		return err
	}
	stmt := parsed.stmt
	if stmt is TableDefinition {
		if stmt.is_virtual {
			return parsed
		}
	}
	free_ast_boxes(parsed.ast_boxes)

	return sqlstate_42601('must provide a CREATE VIRTUAL TABLE statement')
}

// virtual_table_definition is a CREATE VIRTUAL TABLE (V005-01). Each of its
// columns has only a name and a type.
fn (mut p Parser) virtual_table_definition() !Stmt {
	p.expect(token_create)!
	p.expect(token_virtual)!
	p.expect(token_table)!
	table_name := p.table_name()!
	p.expect(token_operator_left_paren)!
	mut elements := []TableElement{}
	for {
		name := p.column_name()!
		// A local, because -autofree does not free the fields of a struct when a
		// later field fails.
		typ := p.data_type()!
		elements << TableElement(Column{
			name: name
			typ:  typ
		})
		if !p.accept(token_operator_comma) {
			break
		}
	}
	p.expect(token_operator_right_paren)!
	p.flag(vsql_create_virtual_table)

	return Stmt(TableDefinition{
		table_name:     table_name
		table_elements: elements
		is_virtual:     true
	})
}
