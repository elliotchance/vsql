module vsql

import time

// ISO/IEC 9075-2:2023, 17.6, <release savepoint statement>
//
// Destroy a savepoint.

struct ReleaseSavepointStatement {
	name string
}

fn (stmt ReleaseSavepointStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// ISO/IEC 9075-2:2023, 17.6, <release savepoint statement>, General Rules, 1 and 3
	conn.drop_savepoints(conn.savepoint_index(stmt.name)!)

	// The changes so far can't be undone any more, so they aren't needed.
	// The undo log outlives the statement (see arena_pause).
	if conn.savepoints.len == 0 {
		arena_h := arena_pause()
		for _, mut catalog in conn.catalogs {
			catalog.storage.undo.recording = false
			free_undo_entries(mut catalog.storage.undo.entries)
		}
		arena_resume(arena_h)
	}

	return new_result_msg('RELEASE SAVEPOINT', elapsed_parse, t.elapsed())
}

fn (stmt ReleaseSavepointStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN RELEASE SAVEPOINT')
}
