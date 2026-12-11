// Transactions that stay open across the runs of a QUERY tab.
//
// Every request opens its own connection (see App.open), so the SQL of a tab
// runs on a new connection. A run can leave a transaction open (such as with
// START TRANSACTION). Then the app keeps the connection for the tab until the
// transaction ends. The next runs of the tab (and the changes to its rows) use
// that connection. The transaction ends with:
// - a COMMIT or ROLLBACK in the SQL,
// - the Commit or Rollback button of the tab,
// - closing the tab, which rolls it back.
// Everything else (the sidebar, the other tabs, and the tabs and history in
// VSQL_APP) uses its own connections, so it only sees committed data.
//
// The connections are in the memory of the app. So a page that loads again
// still has them, and the app rolls them back when it stops. They do not time
// out.
//
// Only a READ COMMITTED (or READ UNCOMMITTED) transaction can stay open. While
// it is open, the app saves the tabs and history on other connections. These
// isolation levels stop that:
// - SERIALIZABLE: nothing else can commit until the transaction ends (see
//   isolation.v).
// - REPEATABLE READ: another connection cannot change a row again while the
//   snapshot is older than the change.
// So the app rolls back a transaction at one of these levels at the end of the
// run.
module app

import sync
import vsql

// isolation_levels are what can be chosen for the transactions of a QUERY tab.
// The first is the level of the app (see the -isolation option).
// kept_isolation_levels are the ones that can be left open, see above.
const isolation_levels = ['', 'READ COMMITTED', 'REPEATABLE READ', 'SERIALIZABLE']
const kept_isolation_levels = ['READ COMMITTED', 'READ UNCOMMITTED']

// TabConnection is the connection that the SQL of a QUERY tab runs on. While
// App.transactions keeps it, only one request at a time can use it (see
// tab_connection).
@[heap]
struct TabConnection {
mut:
	conn &vsql.Connection
	mu   &sync.Mutex = sync.new_mutex()
	// kept is true while it is in App.transactions, which is while it has a
	// transaction open.
	kept bool
}

// tab_connection is the connection to run the SQL of a QUERY tab on. Give it to
// release_tab_connection after the run. If the tab has a transaction open, it is
// the connection of that transaction. It waits for another request that uses
// that connection. If not, it is a new connection with the isolation level and
// access mode of the tab.
fn (a &App) tab_connection(tab Tab) !&TabConnection {
	if kept := a.kept_connection(tab.ref()) {
		return kept
	}

	mut conn := a.open()!
	mut modes := []string{}
	if tab.isolation_level in isolation_levels && tab.isolation_level != '' {
		modes << 'ISOLATION LEVEL ${tab.isolation_level}'
	}
	if tab.read_only {
		modes << 'READ ONLY'
	}
	if modes.len > 0 {
		conn.query('SET SESSION CHARACTERISTICS AS TRANSACTION ${modes.join(', ')}') or {
			conn.close()
			return err
		}
	}

	return &TabConnection{
		conn: conn
	}
}

// kept_connection is the connection of a tab that has a transaction open (see
// tab_connection), once no other request is using it.
fn (a &App) kept_connection(ref string) ?&TabConnection {
	mut kept := &TabConnection(unsafe { nil })
	rlock a.transactions {
		if t := a.transactions[ref] {
			kept = t
		}
	}
	if isnil(kept) {
		return none
	}
	kept.mu.lock()
	// The transaction may have ended while this was waiting.
	if !kept.kept {
		kept.mu.unlock()
		return none
	}

	return kept
}

// release_tab_connection is called when a request has finished with the
// connection of a QUERY tab (see tab_connection). If the connection has a
// transaction open, the app keeps it for the tab. If not, the app closes it.
fn (a &App) release_tab_connection(ref string, mut tc TabConnection) ! {
	mut conn := tc.conn
	mut failure := ''
	level := conn.transaction_isolation_level()
	if conn.in_transaction() && level !in kept_isolation_levels {
		conn.query('ROLLBACK') or {}
		failure = "The transaction was rolled back: a ${level} transaction can't be left open, since the app couldn't save its tabs and history until it ends. Choose READ COMMITTED for the tab, or end the transaction in the same run."
	}
	if failure == '' && conn.in_transaction() {
		if tc.kept {
			tc.mu.unlock()
		} else {
			tc.kept = true
			lock a.transactions {
				a.transactions[ref] = tc
			}
		}
		return
	}

	if tc.kept {
		tc.kept = false
		lock a.transactions {
			a.transactions.delete(ref)
		}
		tc.mu.unlock()
	}
	conn.close()
	if failure != '' {
		return error(failure)
	}
}

// has_transaction is true if a tab (by its ref) has a transaction open.
fn (a &App) has_transaction(ref string) bool {
	return rlock a.transactions {
		ref in a.transactions
	}
}

// end_transaction runs COMMIT or ROLLBACK (stmt) on the transaction that is
// open on a tab, and returns its message. It is an error if the tab has no
// open transaction.
fn (a &App) end_transaction(ref string, stmt string) !string {
	mut tc := a.kept_connection(ref) or {
		return error('there is no transaction open on this tab')
	}
	mut conn := tc.conn
	result := conn.query(stmt) or {
		a.release_tab_connection(ref, mut tc) or {}
		return err
	}
	a.release_tab_connection(ref, mut tc)!

	return result.msg
}

// run_tab runs the SQL of a QUERY tab on its connection (see tab_connection),
// like run_query.
fn (a &App) run_tab(tab Tab, query_text string, params Params, schema string, explain bool) !(TabResult, History) {
	mut tc := a.tab_connection(tab)!
	mut conn := tc.conn
	result, h := a.run_query(mut conn, query_text, params, tab.catalog, schema, explain) or {
		a.release_tab_connection(tab.ref(), mut tc) or {}
		return err
	}
	// The result is kept, so the error is part of its output (see TabResult).
	a.release_tab_connection(tab.ref(), mut tc) or {
		return TabResult{
			...result
			output: '<p class="error">${html_escape(err.msg())}</p>${result.output}'
		}, h
	}

	return result, h
}

// transaction_mark is next to the title of a tab that has a transaction open.
fn (a &App) transaction_mark(t Tab) string {
	return if a.has_transaction(t.ref()) {
		' <span class="transaction-mark" title="A transaction is open" aria-hidden="true">TX</span>'
	} else {
		''
	}
}
