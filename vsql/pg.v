// pg.v has the PostgreSQL protocol, and the tables that PostgreSQL clients use
// when they connect. The functions that they use are in an extension (see
// register_pg_functions).

module vsql

import encoding.binary
import math
import net

// PGConn is a PostgreSQL connection that can send and receive messages over
// TCP.
struct PGConn {
mut:
	conn net.TcpConn
	// out holds the messages that the server did not send yet. flush() sends
	// them together, not with a write for each field.
	out []u8
	// in holds the bytes that the server received. The bytes from in_at are the
	// bytes that the server did not read yet. Thus, each field does not need
	// its own read from the connection, or a copy of the bytes after it.
	in    []u8
	in_at int
	// lower_case_names sends column names in lower case, see
	// ServerOptions.lower_case_names.
	lower_case_names bool
}

fn new_pg_conn(conn net.TcpConn) &PGConn {
	return &PGConn{
		conn: conn
	}
}

// flush sends the messages that the server wrote since the last flush.
fn (mut c PGConn) flush() ! {
	c.conn.write(c.out) or { return error('cannot write to tcp connection: ${err}') }
	c.out = []u8{}
}

// accept reads the startup message and returns the database name that the
// client connected with (which can be empty). Then, send write_ready() to the
// client.
fn (mut c PGConn) accept() !string {
	// The startup message also has the user name, but the server does not
	// check it.
	return c.read_startup_message()
}

// write_ready tells the client that the authentication is correct, and that
// the server is ready for queries.
fn (mut c PGConn) write_ready() ! {
	c.write_authentication_ok()!
	for name, value in pg_parameters {
		c.write_parameter_status(name, value)!
	}
	c.write_backend_key_data()!
	c.write_ready_for_query()!
}

// pg_parameters are the run-time parameters that a PostgreSQL server reports
// when a client connects. Some clients (such as JDBC, used by DBeaver) need
// them. server_version is the same version as version().
const pg_parameters = {
	'server_version':              '9.3.10'
	'server_encoding':             'UTF8'
	'client_encoding':             'UTF8'
	'DateStyle':                   'ISO, MDY'
	'TimeZone':                    'UTC'
	'integer_datetimes':           'on'
	'standard_conforming_strings': 'on'
	'is_superuser':                'on'
	'session_authorization':       'vsql'
}

fn (mut c PGConn) write_parameter_status(name string, value string) ! {
	c.write_byte(`S`)!
	c.write_int32(4 + name.len + 1 + value.len + 1)!
	c.write_string(name)!
	c.write_string(value)!
}

// write_backend_key_data sends the key that a client uses to cancel a query.
// The server cannot cancel a query, so the key is always zero.
fn (mut c PGConn) write_backend_key_data() ! {
	c.write_byte(`K`)!
	c.write_int32(12)!
	c.write_int32(0)!
	c.write_int32(0)!
}

fn (mut c PGConn) write_result(result Result) ! {
	// A statement (such as CREATE TABLE) only sends its command tag. A query
	// always describes its columns, even when there are no rows.
	if result.msg == '' {
		c.write_row_description(result.columns, [])!
		// The loop is over the rows, not over the Result itself. A loop over an
		// immutable Result makes invalid C with V master (vlang/v#33240).
		for row in result.rows {
			c.write_data_row(result.columns, row, [])!
		}
	}

	c.write_command_complete(pg_command_tag(result))!
}

fn (mut c PGConn) write_error_result(err IError) ! {
	c.write_error_or_notice(`E`, 'ERROR', err)!
}

// write_notice sends a warning, such as when a CAST truncates a string. A
// completion condition that is not a warning (02000 no data) is a NOTICE.
fn (mut c PGConn) write_notice(warning IError) ! {
	severity := if warning is SQLState02000 { 'NOTICE' } else { 'WARNING' }
	c.write_error_or_notice(`N`, severity, warning)!
}

// write_error_or_notice sends an ErrorResponse (E) or NoticeResponse (N), which
// have the same fields.
fn (mut c PGConn) write_error_or_notice(msg_type u8, severity string, err IError) ! {
	c.write_byte(msg_type)!

	// An error that is not an SQLState (code 0) is an internal_error (XX000).
	sqlstate := if err.code() == 0 { 'XX000' } else { sqlstate_from_int(err.code()) }

	mut msg_len := 4 // self
	msg_len += 1 + severity.len + 1 // NULL // S
	msg_len += 1 + err.msg().len + 1 // NULL // M
	msg_len += 1 + sqlstate.len + 1 // NULL // C
	msg_len += 1 // NULL
	c.write_int32(msg_len)!

	c.write_byte(`S`)!
	c.write_string(severity)!

	c.write_byte(`M`)!
	c.write_string(err.msg())!

	c.write_byte(`C`)!
	c.write_string(sqlstate)!

	c.write_byte(0)!
}

