module vsql

import time

// ISO/IEC 9075-2:2023, 19.1, <set session characteristics statement>
//
// This file contains SET SESSION CHARACTERISTICS, which sets characteristics of
// the SQL-session.
//
// These are the enduring transaction characteristics. An SQL-transaction has
// them, if a SET TRANSACTION or START TRANSACTION does not change them. The
// statement does not change the current SQL-transaction, so it can be in one.

struct SetSessionCharacteristicsStatement {
	modes []TransactionMode
}

fn (stmt SetSessionCharacteristicsStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// ISO/IEC 9075-2:2023, 19.1, <set session characteristics statement>, Syntax Rules, 1
	check_transaction_modes(stmt.modes)!

	mut characteristics := conn.enduring_transaction
	for mode in stmt.modes {
		match mode {
			// ISO/IEC 9075-2:2023, 19.1, <set session characteristics statement>, General Rules, 1 and 2
			IsolationLevel {
				characteristics = TransactionCharacteristics{
					...characteristics
					isolation_level: mode
				}
			}
			// ISO/IEC 9075-2:2023, 19.1, <set session characteristics statement>, General Rules, 3
			TransactionAccessMode {
				characteristics = TransactionCharacteristics{
					...characteristics
					read_only: mode == .read_only
				}
			}
			// ISO/IEC 9075-2:2023, 19.1, <set session characteristics statement>, General Rules, 4
			DiagnosticsSize {
				characteristics = TransactionCharacteristics{
					...characteristics
					condition_area_limit: condition_area_limit(mut conn, params, mode)!
				}
			}
		}
	}
	conn.enduring_transaction = characteristics

	return new_result_msg('SET SESSION CHARACTERISTICS', elapsed_parse, t.elapsed())
}

fn (stmt SetSessionCharacteristicsStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SET SESSION CHARACTERISTICS')
}

// set_session_characteristics_statement is a <set session characteristics
// statement>, which is flagged with F761. Each <session characteristic> is a
// transaction mode, which can start with TRANSACTION.
fn (mut p Parser) set_session_characteristics_statement() !Stmt {
	p.expect(token_set)!
	p.expect(token_session)!
	p.expect(token_characteristics)!
	p.expect(token_as)!
	p.expect(token_transaction)!
	mut modes := []TransactionMode{}
	modes << p.transaction_mode()!
	for p.accept(token_operator_comma) {
		p.accept(token_transaction)
		modes << p.transaction_mode()!
	}
	p.flag('F761')

	return Stmt(SetSessionCharacteristicsStatement{modes})
}
