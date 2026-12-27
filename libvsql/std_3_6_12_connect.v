module libvsql

// ISO/IEC 9075-3:2003, 6.12, Connect
//
// This file contains Connect, which opens a connection to a database.
//
// The ServerName is the path of the database file, or ":memory:". The DEFAULT
// server (when ServerName is empty or "DEFAULT") is a new in-memory database
// (General Rules 13.a and 13.b).
//
// Connect does not use UserName and Authentication, because vsql does not have
// users (#732). Connect does not make sure that UN is a <user identifier>, and
// UN is not the SQL-session user identifier (General Rules 12.b.ii.2, 12.b.ii.3
// and 18). Thus, an SQL-server never rejects the SQL-connection (General Rule
// 16).

@[export: 'SQLConnect']
fn sql_connect(connection_handle SQLInteger, server_name &char, name_length1 i16, user_name &char, name_length2 i16, authentication &char, name_length3 i16) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	h := i64(connection_handle)

	// - 1. ConnectionHandle must be an allocated SQL-connection. Connect
	//   empties its diagnostics area.
	mut dbc := cli_dbcs[h] or { return sql_invalid_handle }
	dbc.diag.clear()

	return connect(mut dbc, h, server_name, name_length1, user_name, name_length2, authentication,
		name_length3) or { dbc.diag.error(err) }
}

fn connect(mut dbc Dbc, h i64, server_name &char, name_length1 i16, user_name &char, name_length2 i16, authentication &char, name_length3 i16) !i16 {
	// - 2. An SQL-transaction can be active for the current SQL-connection,
	// since vsql supports transactions that affect more than one SQL-server
	// (ISO/IEC 9075-2:2023, Feature T262).

	// - 3. C must not have an established SQL-connection (08002, connection
	//   exception — connection name in use).
	if dbc.conn != none {
		return cli_error('08002', 'connection name in use')
	}

	// - 4, 5, 6. ServerName may be a null pointer. vsql does not limit the
	//   length of ServerName to 128 octets, because ServerName is a path, and
	//   a path can be longer (#1917).
	sn := input_string(server_name, name_length1)!
	// - 6.a. An empty ServerName (L1 is zero) is 'DEFAULT'.
	dbc.server_name = if sn == '' { 'DEFAULT' } else { sn }
	is_default := dbc.server_name == 'DEFAULT'

	// - 8, 9, 10, 11. UserName and Authentication may also be null pointers.
	un := input_string(user_name, name_length2)!
	au := input_string(authentication, name_length3)!

	path := if is_default {
		// - 12.a. With the SN 'DEFAULT', there must be no user name and
		//   authentication, and the SQL-environment can have only one default
		//   connection.
		if un != '' || au != '' {
			return cli_error('HY090', 'invalid string length or buffer length')
		}
		for _, other in cli_dbcs {
			if other.env == dbc.env && other.is_default && other.conn != none {
				return cli_error('08002', 'connection name in use')
			}
		}
		':memory:'
	} else {
		sn
	}

	// - 15, 17. If vsql cannot open the database, Connect fails (08001,
	//   connection exception — SQL-client unable to establish SQL-connection).
	dbc.conn = db_open(path, dbc.options) or {
		return cli_error('08001', 'SQL-client unable to establish SQL-connection: ${err.msg()}')
	}
	dbc.is_default = is_default

	// - 14. The new SQL-connection becomes the current SQL-connection, and the
	//   connection that was current becomes dormant.
	set_current_connection(dbc.env, h)

	// Extensions register their objects on each connection, like the code that
	// is part of the program. If one fails, the connection is not established.
	if mut conn := dbc.conn {
		init_extensions(h, mut conn) or {
			db_close(mut conn)
			dbc.conn = none
			dbc.disable_extensions()
			dbc.is_default = false
			set_current_connection(dbc.env, 0)

			return err
		}
	}

	return sql_success
}