// pg_command_tag is the tag that CommandComplete sends. It is the same as the
// Result msg, but an INSERT tag also has an OID (always 0), such as
// "INSERT 0 3". The tag of a query is "SELECT" and the number of rows.
fn pg_command_tag(result Result) string {
	if result.msg == '' {
		return 'SELECT ${result.rows.len}'
	}

	if result.msg.starts_with('INSERT ') {
		return 'INSERT 0 ${result.msg.all_after('INSERT ')}'
	}

	return result.msg
}

// write_empty_query_response replies to a query that has no statement, in place
// of a CommandComplete.
fn (mut c PGConn) write_empty_query_response() ! {
	c.write_byte(`I`)!
	c.write_int32(4)! // self
}

fn (mut c PGConn) write_command_complete(tag string) ! {
	c.write_byte(`C`)!

	mut msg_len := 4 // self
	msg_len += tag.len + 1 // NULL
	c.write_int32(msg_len)!
	c.write_string(tag)!
}

fn (mut c PGConn) read_byte() !u8 {
	c.receive(1)!
	c.in_at++

	return c.in[c.in_at - 1]
}

// receive waits until the server received at least n bytes that it did not
// read yet.
fn (mut c PGConn) receive(n int) ! {
	if c.in.len - c.in_at >= n {
		return
	}

	// Remove the bytes that the server read, so that the buffer does not
	// continue to grow.
	c.in = c.in[c.in_at..].clone()
	c.in_at = 0
	mut buf := []u8{len: 4096}
	for c.in.len < n {
		read := c.conn.read(mut buf)!
		if read == 0 {
			return error('connection closed')
		}
		c.in << buf[..read]
	}
}

// read_bytes returns the next n bytes. If the server did not receive them
// yet, it waits for them.
fn (mut c PGConn) read_bytes(n int) ![]u8 {
	c.receive(n)!
	c.in_at += n

	return c.in[c.in_at - n..c.in_at].clone()
}

fn (mut c PGConn) read_startup_message() !string {
	msg_len := c.read_int32()!

	// The server reads the version of the protocol, but does not check it. The
	// client must use version 3, which is the protocol of PostgreSQL 7.4 and
	// later. The major version is "version >> 16".
	version := c.read_int32()!

	// This code is an SSLRequest or a GSSENCRequest, not a StartupMessage.
	if version in [80877103, 80877104] {
		// The server replies with one byte: S (or G) if it accepts the
		// encryption, or N if it does not. The server does not accept
		// encryption, so it sends N.
		c.write_byte(`N`)!
		c.flush()!

		// Then, the client sends a StartupMessage.
		return c.read_startup_message()
	}

	// This code is a CancelRequest, not a StartupMessage. The process ID and
	// the secret key of the query follow the code. The server cannot cancel a
	// query, so it reads them and then closes the connection without a reply.
	if version == 80877102 {
		c.read_int32()! // process ID
		c.read_int32()! // secret key

		return error('cannot cancel a query')
	}

	// Read all the name and value pairs, such as user and database. A zero
	// byte must follow the last pair (thus, the "- 1").
	mut database := ''
	mut n := 8
	for n < msg_len - 1 {
		name, n1 := c.read_string()!
		value, n2 := c.read_string()!
		if name == 'database' {
			database = value
		}
		n += n1 + n2
	}

	if c.read_byte()! != 0 {
		return error('missing terminating zero byte')
	}

	return database
}

fn (mut c PGConn) read_query() !string {
	// Read the length, but do not use it, because the string ends with a zero
	// byte.
	c.read_int32()!
	query, _ := c.read_string()!

	return query
}

// read_message reads the rest of a message of the extended query protocol,
// after its type.
fn (mut c PGConn) read_message() !PGMessage {
	len := c.read_int32()!
	if len < 4 {
		return error('invalid message length: ${len}')
	}

	return PGMessage{
		body: c.read_bytes(len - 4)!
	}
}

// PGMessage is a message that the server received. The server reads it one
// field at a time. A field that goes past the end of the message is an error.
struct PGMessage {
	body []u8
mut:
	at int
}

