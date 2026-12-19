module vsql

import time

// ISO/IEC 9075-2:2023, 14.8, <delete statement: positioned>
//
// This file contains DELETE ... WHERE CURRENT OF, which deletes the current row
// of a cursor.

// DeleteStatementPositioned is a <delete statement: positioned>.
struct DeleteStatementPositioned {
	table_name Identifier
	// correlation_name is empty if there is no correlation name.
	correlation_name Identifier
	cursor_name      string
}

fn (stmt DeleteStatementPositioned) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	mut cursor := conn.current_row(stmt.cursor_name, stmt.table_name)!
	// A local, because -autofree does not free a struct literal that
	// is a receiver.
	result_literal := DeleteStatementSearched{
		table_name:       stmt.table_name
		correlation_name: stmt.correlation_name
		current_of:       cursor
	}
	result := result_literal.execute(mut conn, params, elapsed_parse)!

	// Then the cursor is before the next row, or after the last row.
	//
	// ISO/IEC 9075-2:2023, 15.6, Effect of a positioned delete, General Rules, 13
	cursor.on_row = false

	return result
}

fn (stmt DeleteStatementPositioned) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DELETE WHERE CURRENT OF')
}

// target_correlation_name is the optional [ [ AS ] <correlation name> ] of the
// target table of a DELETE or UPDATE. Without a correlation name, it is an
// empty Identifier.
//
// ISO/IEC 9075-2:2023, 14.8, <delete statement: positioned>, Format
// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, Format
// ISO/IEC 9075-2:2023, 14.13, <update statement: positioned>, Format
// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, Format
fn (mut p Parser) target_correlation_name() !Identifier {
	if p.accept(token_as) {
		return p.correlation_name()!
	}
	if p.peek() == token_literal_identifier || is_non_reserved_word(p.peek()) {
		return p.correlation_name()!
	}

	return Identifier{}
}
