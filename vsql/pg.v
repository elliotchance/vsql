// pg.v has the PostgreSQL protocol, and the functions and tables that
// PostgreSQL clients use when they connect.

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
	out PGBuffer
	// in holds the bytes that the server received. The bytes from in_at are the
	// bytes that the server did not read yet. Thus, each field does not need its
	// own read from the connection.
	in    PGBuffer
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

// PGBuffer is the bytes that a PGConn sends or receives. The buffers stay until
// the client disconnects.
struct PGBuffer {
mut:
	data &u8 = unsafe { nil }
	len  int
	cap  int
}

// reserve makes room for n more bytes.
fn (mut b PGBuffer) reserve(n int) {
	if b.len + n <= b.cap {
		return
	}
	b.cap = math.max(4096, (b.len + n) * 2)
	b.data = unsafe { &u8(C.realloc(b.data, uint(b.cap))) }
}

fn (mut b PGBuffer) push(data &u8, n int) {
	b.reserve(n)
	unsafe { vmemcpy(b.data + b.len, data, n) }
	b.len += n
}

fn (mut b PGBuffer) release() {
	unsafe { C.free(b.data) }
	b.data = unsafe { nil }
	b.len = 0
	b.cap = 0
}

// release frees the buffers of a connection, after the client disconnects.
fn (mut c PGConn) release() {
	c.out.release()
	c.in.release()
}

// flush sends the messages that the server wrote since the last flush.
fn (mut c PGConn) flush() ! {
	if c.out.len > 0 {
		c.conn.write_ptr(c.out.data, c.out.len) or {
			return error('cannot write to tcp connection: ${err}')
		}
	}
	c.out.len = 0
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
		// An index, because -autofree does not free the copy of each row.
		for i in 0 .. result.rows.len {
			c.write_data_row(result.columns, result.rows[i], [])!
		}
	}

	// A local, because -autofree does not free this call result as an
	// argument.
	tag := pg_command_tag(result)
	c.write_command_complete(tag)!
}

// write_error_result sends err to the client as an ErrorResponse.
//
// The caller gives err to the function, which frees it, because V never frees
// an error (https://github.com/vlang/v/issues/33843).
fn (mut c PGConn) write_error_result(err IError) ! {
	defer {
		drop_error(err)
	}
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

	// A local, because -autofree does not free a call result that is a part
	// of an expression or an argument. The defer frees it, because -autofree
	// does not free the result of err.msg()
	// (https://github.com/vlang/v/issues/33843).
	message := err.msg()
	defer {
		$if autofree {
			unsafe { message.free() }
		}
	}
	mut msg_len := 4 // self
	msg_len += 1 + severity.len + 1 // NULL // S
	msg_len += 1 + message.len + 1 // NULL // M
	msg_len += 1 + sqlstate.len + 1 // NULL // C
	msg_len += 1 // NULL
	c.write_int32(msg_len)!

	c.write_byte(`S`)!
	c.write_string(severity)!

	c.write_byte(`M`)!
	c.write_string(message)!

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
	return c.read_bytes(1)![0]
}

// receive waits until the server received at least n bytes that it did not
// read yet.
fn (mut c PGConn) receive(n int) ! {
	for c.in.len - c.in_at < n {
		// Remove the bytes that the server read, thus the buffer does not
		// continue to grow.
		if c.in_at > 0 {
			unsafe { vmemmove(c.in.data, c.in.data + c.in_at, c.in.len - c.in_at) }
			c.in.len -= c.in_at
			c.in_at = 0
		}
		c.in.reserve(4096)
		read := c.conn.read_ptr(unsafe { c.in.data + c.in.len }, c.in.cap - c.in.len)!
		if read == 0 {
			return error('connection closed')
		}
		c.in.len += read
	}
}

// read_bytes returns the next n bytes. If the server did not receive them
// yet, it waits for them.
fn (mut c PGConn) read_bytes(n int) ![]u8 {
	c.receive(n)!
	bytes := unsafe { (c.in.data + c.in_at).vbytes(n) }.clone()
	c.in_at += n

	return bytes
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
		name := c.read_string()!
		value := c.read_string()!
		if name.text == 'database' {
			database = value.text.clone()
		}
		n += name.octets + value.octets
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
	query := c.read_string()!

	return query.text.clone()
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
	c.out.push(&b, 1)
}