fn (mut m PGMessage) read_bytes(n int) ![]u8 {
	if n < 0 || m.at + n > m.body.len {
		return error('message is too short')
	}
	m.at += n

	return m.body[m.at - n..m.at]
}

fn (mut m PGMessage) read_byte() !u8 {
	return m.read_bytes(1)![0]
}

fn (mut m PGMessage) read_int16() !int {
	return int(i16(binary.big_endian_u16(m.read_bytes(2)!)))
}

fn (mut m PGMessage) read_int32() !int {
	return int(i32(binary.big_endian_u32(m.read_bytes(4)!)))
}

// read_string reads a string that ends with a zero byte.
fn (mut m PGMessage) read_string() !string {
	mut end := m.at
	for end < m.body.len && m.body[end] != 0 {
		end++
	}
	bytes := m.read_bytes(end + 1 - m.at)!

	return bytes[..bytes.len - 1].bytestr()
}

// write_empty_message sends a message that only has a type, such as
// ParseComplete.
fn (mut c PGConn) write_empty_message(msg_type u8) ! {
	c.write_byte(msg_type)!
	c.write_int32(4)!
}

// write_parameter_description sends the type of each parameter of a prepared
// statement.
fn (mut c PGConn) write_parameter_description(oids []int) ! {
	c.write_byte(`t`)!
	c.write_int32(6 + 4 * oids.len)!
	c.write_int16(i16(oids.len))!
	for oid in oids {
		c.write_int32(oid)!
	}
}

// write_columns sends a RowDescription for a statement that returns rows,
// otherwise NoData.
fn (mut c PGConn) write_columns(columns []Column, formats []int) ! {
	if columns.len == 0 {
		c.write_empty_message(`n`)!
		return
	}

	c.write_row_description(columns, formats)!
}

fn (mut c PGConn) write_byte(b u8) ! {
	c.out << b
}

fn (mut c PGConn) write_bytes(b []u8) ! {
	c.out << b
}

// write_row_description describes the columns of a result. formats are the
// format codes of the columns (see pg_format), which are only known for a
// portal of the extended query protocol.
fn (mut c PGConn) write_row_description(columns []Column, formats []int) ! {
	c.write_byte(`T`)!

	mut msg_len := 4 // self
	msg_len += 2 // cols
	mut names := []string{}
	for column in columns {
		mut name := column.name.sub_entity_name
		if c.lower_case_names && name == name.to_upper() {
			name = name.to_lower()
		}
		names << name
		msg_len += name.len + 1 // NULL
		msg_len += 18 // all the other fields
	}

	c.write_int32(msg_len)!
	c.write_int16(i16(columns.len))!

	for i, name in names {
		typ := columns[i].typ
		pg_type := pg_type_of(typ.typ)
		c.write_string(name)!
		c.write_int32(0)! // table
		c.write_int16(0)! // column
		c.write_int32(pg_type.oid)!
		c.write_int16(i16(pg_type.len))!
		c.write_int32(pg_typmod(typ))!
		c.write_int16(i16(pg_format(formats, i, typ.typ)))!
	}
}

// pg_format is the format code of the column at position i: 0 for text and 1
// for binary. formats are the format codes that the client asked for in a
// Bind message:
//
// - No code means that all of the columns are text.
// - One code is for all of the columns.
// - Else, there is one code for each column.
//
// The server sends only the types of pg_binary_types in binary. All other types
// are text, and the RowDescription tells this to the client.
fn pg_format(formats []int, i int, typ SQLType) int {
	format := if formats.len == 1 {
		formats[0]
	} else if i < formats.len {
		formats[i]
	} else {
		0
	}

	return if format == 1 && typ in pg_binary_types { 1 } else { 0 }
}

// pg_binary_types are the types that the server can send in binary. The binary
// format of each type is the same as the format of PostgreSQL (see pg_binary).
const pg_binary_types = [SQLType.is_boolean, .is_smallint, .is_integer, .is_bigint, .is_real,
	.is_double_precision]

// write_data_row sends the values of a row, each in its format (see
// pg_format).
fn (mut c PGConn) write_data_row(columns Columns, row Row, formats []int) ! {
	mut values := []?[]u8{}
	mut msg_len := 4 // self
	msg_len += 2 // cols
	for i, column in columns {
		value := row.get_column(column) or { new_varchar_value(err.msg()) }
		v := pg_value(value, pg_format(formats, i, column.typ.typ))
		msg_len += 4
		if bytes := v {
			msg_len += bytes.len
		}
		values << v
	}

	c.write_byte(`D`)!
	c.write_int32(msg_len)!
	c.write_int16(i16(columns.len))!
	for v in values {
		if bytes := v {
			c.write_int32(bytes.len)!
			c.write_bytes(bytes)!
		} else {
			c.write_int32(-1)!
		}
	}
}

