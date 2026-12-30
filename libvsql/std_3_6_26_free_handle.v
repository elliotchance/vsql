module libvsql

// ISO/IEC 9075-3:2003, 6.26, FreeHandle
//
// This file contains FreeHandle, which frees an SQL-environment, an
// SQL-connection, an SQL-statement or a CLI descriptor area.
//
// Each handle must identify an allocated resource of its type, and its
// diagnostics area is emptied (General Rules 2, 3.a.i, 3.a.iii, 3.b.i,
// 3.b.iii, 3.c.i, 3.c.iii, 3.d.i and 3.d.iii). When FreeHandle frees a
// statement, it also ends its SQL-transaction if AUTOCOMMIT is on (see
// autocommit.v).

@[export: 'SQLFreeHandle']
fn sql_free_handle(handle_type i16, handle SQLInteger) i16 {
	entry := enter(handle_type, i64(handle))
	defer {
		entry.leave()
	}
	h := i64(handle)

	match handle_type {
		sql_handle_env {
			mut env := cli_envs[h] or { return sql_invalid_handle }
			env.diag.clear()

			// - 3.a.iv. The SQL-environment must not have an allocated
			// SQL-connection (HY010, CLI-specific condition — function sequence
			// error).
			for _, dbc in cli_dbcs {
				if dbc.env == h {
					return env.diag.error(cli_error('HY010', 'function sequence error'))
				}
			}

			// - 3.a.v. FreeHandle frees the SQL-environment.
			cli_envs.delete(h)
		}
		sql_handle_dbc {
			mut dbc := cli_dbcs[h] or { return sql_invalid_handle }
			dbc.diag.clear()

			// - 3.b.iv. The application must disconnect the SQL-connection
			// first (HY010, CLI-specific condition — function sequence error).
			if dbc.conn != none {
				return dbc.diag.error(cli_error('HY010', 'function sequence error'))
			}

			// - 3.b.v. FreeHandle frees the SQL-connection.
			cli_dbcs.delete(h)

			// VSQLConnect allocates an SQL-environment for each
			// SQL-connection, and the application does not have its handle.
			if dbc.owns_env {
				cli_envs.delete(dbc.env)
			}
		}
		sql_handle_stmt {
			// - 3.c.vii, 3.c.viii, 3.c.ix. FreeHandle closes an open cursor,
			// and frees the statement and its automatically allocated
			// descriptors.
			mut stmt := cli_stmts[h] or { return sql_invalid_handle }
			stmt.diag.clear()

			// - 3.c.v, 3.c.vi. The SQL-connection of the statement becomes the
			// current SQL-connection. The statement must not wait for the
			// values of deferred parameters (HY010, CLI-specific condition —
			// function sequence error).
			stmt.invoke(false) or { return stmt.diag.error(err) }
			stmt.destroy_cursor()
			autocommit(mut stmt.diag, stmt.dbc, true) or { return stmt.diag.error(err) }

			free_stmt(h)
		}
		sql_handle_desc {
			mut desc := cli_descs[h] or { return sql_invalid_handle }
			desc.diag.clear()

			// - 3.d.v. The SQL-connection of the descriptor becomes the current
			// SQL-connection.
			desc.invoke() or { return desc.diag.error(err) }

			// - 3.d.vi. See 5.11, "Deferred parameter check".
			check_desc_deferred(h) or { return desc.diag.error(err) }

			// - 3.d.viii. The application can free only a descriptor that it
			// allocated (HY017, CLI-specific condition — invalid use of
			// automatically-allocated descriptor handle).
			if desc.stmt != 0 {
				return desc.diag.error(cli_error('HY017', 'invalid use of automatically-allocated descriptor handle'))
			}

			// - 3.d.ix, 3.d.x, 3.d.xi. See free_desc.
			free_desc(h)
		}
		else {
			return sql_invalid_handle
		}
	}

	return sql_success
}