fn (mut c PGConn) write_bytes(b []u8) ! {
	if b.len > 0 {
		c.out.push(b.data, b.len)
	}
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

// pg_time_zone_text is a time zone (in minutes) in the text format of
// PostgreSQL, such as "+05:30", or "+05" for whole hours.
fn pg_time_zone_text(time_zone i16) string {
	sign := if time_zone < 0 { '-' } else { '+' }
	minutes := if time_zone < 0 { -int(time_zone) } else { int(time_zone) }
	if minutes % 60 == 0 {
		return '${sign}${minutes / 60:02}'
	}

	return '${sign}${minutes / 60:02}:${minutes % 60:02}'
}

// pg_time_text is a TIME or TIMESTAMP in the text format of PostgreSQL
// (DateStyle ISO):
//
// - A space between the date and the time.
// - No zeros at the end of the fractional seconds.
// - A time zone such as "+05:30", or "+05" for whole hours.
//
// It is manualfree, with a local for each part, because -autofree does not free
// the old string of += (https://github.com/vlang/v/issues/33541). It also does
// not free the result of an if expression, or a call result that is a receiver.
@[manualfree]
fn pg_time_text(t Time) string {
	is_timestamp := t.typ.typ in [.is_timestamp_without_time_zone, .is_timestamp_with_time_zone]
	has_time_zone := t.typ.typ in [.is_time_with_time_zone, .is_timestamp_with_time_zone]

	date := if is_timestamp { t.str_date() } else { '' }
	date_separator := if is_timestamp { ' ' } else { '' }
	clock := t.str_time()
	all_fraction := t.str_fractional_seconds(t.typ.size)
	trimmed := all_fraction.trim_right('0')
	fraction := if trimmed.len > 1 { trimmed.clone() } else { '' }
	zone := if has_time_zone { pg_time_zone_text(t.time_zone) } else { '' }
	s := '${date}${date_separator}${clock}${fraction}${zone}'
	$if autofree {
		unsafe {
			date.free()
			clock.free()
			all_fraction.free()
			trimmed.free()
			fraction.free()
			zone.free()
		}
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
	c.receive(4)!
	b := unsafe { c.in.data + c.in_at }
	c.in_at += 4
	return unsafe { int(u32(b[0]) << 24 | u32(b[1]) << 16 | u32(b[2]) << 8 | u32(b[3])) }
}

fn (mut c PGConn) write_int16(x i16) ! {
	bytes := [u8(u16(x) >> 8), u8(x)]!
	c.out.push(&bytes[0], 2)
}

fn (mut c PGConn) write_int32(x int) ! {
	bytes := [u8(u32(x) >> 24), u8(u32(x) >> 16), u8(u32(x) >> 8), u8(x)]!
	c.out.push(&bytes[0], 4)
}

// PGString is a string that read_string read. octets is the number of bytes
// that it read, with the zero byte. It is a struct, because -autofree does
// not free the values of a multiple return.
struct PGString {
	text   string
	octets int
}

// read_string reads a string that ends with a zero byte.
fn (mut c PGConn) read_string() !PGString {
	mut end := c.in_at
	for end >= c.in.len || unsafe { c.in.data[end] } != 0 {
		if end < c.in.len {
			end++
			continue
		}
		// receive can move the bytes that the server did not read to the start.
		end -= c.in_at
		c.receive(end + 1)!
		end += c.in_at
	}

	s := unsafe { (c.in.data + c.in_at).vstring_with_len(end - c.in_at) }.clone()
	n := end + 1 - c.in_at
	c.in_at = end + 1
	return PGString{
		text:   s
		octets: n
	}
}

fn (mut c PGConn) write_string(s string) ! {
	if s.len > 0 {
		c.out.push(s.str, s.len)
	}
	c.write_byte(0)!
}

fn (mut c PGConn) close() ! {
	c.conn.close() or { return error('cannot close connection: ${err}') }
}

// register_pg_functions registers the functions that PostgreSQL clients use,
// if the connection does not have them already (such as from
// ServerOptions.connect). Only the clients of the server (and the SQL tests
// with the "postgresql" directive) get them, through
// Connection.register_postgresql. The flagger reports each one as a
// PostgreSQL function (see pg_functions).
fn register_pg_functions(mut db Connection, database string) ! {
	// current_database() is the database that the client connected with.
	datname := pg_database_name(database)
	mut functions := pg_functions.clone()
	functions['current_database() varchar'] = PGFunction{fn [datname] (_ FunctionContext, _ []Value) !Value {
		return new_varchar_value(datname)
	}, vsql_pg_current_database}
	for prototype, func in functions {
		features := [func.feature]
		db.register_flagged_function(prototype, func.func, features) or {
			if err !is SQLState42723 {
				return err
			}
		}
	}
}

// pg_database_name is the name of the only database (see pg_database). It is
// the name that the client connected with, or "vsql" if it is empty. Only a
// ServerOptions.connect function can use the name to choose the database.
// It is a copy, because -autofree frees the result, and database belongs to
// the caller.
fn pg_database_name(database string) string {
	return if database == '' { 'vsql' } else { database.clone() }
}

struct PGFunction {
	func    fn (FunctionContext, []Value) !Value @[required]
	feature string
}

// pg_functions are the PostgreSQL functions, by prototype. The values that
// they return are fixed:
//
// - The only user (see pg_get_userbyid) owns all of the objects.
// - There are no comments (NULL).
// - The sizes and statistics are not known (NULL).
// - pg_proc is empty, so there are no arguments to describe.
// - A definition (such as of an index or constraint) is empty.
const pg_functions = {
	'version() varchar':                                                             PGFunction{pg_version, vsql_pg_version}
	'current_setting(setting_name varchar) varchar':                                 PGFunction{pg_current_setting, vsql_pg_current_setting}
	'pg_get_userbyid(role_oid integer) varchar':                                     PGFunction{pg_get_userbyid, vsql_pg_get_userbyid}
	'obj_description(object integer, catalog_name varchar) varchar':                 PGFunction{pg_obj_description, vsql_pg_obj_description}
	'pg_total_relation_size(relation integer) bigint':                               PGFunction{pg_size, vsql_pg_total_relation_size}
	'pg_table_size(relation integer) bigint':                                        PGFunction{pg_size, vsql_pg_table_size}
	'pg_indexes_size(relation integer) bigint':                                      PGFunction{pg_size, vsql_pg_indexes_size}
	'pg_get_function_identity_arguments(func_oid integer) varchar':                  PGFunction{pg_get_function_identity_arguments, vsql_pg_get_function_identity_arguments}
	'pg_database_size(database_oid integer) bigint':                                 PGFunction{pg_size, vsql_pg_database_size}
	'format_type(type_oid integer, typemod integer) varchar':                        PGFunction{pg_format_type_func, vsql_pg_format_type}
	'pg_get_expr(expr varchar, relation integer) varchar':                           PGFunction{pg_get_expr, vsql_pg_get_expr}
	'pg_get_expr(expr varchar, relation integer, pretty boolean) varchar':           PGFunction{pg_get_expr, vsql_pg_get_expr}
	'pg_tablespace_location(tablespace_oid integer) varchar':                        PGFunction{pg_empty_string, vsql_pg_tablespace_location}
	'pg_encoding_to_char(encoding integer) varchar':                                 PGFunction{pg_encoding_to_char, vsql_pg_encoding_to_char}
	'pg_relation_size(relation integer) bigint':                                     PGFunction{pg_size, vsql_pg_relation_size}
	'pg_stat_get_numscans(relation integer) bigint':                                 PGFunction{pg_size, vsql_pg_stat_get_numscans}
	'pg_get_indexdef(index_oid integer, column_no integer, pretty boolean) varchar': PGFunction{pg_empty_string, vsql_pg_get_indexdef}
	'pg_get_constraintdef(constraint_oid integer) varchar':                          PGFunction{pg_empty_string, vsql_pg_get_constraintdef}
	'pg_get_constraintdef(constraint_oid integer, pretty boolean) varchar':          PGFunction{pg_empty_string, vsql_pg_get_constraintdef}
	'pg_get_ruledef(rule_oid integer) varchar':                                      PGFunction{pg_empty_string, vsql_pg_get_ruledef}
	'shobj_description(object integer, catalog_name varchar) varchar':               PGFunction{pg_obj_description, vsql_shobj_description}
}

fn pg_format_type_func(_ FunctionContext, args []Value) !Value {
	if args[0].is_null {
		return new_null_value(.is_varchar)
	}
	typmod := if args[1].is_null { -1 } else { int(args[1].as_int()) }

	return new_varchar_value(pg_format_type(int(args[0].as_int()), typmod))
}

// pg_get_expr returns the expression (see pg_attrdef) with no change.
fn pg_get_expr(_ FunctionContext, args []Value) !Value {
	return args[0]
}

fn pg_obj_description(_ FunctionContext, _ []Value) !Value {
	return new_null_value(.is_varchar)
}

fn pg_size(_ FunctionContext, _ []Value) !Value {
	return new_null_value(.is_bigint)
}

fn pg_get_userbyid(_ FunctionContext, _ []Value) !Value {
	return new_varchar_value('vsql')
}

fn pg_get_function_identity_arguments(_ FunctionContext, _ []Value) !Value {
	return new_varchar_value('')
}

fn pg_version(_ FunctionContext, _ []Value) !Value {
	return new_varchar_value('PostgreSQL 9.3.10 on x86_64-unknown-linux-gnu, compiled by gcc (Ubuntu 4.8.2-19ubuntu1) 4.8.2, 64-bit')
}

// pg_current_setting returns server_version_num (90310, see pg_parameters)
// for all of the settings.
fn pg_current_setting(_ FunctionContext, _ []Value) !Value {
	return new_varchar_value('90310')
}

// register_pg_virtual_tables registers the tables that PostgreSQL clients
// read, if the connection does not have a table with the same name already.
// Like register_pg_functions, only PostgreSQL clients get them. The flagger
// reports each table (see pg_table_features).
fn register_pg_virtual_tables(mut db Connection, database string) ! {
	datname := pg_database_name(database)

	// The tables are the parts of the system catalog of PostgreSQL that
	// clients read to list the schemas and tables. Each object has an oid from
	// its position (see pg_oids), so a query can join the tables.
	c := db.catalog()
	pg_tables := {
		'CREATE VIRTUAL TABLE pg_database (oid INTEGER, datname VARCHAR(255), datdba INTEGER, encoding INTEGER, datcollate VARCHAR(255), datctype VARCHAR(255), datistemplate BOOLEAN, datallowconn BOOLEAN, datconnlimit INTEGER, datlastsysoid INTEGER, datfrozenxid INTEGER, datminmxid INTEGER, dattablespace INTEGER, datacl VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                 fn [datname] (mut t VirtualTable) ! {
			// A local, because -autofree does not free an array literal that is
			// an argument (https://github.com/vlang/v/issues/33491).
			row_values := [new_integer_value(pg_database_oid), new_varchar_value(datname),
				new_integer_value(pg_user_oid), new_integer_value(pg_utf8_encoding),
				new_varchar_value('C'), new_varchar_value('C'), new_boolean_value(false),
				new_boolean_value(true), new_integer_value(-1), new_integer_value(pg_last_system_oid),
				new_integer_value(0), new_integer_value(0),
				new_integer_value(pg_default_tablespace_oid), new_null_value(.is_varchar)]
			t.next_values(row_values)
			t.done()
		}
		'CREATE VIRTUAL TABLE pg_namespace (oid INTEGER, nspname VARCHAR(255), nspowner INTEGER, nspacl VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           fn [c] (mut t VirtualTable) ! {
			// The built-in types (pg_type) are in pg_catalog.
			// A local, because -autofree does not free an array literal that is
			// an argument (https://github.com/vlang/v/issues/33491).
			catalog_values := [new_integer_value(pg_catalog_namespace_oid),
				new_varchar_value('pg_catalog'), new_integer_value(pg_user_oid),
				new_null_value(.is_varchar)]
			t.next_values(catalog_values)
			oids := pg_oids(c, mut t.conn)!
			for name, oid in oids.namespaces {
				// A local, because -autofree does not free an array literal that is
				// an argument (https://github.com/vlang/v/issues/33491).
				row_values := [new_integer_value(oid), new_varchar_value(name),
					new_integer_value(pg_user_oid), new_null_value(.is_varchar)]
				t.next_values(row_values)
			}
			t.done()
		}
		// relkind is 'r' for a table, or 'v' for a view (also the views of the
		// INFORMATION_SCHEMA). The number of rows is not known (-1).
		'CREATE VIRTUAL TABLE pg_class (oid INTEGER, relname VARCHAR(255), relnamespace INTEGER, relkind VARCHAR(1), relowner INTEGER, reltuples BIGINT, reltype INTEGER, reloftype INTEGER, relam INTEGER, relfilenode INTEGER, reltablespace INTEGER, relpages INTEGER, relallvisible INTEGER, reltoastrelid INTEGER, relhasindex BOOLEAN, relisshared BOOLEAN, relpersistence VARCHAR(1), relnatts INTEGER, relchecks INTEGER, relhasoids BOOLEAN, relhaspkey BOOLEAN, relhasrules BOOLEAN, relhastriggers BOOLEAN, relhassubclass BOOLEAN, relrowsecurity BOOLEAN, relforcerowsecurity BOOLEAN, relispopulated BOOLEAN, relreplident VARCHAR(1), relispartition BOOLEAN, relfrozenxid INTEGER, relminmxid INTEGER, relacl VARCHAR(255), reloptions VARCHAR(255), relpartbound VARCHAR(255))': fn [c] (mut t VirtualTable) ! {
			oids := pg_oids(c, mut t.conn)!
			for table in c.information_schema_tables(mut t.conn)! {
				// A local, because -autofree does not free an array literal that is
				// an argument (https://github.com/vlang/v/issues/33491).
				row_values := [
					new_integer_value(oids.tables[table.name.storage_id()]),
					new_varchar_value(table.name.entity_name),
					new_integer_value(oids.namespaces[table.name.schema_name]),
					new_varchar_value(if table.is_virtual { 'v' } else { 'r' }),
					new_integer_value(pg_user_oid),
					new_bigint_value(-1),
					new_integer_value(0),
					new_integer_value(0),
					new_integer_value(0),
					new_integer_value(0),
					new_integer_value(0),
					new_integer_value(0),
					new_integer_value(0),
					new_integer_value(0),
					new_boolean_value(table.primary_key.len > 0),
					new_boolean_value(false),
					new_varchar_value('p'),
					new_integer_value(table.columns.len),
					new_integer_value(table.check_constraints.len),
					new_boolean_value(false),
					new_boolean_value(table.primary_key.len > 0),
					new_boolean_value(false),
					new_boolean_value(false),
					new_boolean_value(false),
					new_boolean_value(false),
					new_boolean_value(false),
					new_boolean_value(true),
					new_varchar_value('d'),
					new_boolean_value(false),
					new_integer_value(0),
					new_integer_value(0),
					new_null_value(.is_varchar),
					new_null_value(.is_varchar),
					new_null_value(.is_varchar),
				]
				t.next_values(row_values)
			}
			t.done()
		}
		// The columns of each table, numbered from 1.
		'CREATE VIRTUAL TABLE pg_attribute (attrelid INTEGER, attname VARCHAR(255), atttypid INTEGER, attstattarget INTEGER, attlen INTEGER, attnum INTEGER, attndims INTEGER, attcacheoff INTEGER, atttypmod INTEGER, attbyval BOOLEAN, attstorage VARCHAR(1), attalign VARCHAR(1), attnotnull BOOLEAN, atthasdef BOOLEAN, attidentity VARCHAR(1), attgenerated VARCHAR(1), attisdropped BOOLEAN, attislocal BOOLEAN, attinhcount INTEGER, attcollation INTEGER, attacl VARCHAR(255), attoptions VARCHAR(255), attfdwoptions VARCHAR(255))':                                                                                                                                                                                                                                                     fn [c] (mut t VirtualTable) ! {
			oids := pg_oids(c, mut t.conn)!
			for table in c.information_schema_tables(mut t.conn)! {
				for i, column in table.columns {
					pg_type := pg_type_of(column.typ.typ)
					// A local, because -autofree does not free an array literal that is
					// an argument (https://github.com/vlang/v/issues/33491).
					row_values := [
						new_integer_value(oids.tables[table.name.storage_id()]),
						new_varchar_value(column.name.sub_entity_name),
						new_integer_value(pg_type.oid),
						new_integer_value(-1),
						new_integer_value(pg_type.len),
						new_integer_value(i + 1),
						new_integer_value(0),
						new_integer_value(-1),
						new_integer_value(pg_typmod(column.typ)),
						new_boolean_value(pg_type.len > 0 && pg_type.len <= 8),
						new_varchar_value('p'),
						new_varchar_value('i'),
						new_boolean_value(is_known_not_nullable(table, column)),
						new_boolean_value(column.default_value != none),
						new_varchar_value(if column.identity != none { 'd' } else { '' }),
						new_varchar_value(''),
						new_boolean_value(false),
						new_boolean_value(true),
						new_integer_value(0),
						new_integer_value(pg_collation_of(c, column.typ)),
						new_null_value(.is_varchar),
						new_null_value(.is_varchar),
						new_null_value(.is_varchar),
					]
					t.next_values(row_values)
				}
			}
			t.done()
		}
		// The defaults of the columns. pg_get_expr returns adbin with no
		// change.
		'CREATE VIRTUAL TABLE pg_attrdef (oid INTEGER, adrelid INTEGER, adnum INTEGER, adbin VARCHAR(4000), adsrc VARCHAR(4000))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                fn [c] (mut t VirtualTable) ! {
			oids := pg_oids(c, mut t.conn)!
			for table in c.information_schema_tables(mut t.conn)! {
				for i, column in table.columns {
					if column.default_value != none {
						// A local, because -autofree does not free an array literal that is
						// an argument (https://github.com/vlang/v/issues/33491).
						row_values := [new_integer_value(0),
							new_integer_value(oids.tables[table.name.storage_id()]),
							new_integer_value(i + 1),
							new_varchar_value(escape_definition_strings(column.default_text)),
							new_varchar_value(escape_definition_strings(column.default_text))]
						t.next_values(row_values)
					}
				}
			}
			t.done()
		}
		// The tables (but not the views) of each schema.
		'CREATE VIRTUAL TABLE pg_statio_user_tables (relid INTEGER, schemaname VARCHAR(255), relname VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              fn [c] (mut t VirtualTable) ! {
			oids := pg_oids(c, mut t.conn)!
			for table in c.information_schema_tables(mut t.conn)! {
				if !table.is_virtual {
					// A local, because -autofree does not free an array literal that is
					// an argument (https://github.com/vlang/v/issues/33491).
					row_values := [
						new_integer_value(oids.tables[table.name.storage_id()]),
						new_varchar_value(table.name.schema_name),
						new_varchar_value(table.name.entity_name),
					]
					t.next_values(row_values)
				}
			}
			t.done()
		}
		// The built-in types that columns can have (see pg_type_of). There are
		// no user-defined types.
		'CREATE VIRTUAL TABLE pg_type (oid INTEGER, typname VARCHAR(255), typnamespace INTEGER, typowner INTEGER, typlen INTEGER, typbyval BOOLEAN, typtype VARCHAR(1), typcategory VARCHAR(1), typispreferred BOOLEAN, typisdefined BOOLEAN, typdelim VARCHAR(1), typrelid INTEGER, typelem INTEGER, typarray INTEGER, typinput VARCHAR(255), typoutput VARCHAR(255), typreceive VARCHAR(255), typsend VARCHAR(255), typmodin VARCHAR(255), typmodout VARCHAR(255), typanalyze VARCHAR(255), typalign VARCHAR(1), typstorage VARCHAR(1), typnotnull BOOLEAN, typbasetype INTEGER, typtypmod INTEGER, typndims INTEGER, typcollation INTEGER, typdefaultbin VARCHAR(255), typdefault VARCHAR(255), typacl VARCHAR(255))':                                                                         fn (mut t VirtualTable) ! {
			for typ in pg_types {
				// A local, because -autofree does not free an array literal that is
				// an argument (https://github.com/vlang/v/issues/33491).
				row_values := [new_integer_value(typ.oid), new_varchar_value(typ.name),
					new_integer_value(pg_catalog_namespace_oid), new_integer_value(pg_user_oid),
					new_integer_value(typ.len), new_boolean_value(typ.len > 0 && typ.len <= 8),
					new_varchar_value('b'), new_varchar_value(typ.category), new_boolean_value(false),
					new_boolean_value(true), new_varchar_value(','), new_integer_value(0),
					new_integer_value(0), new_integer_value(0), new_varchar_value('${typ.name}in'),
					new_varchar_value('${typ.name}out'), new_varchar_value('${typ.name}recv'),
					new_varchar_value('${typ.name}send'), new_varchar_value('-'),
					new_varchar_value('-'), new_varchar_value('-'), new_varchar_value('i'),
					new_varchar_value('p'), new_boolean_value(false), new_integer_value(0),
					new_integer_value(-1), new_integer_value(0), new_integer_value(0),
					new_null_value(.is_varchar), new_null_value(.is_varchar),
					new_null_value(.is_varchar)]
				t.next_values(row_values)
			}
			t.done()
		}
		// The only user (see pg_get_userbyid).
		'CREATE VIRTUAL TABLE pg_roles (oid INTEGER, rolname VARCHAR(255), rolsuper BOOLEAN, rolinherit BOOLEAN, rolcreaterole BOOLEAN, rolcreatedb BOOLEAN, rolcanlogin BOOLEAN, rolreplication BOOLEAN, rolconnlimit INTEGER, rolpassword VARCHAR(255), rolvaliduntil VARCHAR(255), rolbypassrls BOOLEAN, rolconfig VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                             fn (mut t VirtualTable) ! {
			// A local, because -autofree does not free an array literal that is
			// an argument (https://github.com/vlang/v/issues/33491).
			row_values := [new_integer_value(pg_user_oid), new_varchar_value('vsql'),
				new_boolean_value(true), new_boolean_value(true), new_boolean_value(true),
				new_boolean_value(true), new_boolean_value(true), new_boolean_value(false),
				new_integer_value(-1), new_varchar_value('********'), new_null_value(.is_varchar),
				new_boolean_value(true), new_null_value(.is_varchar)]
			t.next_values(row_values)
			t.done()
		}
		'CREATE VIRTUAL TABLE pg_tablespace (oid INTEGER, spcname VARCHAR(255), spcowner INTEGER, spcacl VARCHAR(255), spcoptions VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 fn (mut t VirtualTable) ! {
			// A local, because -autofree does not free an array literal that is
			// an argument (https://github.com/vlang/v/issues/33491).
			row_values := [new_integer_value(pg_default_tablespace_oid),
				new_varchar_value('pg_default'), new_integer_value(pg_user_oid),
				new_null_value(.is_varchar), new_null_value(.is_varchar)]
			t.next_values(row_values)
			t.done()
		}
		// The run-time parameters, see pg_parameters.
		'CREATE VIRTUAL TABLE pg_settings (name VARCHAR(255), setting VARCHAR(255), unit VARCHAR(255), category VARCHAR(255), short_desc VARCHAR(255), vartype VARCHAR(255), source VARCHAR(255), boot_val VARCHAR(255), reset_val VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                fn (mut t VirtualTable) ! {
			mut settings := pg_parameters.clone()
			settings['search_path'] = 'PUBLIC'
			for name, value in settings {
				// A local, because -autofree does not free an array literal that is
				// an argument (https://github.com/vlang/v/issues/33491).
				row_values := [new_varchar_value(name), new_varchar_value(value),
					new_null_value(.is_varchar), new_varchar_value(''), new_varchar_value(''),
					new_varchar_value('string'), new_varchar_value('default'),
					new_varchar_value(value), new_varchar_value(value)]
				t.next_values(row_values)
			}
			t.done()
		}
		// There are no comments (pg_description and pg_shdescription),
		// dependencies (pg_depend), enums (pg_enum) or functions (pg_proc) to
		// describe. A classoid is the name of the table, like the regclass that
		// a query compares it with (see pg_type_name).
		'CREATE VIRTUAL TABLE pg_description (objoid INTEGER, classoid VARCHAR(255), objsubid INTEGER, description VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                pg_empty_table
		'CREATE VIRTUAL TABLE pg_shdescription (objoid INTEGER, classoid VARCHAR(255), description VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                pg_empty_table
		'CREATE VIRTUAL TABLE pg_depend (classid INTEGER, objid INTEGER, objsubid INTEGER, refclassid INTEGER, refobjid INTEGER, refobjsubid INTEGER, deptype VARCHAR(1))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       pg_empty_table
		'CREATE VIRTUAL TABLE pg_enum (enumtypid INTEGER, enumlabel VARCHAR(255), enumsortorder DOUBLE PRECISION)':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               pg_empty_table
		// The only encoding (UTF8), the collations, the index access
		// method (btree) and the built-in languages.
		'CREATE VIRTUAL TABLE pg_conversion (oid INTEGER, conname VARCHAR(255), connamespace INTEGER, conowner INTEGER, conforencoding INTEGER, contoencoding INTEGER, conproc VARCHAR(255), condefault BOOLEAN)':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                fn (mut t VirtualTable) ! {
			// A local, because -autofree does not free an array literal that is
			// an argument (https://github.com/vlang/v/issues/33491).
			row_values := [new_integer_value(12000), new_varchar_value('utf8'),
				new_integer_value(pg_catalog_namespace_oid), new_integer_value(pg_user_oid),
				new_integer_value(pg_utf8_encoding), new_integer_value(pg_utf8_encoding),
				new_varchar_value('-'), new_boolean_value(true)]
			t.next_values(row_values)
			t.done()
		}
		'CREATE VIRTUAL TABLE pg_collation (oid INTEGER, collname VARCHAR(255), collnamespace INTEGER, collowner INTEGER, collprovider VARCHAR(1), collencoding INTEGER, collcollate VARCHAR(255), collctype VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      fn [c] (mut t VirtualTable) ! {
			// A local, because -autofree does not free an array literal that is
			// an argument (https://github.com/vlang/v/issues/33491).
			row_values := [new_integer_value(100), new_varchar_value('default'),
				new_integer_value(pg_catalog_namespace_oid), new_integer_value(pg_user_oid),
				new_varchar_value('d'), new_integer_value(-1), new_varchar_value(''),
				new_varchar_value('')]
			t.next_values(row_values)
			// Each collation of the catalog (see all_collations) is in the
			// namespace of its schema.
			oids := pg_oids(c, mut t.conn)!
			// A local, because -autofree does not free a call result that is the
			// source of a for-in loop.
			collations := c.all_collations()
			for i, collation in collations {
				// A local, because -autofree does not free an array literal that is
				// an argument (https://github.com/vlang/v/issues/33491).
				collation_values := [new_integer_value(pg_collation_oid + i),
					new_varchar_value(collation.name.entity_name),
					new_integer_value(oids.namespaces[collation.name.schema_name]),
					new_integer_value(pg_user_oid), new_varchar_value('c'),
					new_integer_value(pg_utf8_encoding), new_varchar_value('C'),
					new_varchar_value('C')]
				t.next_values(collation_values)
			}
			t.done()
		}
		'CREATE VIRTUAL TABLE pg_am (oid INTEGER, amname VARCHAR(255), amhandler VARCHAR(255), amtype VARCHAR(1))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               fn (mut t VirtualTable) ! {
			// A local, because -autofree does not free an array literal that is
			// an argument (https://github.com/vlang/v/issues/33491).
			row_values := [new_integer_value(403), new_varchar_value('btree'),
				new_varchar_value('bthandler'), new_varchar_value('i')]
			t.next_values(row_values)
			t.done()
		}
		'CREATE VIRTUAL TABLE pg_language (oid INTEGER, lanname VARCHAR(255), lanowner INTEGER, lanispl BOOLEAN, lanpltrusted BOOLEAN, lanplcallfoid INTEGER, laninline INTEGER, lanvalidator INTEGER, lanacl VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     fn (mut t VirtualTable) ! {
			for i, name in ['internal', 'c', 'sql'] {
				// A local, because -autofree does not free an array literal that is
				// an argument (https://github.com/vlang/v/issues/33491).
				row_values := [new_integer_value(12 + i), new_varchar_value(name),
					new_integer_value(pg_user_oid), new_boolean_value(false),
					new_boolean_value(name == 'sql'), new_integer_value(0), new_integer_value(0),
					new_integer_value(0), new_null_value(.is_varchar)]
				t.next_values(row_values)
			}
			t.done()
		}
		'CREATE VIRTUAL TABLE pg_proc (oid INTEGER, proname VARCHAR(255), pronamespace INTEGER, proowner INTEGER, proisagg BOOLEAN, proiswindow BOOLEAN, prorettype VARCHAR(255), prolang INTEGER, proargdefaults VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 pg_empty_table
		'CREATE VIRTUAL TABLE pg_inherits (inhrelid INTEGER, inhparent INTEGER, inhseqno INTEGER)':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               pg_empty_table
		'CREATE VIRTUAL TABLE pg_constraint (oid INTEGER, conname VARCHAR(255), connamespace INTEGER, contype VARCHAR(1), condeferrable BOOLEAN, condeferred BOOLEAN, convalidated BOOLEAN, conrelid INTEGER, contypid INTEGER, conindid INTEGER, confrelid INTEGER, confupdtype VARCHAR(1), confdeltype VARCHAR(1), confmatchtype VARCHAR(1), conislocal BOOLEAN, coninhcount INTEGER, connoinherit BOOLEAN, conkey VARCHAR(255), confkey VARCHAR(255), conbin VARCHAR(255), consrc VARCHAR(255))':                                                                                                                                                                                                                                                                                              pg_empty_table
		'CREATE VIRTUAL TABLE pg_index (indexrelid INTEGER, indrelid INTEGER, indnatts INTEGER, indisunique BOOLEAN, indisprimary BOOLEAN, indisexclusion BOOLEAN, indimmediate BOOLEAN, indisclustered BOOLEAN, indisvalid BOOLEAN, indcheckxmin BOOLEAN, indisready BOOLEAN, indislive BOOLEAN, indisreplident BOOLEAN, indkey VARCHAR(255), indcollation VARCHAR(255), indclass VARCHAR(255), indoption VARCHAR(255), indexprs VARCHAR(255), indpred VARCHAR(255))':                                                                                                                                                                                                                                                                                                                           pg_empty_table
		'CREATE VIRTUAL TABLE pg_trigger (oid INTEGER, tgrelid INTEGER, tgname VARCHAR(255), tgfoid INTEGER, tgtype INTEGER, tgenabled VARCHAR(1), tgisinternal BOOLEAN, tgconstrrelid INTEGER, tgconstrindid INTEGER, tgconstraint INTEGER, tgdeferrable BOOLEAN, tginitdeferred BOOLEAN, tgnargs INTEGER, tgattr VARCHAR(255), tgargs VARCHAR(255), tgqual VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                      pg_empty_table
		'CREATE VIRTUAL TABLE pg_rewrite (oid INTEGER, rulename VARCHAR(255), ev_class INTEGER, ev_type VARCHAR(1), ev_enabled VARCHAR(1), is_instead BOOLEAN, ev_qual VARCHAR(255), ev_action VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    pg_empty_table
		'CREATE VIRTUAL TABLE pg_aggregate (aggfnoid INTEGER, aggkind VARCHAR(1), aggnumdirectargs INTEGER, aggtransfn VARCHAR(255), aggfinalfn VARCHAR(255), aggsortop INTEGER, aggtranstype INTEGER, agginitval VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 pg_empty_table
		'CREATE VIRTUAL TABLE pg_default_acl (oid INTEGER, defaclrole INTEGER, defaclnamespace INTEGER, defaclobjtype VARCHAR(1), defaclacl VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       pg_empty_table
		'CREATE VIRTUAL TABLE pg_extension (oid INTEGER, extname VARCHAR(255), extowner INTEGER, extnamespace INTEGER, extrelocatable BOOLEAN, extversion VARCHAR(255), extconfig VARCHAR(255), extcondition VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      pg_empty_table
		'CREATE VIRTUAL TABLE pg_available_extensions (name VARCHAR(255), default_version VARCHAR(255), installed_version VARCHAR(255), comment VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   pg_empty_table
		'CREATE VIRTUAL TABLE pg_event_trigger (oid INTEGER, evtname VARCHAR(255), evtevent VARCHAR(255), evtowner INTEGER, evtfoid INTEGER, evtenabled VARCHAR(1), evttags VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       pg_empty_table
		'CREATE VIRTUAL TABLE pg_foreign_data_wrapper (oid INTEGER, fdwname VARCHAR(255), fdwowner INTEGER, fdwhandler INTEGER, fdwvalidator INTEGER, fdwacl VARCHAR(255), fdwoptions VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             pg_empty_table
		'CREATE VIRTUAL TABLE pg_foreign_server (oid INTEGER, srvname VARCHAR(255), srvowner INTEGER, srvfdw INTEGER, srvtype VARCHAR(255), srvversion VARCHAR(255), srvacl VARCHAR(255), srvoptions VARCHAR(255))':                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              pg_empty_table
	}
	for create_table, data in pg_tables {
		name := create_table.all_after('CREATE VIRTUAL TABLE ').all_before(' ')
		db.create_flagged_virtual_table(create_table, data, [
			pg_table_features[name],
		]) or {
			if err !is SQLState42P07 {
				return err
			}
		}
	}
}

