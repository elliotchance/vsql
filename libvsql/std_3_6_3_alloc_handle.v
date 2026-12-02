module main

// ISO/IEC 9075-3:2003, 6.3, AllocHandle
//
// This file contains AllocHandle, which allocates an SQL-environment, an
// SQL-connection, an SQL-statement or a CLI descriptor area, and returns its
// handle.
//
// There is no limit on the number of handles, because vsql uses freed handles
// again (see 4.4.1, "Handles"). Memory would run out before all of the
// handles are allocated (General Rules 3.a.i, 3.b.iv, 3.c.v and 3.d.v).
//
// Memory is not limited (see 4.4.1, "Handles"), and the allocation of a
// resource is always possible. Thus, General Rules 3.a.ii.1, 3.a.ii.2, 3.b.v.1,
// 3.b.v.2, 3.c.vii, 3.c.viii, 3.d.vii.1 and 3.d.vii.2 cannot occur, and there
// is never a skeleton SQL-environment. The diagnostics area of the
// SQL-environment or SQL-connection is emptied (General Rules 3.b.iii, 3.c.iii
// and 3.d.iii).

@[export: 'SQLAllocHandle']
fn sql_alloc_handle(handle_type i16, input_handle SQLInteger, output_handle &SQLInteger) i16 {
	entry := enter(alloc_input_type(handle_type), i64(input_handle))
	defer {
		entry.leave()
	}
	ih := i64(input_handle)

	match handle_type {
		sql_handle_env {
			// - 3.a.ii.3. AllocHandle allocates the SQL-environment and returns
			// its new handle in OutputHandle.
			if output_handle == unsafe { nil } {
				return sql_error
			}
			h := new_handle()
			envs[h] = &Env{}
			unsafe {
				*output_handle = SQLInteger(h)
			}
		}
		sql_handle_dbc {
			// - 3.b.i. InputHandle must be an allocated SQL-environment. If
			// not, OutputHandle becomes zero and AllocHandle returns
			// SQL_INVALID_HANDLE.
			mut env := envs[ih] or { return set_zero(output_handle, sql_invalid_handle) }
			env.diag.clear()
			if output_handle == unsafe { nil } {
				return env.diag.error(cli_error('HY009', 'invalid use of null pointer'))
			}
			// - 3.b.v.3. The new SQL-connection belongs to the SQL-environment.
			h := new_handle()
			dbcs[h] = &Dbc{
				handle: h
				env:    ih
			}
			unsafe {
				*output_handle = SQLInteger(h)
			}
		}
		sql_handle_stmt, sql_handle_desc {
			// - 3.c.i, 3.d.i. InputHandle must be an allocated SQL-connection.
			// If not, OutputHandle becomes zero and AllocHandle returns
			// SQL_INVALID_HANDLE.
			mut dbc := dbcs[ih] or { return set_zero(output_handle, sql_invalid_handle) }
			dbc.diag.clear()
			if output_handle == unsafe { nil } {
				return dbc.diag.error(cli_error('HY009', 'invalid use of null pointer'))
			}

			// - 3.c.iv, 3.d.iv. The connection must have an established
			// SQL-connection. If not, OutputHandle becomes zero (08003,
			// connection exception — connection does not exist).
			if dbc.conn == none {
				return set_zero(output_handle, dbc.diag.error(cli_error('08003', 'connection does not exist')))
			}

			// - 3.c.vi, 3.d.vi. The SQL-connection becomes the current
			// SQL-connection (see implicit_set_connection).
			implicit_set_connection(ih) or {
				return set_zero(output_handle, dbc.diag.error(err))
			}

			// - 3.c.ix, 3.c.x, 3.c.xi. A new statement gets its own ARD, APD,
			// IRD and IPD (see new_stmt).
			//
			// - 3.d.vii.3. A descriptor that the application allocates has an
			// ALLOC_TYPE of USER and the default values of an ARD.
			h := if handle_type == sql_handle_desc { new_desc(ih, .ard, 0) } else { new_stmt(ih) }
			unsafe {
				*output_handle = SQLInteger(h)
			}
		}
		else {
			// - 2. HandleType must be a code from Table 13. If not,
			// OutputHandle becomes zero and AllocHandle returns
			// SQL_INVALID_HANDLE.
			return set_zero(output_handle, sql_invalid_handle)
		}
	}

	return sql_success
}

fn set_zero(output_handle &SQLInteger, rc i16) i16 {
	if output_handle != unsafe { nil } {
		unsafe {
			*output_handle = 0
		}
	}

	return rc
}