// pg_text is the text of a value that the server sends to a client, or none
// for NULL. Like PostgreSQL, a BOOLEAN is "t" or "f" (JDBC reads only "t" as
// TRUE). A TIME or TIMESTAMP is in the format of pg_time_text.
fn pg_text(v Value) ?string {
	if v.is_null {
		return none
	}
	if v.typ.typ == .is_boolean {
		return if v.bool_value() == .is_true { 't' } else { 'f' }
	}
	if v.typ.typ in [.is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone] {
		return pg_time_text(v.time_value())
	}

	return v.str()
}

// pg_time_text is a TIME or TIMESTAMP in the text format of PostgreSQL
// (DateStyle ISO):
//
// - A space between the date and the time.
// - No zeros at the end of the fractional seconds.
// - A time zone such as "+05:30", or "+05" for whole hours.
fn pg_time_text(t Time) string {
	mut s := t.str_time()
	fraction := t.str_fractional_seconds(t.typ.size).trim_right('0')
	if fraction.len > 1 {
		s += fraction
	}
	if t.typ.typ in [.is_time_with_time_zone, .is_timestamp_with_time_zone] {
		mut time_zone := int(t.time_zone)
		s += if time_zone < 0 { '-' } else { '+' }
		if time_zone < 0 {
			time_zone = -time_zone
		}
		s += '${time_zone / 60:02}'
		if time_zone % 60 != 0 {
			s += ':${time_zone % 60:02}'
		}
	}
	if t.typ.typ in [.is_timestamp_without_time_zone, .is_timestamp_with_time_zone] {
		s = t.str_date() + ' ' + s
	}

	return s
}

// pg_value is a value as the server sends it to a client in a format (see
// pg_format), or none for NULL.
fn pg_value(v Value, format int) ?[]u8 {
	text := pg_text(v)?
	if format == 1 {
		return pg_binary(v)
	}

	return text.bytes()
}

// pg_binary is the binary format of a value of one of the pg_binary_types.
// Integers are big-endian, REAL and DOUBLE PRECISION are IEEE 754 numbers, and
// a BOOLEAN is 1 or 0.
fn pg_binary(v Value) []u8 {
	mut b := []u8{len: pg_type_of(v.typ.typ).len}
	match v.typ.typ {
		.is_boolean { b[0] = if v.bool_value() == .is_true { 1 } else { 0 } }
		.is_smallint { binary.big_endian_put_u16(mut b, u16(v.int_value())) }
		.is_integer { binary.big_endian_put_u32(mut b, u32(v.int_value())) }
		.is_bigint { binary.big_endian_put_u64(mut b, u64(v.int_value())) }
		.is_real { binary.big_endian_put_u32(mut b, math.f32_bits(f32(v.f64_value()))) }
		else { binary.big_endian_put_u64(mut b, math.f64_bits(v.f64_value())) }
	}

	return b
}

fn (mut c PGConn) write_authentication_ok() ! {
	c.write_byte(`R`)!
	c.write_int32(8)!
	c.write_int32(0)!
}

// write_ready_for_query ends the response, so the messages are sent.
fn (mut c PGConn) write_ready_for_query() ! {
	c.write_byte(`Z`)!
	c.write_int32(5)!
	c.write_byte(`I`)!
	c.flush()!
}

fn (mut c PGConn) read_int32() !int {
	return int(binary.big_endian_u32(c.read_bytes(4)!))
}

fn (mut c PGConn) write_int16(x i16) ! {
	mut bytes := []u8{len: 2}
	binary.big_endian_put_u16(mut bytes, u16(x))
	c.out << bytes
}

fn (mut c PGConn) write_int32(x int) ! {
	mut bytes := []u8{len: 4}
	binary.big_endian_put_u32(mut bytes, u32(x))
	c.out << bytes
}

// read_string reads a string that ends with a zero byte. The number of bytes
// read includes the zero byte.
fn (mut c PGConn) read_string() !(string, int) {
	mut bytes := []u8{}
	for {
		b := c.read_byte()!
		if b == 0 {
			break
		}
		bytes << b
	}

	return bytes.bytestr(), bytes.len + 1
}

fn (mut c PGConn) write_string(s string) ! {
	c.write_bytes(s.bytes())!
	c.write_byte(0)!
}