const pg_database_oid = 13000
const pg_last_system_oid = 13000
const pg_catalog_namespace_oid = 11
const pg_default_tablespace_oid = 1663
const pg_utf8_encoding = 6

// PGType is a built-in type of pg_type.
struct PGType {
	oid      int
	name     string
	len      int
	category string
}

const pg_types = [
	PGType{16, 'bool', 1, 'B'},
	PGType{20, 'int8', 8, 'N'},
	PGType{21, 'int2', 2, 'N'},
	PGType{23, 'int4', 4, 'N'},
	PGType{25, 'text', -1, 'S'},
	PGType{700, 'float4', 4, 'N'},
	PGType{701, 'float8', 8, 'N'},
	PGType{1042, 'bpchar', -1, 'S'},
	PGType{1043, 'varchar', -1, 'S'},
	PGType{1082, 'date', 4, 'D'},
	PGType{1083, 'time', 8, 'D'},
	PGType{1114, 'timestamp', 8, 'D'},
	PGType{1184, 'timestamptz', 8, 'D'},
	PGType{1266, 'timetz', 12, 'D'},
	PGType{1700, 'numeric', -1, 'N'},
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

// pg_format_type is format_type(): the SQL name of a type of pg_type, with the
// type modifier.
fn pg_format_type(oid int, typmod int) string {
	name := match oid {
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
	if oid in [1083, 1114, 1184, 1266] && typmod >= 0 {
		// The precision goes before "with time zone" or "without time zone",
		// and it is not plus 4.
		words := name.split_nth(' ', 2)
		return '${words[0]}(${typmod}) ${words[1]}'
	}
	if typmod < 4 {
		return name
	}
	if oid == 1700 {
		return '${name}(${(typmod - 4) >> 16},${(typmod - 4) & 0xffff})'
	}

	return '${name}(${typmod - 4})'
}

// pg_table_features are the features of the tables of
// register_pg_virtual_tables, by name.
const pg_table_features = {
	'pg_database':             vsql_pg_database
	'pg_namespace':            vsql_pg_namespace
	'pg_attribute':            vsql_pg_attribute
	'pg_attrdef':              vsql_pg_attrdef
	'pg_roles':                vsql_pg_roles
	'pg_tablespace':           vsql_pg_tablespace
	'pg_settings':             vsql_pg_settings
	'pg_description':          vsql_pg_description
	'pg_shdescription':        vsql_pg_shdescription
	'pg_depend':               vsql_pg_depend
	'pg_conversion':           vsql_pg_conversion
	'pg_collation':            vsql_pg_collation
	'pg_am':                   vsql_pg_am
	'pg_language':             vsql_pg_language
	'pg_inherits':             vsql_pg_inherits
	'pg_constraint':           vsql_pg_constraint
	'pg_index':                vsql_pg_index
	'pg_trigger':              vsql_pg_trigger
	'pg_rewrite':              vsql_pg_rewrite
	'pg_aggregate':            vsql_pg_aggregate
	'pg_default_acl':          vsql_pg_default_acl
	'pg_extension':            vsql_pg_extension
	'pg_available_extensions': vsql_pg_available_extensions
	'pg_event_trigger':        vsql_pg_event_trigger
	'pg_foreign_data_wrapper': vsql_pg_foreign_data_wrapper
	'pg_foreign_server':       vsql_pg_foreign_server
	'pg_class':                vsql_pg_class
	'pg_statio_user_tables':   vsql_pg_statio_user_tables
	'pg_type':                 vsql_pg_type
	'pg_enum':                 vsql_pg_enum
	'pg_proc':                 vsql_pg_proc
}

// pg_user_oid is the oid of the only user, see pg_get_userbyid.
const pg_user_oid = 10

// pg_collation_of is the oid of the collation (in pg_collation) of a column of
// the type typ. It is 0 for a type that is not a character string, and 100
// (the "default" collation) for the default collation.
fn pg_collation_of(c &CatalogConnection, typ Type) int {
	if !typ.typ.is_string() {
		return 0
	}
	if typ.collation.is_default() {
		return 100
	}

	numbers := c.all_collations().map(it.collation.number())
	return pg_collation_oid + numbers.index(typ.collation.number())
}

// pg_collation_oid is the oid of the first collation of pg_collation. The
// oids of the other collations come after it, in the order of all_collations.
const pg_collation_oid = 12100

// pg_oids returns the oids of the schemas (by name) and of the tables (by
// storage_id) for the PostgreSQL system catalog. The oids start at 16384, like
// the objects that a PostgreSQL user creates. The schemas come first (ordered
// by name), and then the tables (in the order of information_schema_tables).
// PgOids is the result of pg_oids. It is a struct, because -autofree does not
// free the locals of a function with more than one return value
// (https://github.com/vlang/v/issues/34316).
struct PgOids {
	namespaces map[string]int
	tables     map[string]int
}

fn pg_oids(c &CatalogConnection, mut conn Connection) !PgOids {
	mut names := c.storage.schemas.keys()
	// A file from before the VSQL schema can have a schema with that name
	// already.
	for name in system_schema_names {
		if name !in names {
			names << name
		}
	}
	names.sort()

	mut oid := 16384
	mut namespaces := map[string]int{}
	for name in names {
		namespaces[name] = oid
		oid++
	}
	mut tables := map[string]int{}
	for table in c.information_schema_tables(mut conn)! {
		tables[table.name.storage_id()] = oid
		oid++
	}

	return PgOids{namespaces, tables}
}

fn pg_empty_table(mut t VirtualTable) ! {
	t.done()
}

fn pg_empty_string(_ FunctionContext, _ []Value) !Value {
	return new_varchar_value('')
}

fn pg_encoding_to_char(_ FunctionContext, _ []Value) !Value {
	return new_varchar_value('UTF8')
}