fn (mut c PGConn) close() ! {
	c.conn.close() or { return error('cannot close connection: ${err}') }
}

// pg_extension_name is the extension with the types, functions and tables of
// PostgreSQL (see
// libvsql/pg.c).
const pg_extension_name = 'pg'

// register_pg_functions registers what PostgreSQL clients use. Almost all of it
// is in the extension pg, which the vsql command has. A
// program that embeds the server has the extension only if it compiles it in
// (see docs/server.rst). Without the extension, a client has none
// of the types, functions and tables.
//
// current_database() is not in the extension, because the extension does not
// know the name that the client connected with. ServerOptions.connect can give
// a connection that already has it.
fn register_pg_functions(mut conn Connection, database string) ! {
	if !conn.extensions.any(it.name == pg_extension_name) {
		return
	}

	datname := pg_database_name(database)
	conn.create_function('CREATE FUNCTION current_database() RETURNS VARCHAR LANGUAGE C NO SQL DETERMINISTIC EXTERNAL',
		fn [datname] (_ FunctionContext, _ []Value) !Value {
			return new_varchar_value(datname)
		}) or {
		if err !is SQLState42723 {
			return err
		}
	}
	conn.enable_extension(pg_extension_name)!
}

// pg_database_name is the name of the only database (see pg_database). It is
// the name that the client connected with, or "vsql" if it is empty. Only a
// ServerOptions.connect function can use the name to choose the database.
fn pg_database_name(database string) string {
	return if database == '' { 'vsql' } else { database }
}

// PGType is a built-in type of pg_type (see libvsql/pg.c).
struct PGType {
	oid int
	len int
}

const pg_types = [
	PGType{16, 1},
	PGType{20, 8},
	PGType{21, 2},
	PGType{23, 4},
	PGType{25, -1},
	PGType{700, 4},
	PGType{701, 8},
	PGType{1042, -1},
	PGType{1043, -1},
	PGType{1082, 4},
	PGType{1083, 8},
	PGType{1114, 8},
	PGType{1184, 8},
	PGType{1266, 12},
	PGType{1700, -1},
]

// pg_type_of is the PostgreSQL type of an SQL type. A type that PostgreSQL
// does not have (or that has a different text format) is text.
fn pg_type_of(t SQLType) PGType {
	oid := match t {
		.is_boolean { 16 }
		.is_bigint { 20 }
		.is_smallint { 21 }
		.is_integer { 23 }
		.is_real { 700 }
		.is_double_precision { 701 }
		.is_character { 1042 }
		.is_varchar { 1043 }
		.is_date { 1082 }
		.is_time_without_time_zone { 1083 }
		.is_timestamp_without_time_zone { 1114 }
		.is_timestamp_with_time_zone { 1184 }
		.is_time_with_time_zone { 1266 }
		.is_decimal, .is_numeric { 1700 }
		else { 25 }
	}

	// Every oid above is in pg_types.
	return pg_types.filter(it.oid == oid)[0]
}

// pg_typmod is the type modifier of a column:
//
// - The length of a character string, plus 4.
// - The precision and scale of a DECIMAL or NUMERIC, as
//   "((precision << 16) | scale) + 4".
// - The precision of the fractional seconds of a TIME or TIMESTAMP.
// - Else, -1 (also for a type that has no length or precision).
fn pg_typmod(t Type) int {
	return match t.typ {
		.is_time_without_time_zone, .is_time_with_time_zone, .is_timestamp_without_time_zone,
		.is_timestamp_with_time_zone {
			t.size
		}
		.is_character, .is_varchar {
			if t.size > 0 { t.size + 4 } else { -1 }
		}
		.is_decimal, .is_numeric {
			if t.size > 0 { ((t.size << 16) | int(t.scale)) + 4 } else { -1 }
		}
		else { -1 }
	}
}

// pg_oid_type_name is the SQL name of a type of pg_type, or "???" for a type that
// does not exist. It is the same as format_type() with no type modifier (see
// libvsql/pg.c).
fn pg_oid_type_name(oid int) string {
	return match oid {
		16 { 'boolean' }
		20 { 'bigint' }
		21 { 'smallint' }
		23 { 'integer' }
		25 { 'text' }
		700 { 'real' }
		701 { 'double precision' }
		1042 { 'character' }
		1043 { 'character varying' }
		1082 { 'date' }
		1083 { 'time without time zone' }
		1114 { 'timestamp without time zone' }
		1184 { 'timestamp with time zone' }
		1266 { 'time with time zone' }
		1700 { 'numeric' }
		else { '???' }
	}
}
