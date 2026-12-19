module vsql

// testing_d_vsqltest.v has the helpers that the SQL tests (sql_test.v) and
// the V tests in the other *_test.v files use. V compiles each *_test.v file
// on its own, so these files cannot share code with each other. V compiles
// this file only with "-d vsqltest" (see the Makefile). Thus, it is not part
// of the module in other builds, and the coverage does not include it.

import encoding.binary
import net
import os
import strings
import time

$if windows {
	#include "@VMODROOT/vsql/testing_crash_windows.h"
}

fn C.vsql_test_install_crash_report()
fn C.vsql_test_set_location(&char)

// install_sql_test_crash_report makes a crash on Windows (such as an access
// violation) print more than V prints:
//
// - The test that ran when the crash occurred.
// - The address that the process tried to read or write.
// - The stack of the thread that crashed. Each address is a module and an
//   offset into that module.
//
// V prints only the address of the crash. See testing_crash_windows.h.
fn install_sql_test_crash_report() {
	$if windows {
		C.vsql_test_install_crash_report()
	}
}

// set_sql_test_location sets the test name that a crash report prints (see
// install_sql_test_crash_report).
fn set_sql_test_location(location string) {
	$if windows {
		C.vsql_test_set_location(&char(location.str))
	}
}

// sql_test_dir is the directory for the database files of the tests in this
// process.
fn sql_test_dir() string {
	// Locals, because -autofree does not free a call result that is an
	// argument.
	temp := os.temp_dir()
	name := 'vsql-sql-test-${os.getpid()}'
	dir := os.join_path(temp, name)

	return dir
}

// sql_test_page_size is the page size of sql_test_options.
const sql_test_page_size = 256

// free_sql_test_options frees the mutex of options (see sql_test_options).
// Call it after all connections that use the options close.
fn free_sql_test_options(options ConnectionOptions) {
	mut mutex := options.mutex
	mutex.destroy()
	unsafe { free(mutex) }
}

// sql_test_options are the connection options for all of the tests:
//
// - Small pages make even small tests split pages and keep large values on
//   more than one page.
// - A test runs its connections one statement at a time, so CREATE INDEX
//   cannot wait for another connection.
// - With a small page cache, pages go out of the cache frequently and the
//   tests read them again.
fn sql_test_options() ConnectionOptions {
	mut options := default_connection_options()
	options.page_size = sql_test_page_size
	options.create_index_timeout = 0
	options.cache_size = 4

	// The statements of a test run one after another, so a transaction that
	// waits for another connection would always time out.
	options.lock_timeout = 0

	return options
}

// sql_test_now is the time for all of the tests: 09:05:03.120056 UTC, with a
// local time zone of +05:00 (so the local time is 14:05:03.120056).
fn sql_test_now() (time.Time, i16) {
	return time.new(time.Time{
		year:       2022
		month:      7
		day:        4
		hour:       9
		minute:     5
		second:     3
		nanosecond: 120056000
	}), 300
}

// SQLTestTickingClock is the clock for "clock tick". It starts at
// sql_test_now, and each read gives a time that is one second after the time
// of the read before it.
struct SQLTestTickingClock {
mut:
	ticks int
}

fn (mut c SQLTestTickingClock) now() (time.Time, i16) {
	now, offset := sql_test_now()
	c.ticks++

	return now.add_seconds(c.ticks - 1), offset
}

// SQLTestOutput is what a statement returned, in the format of the expected
// output of a test.
struct SQLTestOutput {
mut:
	// error is the error of the statement. If it is set, the other fields are
	// empty.
	error string
	// flags are the features of the statement, for the "flags" directive.
	flags    string
	warnings []string
	msg      string
	rows     []string
}

// PGTestClient is a minimal PostgreSQL client that runs the tests through the
// server. query uses the simple query protocol. The tests of the extended
// query protocol send its messages one at a time (see send).
struct PGTestClient {
mut:
	conn &net.TcpConn
	// parameters are the run-time parameters that the server sent (with
	// ParameterStatus) when the client connected.
	parameters map[string]string
	// backend_key_data is true if the server sent BackendKeyData.
	backend_key_data bool
}

fn new_pg_test_client(port int, database string) !&PGTestClient {
	// A local, because -autofree does not free a string that is an argument.
	address := '127.0.0.1:${port}'
	mut client := &PGTestClient{
		conn: net.dial_tcp(address)!
	}

	// On a slow machine, a statement can take more time than the default of V
	// (30 seconds).
	client.conn.set_read_timeout(10 * time.minute)
	client.startup(database)!

	return client
}

// startup sends a StartupMessage, and then reads the replies of the server
// until it is ready for queries.
fn (mut c PGTestClient) startup(database string) ! {
	// StartupMessage: its length, protocol 3.0, then name/value pairs. The
	// buffer has its size, so that it never grows (-autofree does not free the
	// buffer that an array outgrows).
	names := ['user', 'vsql', 'database', database]
	mut size := 4 + 4 + 1
	for i in 0 .. names.len {
		size += names[i].len + 1
	}
	mut startup := []u8{cap: size}
	pg_test_put_int32(mut startup, size)
	pg_test_put_int32(mut startup, 196608)
	for i in 0 .. names.len {
		unsafe { startup.push_many(names[i].str, names[i].len) }
		startup << 0
	}
	startup << 0
	c.conn.write(startup)!

	// AuthenticationOk, ParameterStatus for each parameter, BackendKeyData, and
	// then ReadyForQuery. An error tells that the server could not open the
	// database.
	for {
		message := c.read_message()!
		msg_type := message.typ
		msg := message.body
		match msg_type {
			`E` {
				return error(pg_test_fields(msg)['M'])
			}
			`S` {
				end := pg_test_string_end(msg, 0)
				c.parameters[msg[..end].bytestr()] = msg[end + 1..msg.len - 1].bytestr()
			}
			`K` {
				c.backend_key_data = true
			}
			`Z` {
				break
			}
			else {}
		}
	}
}

fn (mut c PGTestClient) query(stmt string) !SQLTestOutput {
	// The capacity, so that the message never grows.
	mut query := []u8{cap: stmt.len + 6}
	query << `Q`
	pg_test_put_int32(mut query, stmt.len + 5)
	unsafe { query.push_many(stmt.str, stmt.len) }
	query << 0
	c.conn.write(query)!

	mut output := SQLTestOutput{}
	mut columns := []string{}
	mut oids := []int{}
	mut typmods := []int{}
	for {
		message := c.read_message()!
		msg_type := message.typ
		msg := message.body
		match msg_type {
			// RowDescription: the name of each column, the table and column
			// (6 bytes), the type oid, the type length (2 bytes), the type
			// modifier, then the format (2 bytes).
			`T` {
				count := pg_test_read_int16(msg, 0)
				columns = []string{cap: count}
				oids = []int{cap: count}
				typmods = []int{cap: count}
				mut at := 2
				for _ in 0 .. count {
					end := pg_test_string_end(msg, at)
					columns << msg[at..end].bytestr()
					oids << pg_test_read_int32(msg, end + 7)
					typmods << pg_test_read_int32(msg, end + 13)
					at = end + 1 + 18
				}
			}
			// DataRow: the length and text of each value. A length of -1 is a
			// NULL (UNKNOWN for a BOOLEAN), a BOOLEAN is "t" or "f", and a TIME
			// or TIMESTAMP is in PostgreSQL's format (see pg_test_time).
			`D` {
				mut line := ''
				mut at := 2
				for i, column in columns {
					len := pg_test_read_int32(msg, at)
					at += 4
					raw := if len >= 0 { msg[at..at + len].bytestr() } else { 'NULL' }
					if len >= 0 {
						at += len
					}
					// Each string is a local, because -autofree does not free a
					// string that the code replaces.
					text := pg_test_value_text(raw, len >= 0, oids[i], typmods[i])
					line = '${line}${column}: ${text} '
					// -autofree does not free text, because pg_test_value_text is
					// after this function (https://github.com/vlang/v/issues/33647).
					$if autofree {
						$if !vsql_arena ? {
							unsafe { text.free() }
						}
					}
				}
				output.rows << line.trim_space()
			}
			// CommandComplete: the tag of a statement that has no columns is
			// its msg (see pg_test_tag). The client does not use the tag of a
			// query (such as "SELECT 3"), because the rows show the result.
			`C` {
				tag := msg[..msg.len - 1].bytestr()
				if columns.len == 0 {
					output.msg = pg_test_tag(tag)
				}
			}
			// EmptyQueryResponse: there is no result (see
			// test_server_empty_query).
			`I` {}
			// The server sends XX000 (internal_error) for an error that has no
			// SQLSTATE. The V API gives the code 00000 for this error, so the
			// output is the same.
			`E`, `N` {
				fields := pg_test_fields(msg)
				code := if fields['C'] == 'XX000' { '00000' } else { fields['C'] }
				if msg_type == `E` {
					output.error = 'error ${code}: ${fields['M']}'
				} else {
					output.warnings << 'warning ${code}: ${fields['M']}'
				}
			}
			`Z` {
				break
			}
			else {
				return error('unexpected message: ${msg_type.ascii_str()}')
			}
		}
	}

	return output
}

// send sends a message of the extended query protocol, such as `P` (Parse).
// send does not read the replies (see replies).
fn (mut c PGTestClient) send(msg_type u8, fields ...[]u8) ! {
	mut body := []u8{}
	for field in fields {
		body << field
	}
	mut msg := [msg_type]
	pg_test_put_int32(mut msg, body.len + 4)
	msg << body
	c.conn.write(msg)!
}

// parse sends a Parse message, with the type OID of each parameter (0 if the
// server must find the type).
fn (mut c PGTestClient) parse(name string, query string, oids []int) ! {
	mut types := pg_test_int16(oids.len)
	for oid in oids {
		pg_test_put_int32(mut types, oid)
	}
	c.send(`P`, pg_test_string(name), pg_test_string(query), types)!
}

// bind sends a Bind message. Each parameter is text, unless
// parameter_formats gives a different format. A parameter that is none is a
// NULL (see pg_test_text).
fn (mut c PGTestClient) bind(portal string, statement string, parameter_formats []int, params []?[]u8, result_formats []int) ! {
	mut values := pg_test_int16(params.len)
	for param in params {
		if value := param {
			pg_test_put_int32(mut values, value.len)
			values << value
		} else {
			pg_test_put_int32(mut values, -1)
		}
	}
	c.send(`B`, pg_test_string(portal), pg_test_string(statement), pg_test_int16s(parameter_formats),
		values, pg_test_int16s(result_formats))!
}

// describe sends a Describe of a statement (`S`) or portal (`P`).
fn (mut c PGTestClient) describe(kind u8, name string) ! {
	c.send(`D`, [kind], pg_test_string(name))!
}

// execute sends an Execute of a portal, for up to max_rows rows (0 for all of
// them).
fn (mut c PGTestClient) execute(portal string, max_rows int) ! {
	c.send(`E`, pg_test_string(portal), pg_test_int32(max_rows))!
}

// sync sends a Sync. It returns the replies to the Sync and to the messages
// before it (see replies).
fn (mut c PGTestClient) sync() ![]string {
	c.send(`S`)!

	return c.replies(-1)
}

// replies reads n messages (or all of the messages to the next ReadyForQuery
// if n is -1). It returns a line for each message: its name and its contents.
// A value of a DataRow is its text, or NULL. If the value has a byte that you
// cannot print, the line has the bytes in hex.
fn (mut c PGTestClient) replies(n int) ![]string {
	mut replies := []string{}
	for n < 0 || replies.len < n {
		message := c.read_message()!
		msg_type := message.typ
		msg := message.body
		replies << match msg_type {
			`1` {
				'ParseComplete'
			}
			`2` {
				'BindComplete'
			}
			`3` {
				'CloseComplete'
			}
			`n` {
				'NoData'
			}
			`s` {
				'PortalSuspended'
			}
			`I` {
				'EmptyQueryResponse'
			}
			`Z` {
				'ReadyForQuery'
			}
			`C` {
				'CommandComplete ${msg[..msg.len - 1].bytestr()}'
			}
			`E`, `N` {
				fields := pg_test_fields(msg)
				'${if msg_type == `E` { 'ErrorResponse' } else { 'NoticeResponse' }} ${fields['C']} ${fields['M']}'
			}
			`t` {
				mut oids := []string{}
				for i in 0 .. pg_test_read_int16(msg, 0) {
					oids << pg_test_read_int32(msg, 2 + 4 * i).str()
				}
				'ParameterDescription ${oids.join(' ')}'.trim_space()
			}
			// The name, type and format of each column.
			`T` {
				mut columns := []string{}
				mut at := 2
				for _ in 0 .. pg_test_read_int16(msg, 0) {
					end := pg_test_string_end(msg, at)
					columns << '${msg[at..end].bytestr()} ${pg_test_read_int32(msg, end + 7)} ${pg_test_read_int16(msg, end + 17)}'
					at = end + 1 + 18
				}
				'RowDescription ${columns.join(', ')}'
			}
			`D` {
				mut values := []string{}
				mut at := 2
				for _ in 0 .. pg_test_read_int16(msg, 0) {
					len := pg_test_read_int32(msg, at)
					at += 4
					if len < 0 {
						values << 'NULL'
						continue
					}
					value := msg[at..at + len]
					at += len
					values << if value.all(it >= 32 && it < 127) {
						value.bytestr()
					} else {
						value.hex()
					}
				}
				'DataRow ${values.join(', ')}'
			}
			else {
				'unexpected ${msg_type.ascii_str()}'
			}
		}
		if msg_type == `Z` {
			break
		}
	}

	return replies
}

// pg_test_time changes a TIME or TIMESTAMP from the PostgreSQL format that
// the server sends (such as "2024-01-02 03:04:05.5+05:30") to the format of
// the V API:
//
// - A "T" between the date and the time.
// - The fractional seconds have the number of digits of the precision (the
//   type modifier).
// - A time zone such as "+0530".
// pg_test_value_text is the text of a value in a DataRow, as the tests expect it. It
// is a copy.
fn pg_test_value_text(raw string, not_null bool, oid int, typmod int) string {
	if oid == 16 {
		return match raw {
			't' { 'TRUE' }
			'f' { 'FALSE' }
			else { 'UNKNOWN' }
		}
	}
	if not_null && (oid == 1083 || oid == 1114 || oid == 1184 || oid == 1266) {
		return pg_test_time(raw, oid, typmod)
	}
	return raw.clone()
}

fn pg_test_time(text string, oid int, typmod int) string {
	// A builder, because -autofree does not free the old value of a string
	// that an assignment replaces.
	mut end := text.len
	if oid in [1184, 1266] {
		end--
		for text[end] != `+` && text[end] != `-` {
			end--
		}
	}
	mut sb := strings.new_builder(text.len + typmod + 8)
	for i in 0 .. end {
		sb.write_u8(if text[i] == ` ` { `T` } else { text[i] })
	}
	if typmod > 0 {
		mut dot := -1
		for i in 0 .. end {
			if text[i] == `.` {
				dot = i
			}
		}
		mut zeros := typmod
		if dot < 0 {
			sb.write_u8(`.`)
		} else {
			zeros -= end - dot - 1
		}
		for _ in 0 .. zeros {
			sb.write_u8(`0`)
		}
	}
	// The zone is +HH or +HH:MM, which becomes +HHMM.
	if end < text.len {
		for i in end .. text.len {
			if text[i] != `:` {
				sb.write_u8(text[i])
			}
		}
		if text.len - end == 3 {
			sb.write_string('00')
		}
	}
	return sb.str()
}

// pg_test_text gives the parameters of a Bind in text. A value of "NULL" is a
// NULL.
fn pg_test_text(values ...string) []?[]u8 {
	mut params := []?[]u8{}
	for value in values {
		params << if value == 'NULL' { none } else { value.bytes() }
	}

	return params
}

fn pg_test_string(s string) []u8 {
	mut b := s.bytes()
	b << 0

	return b
}

fn pg_test_int16(x int) []u8 {
	mut b := []u8{len: 2}
	binary.big_endian_put_u16(mut b, u16(x))

	return b
}

// pg_test_int16s gives a count and then each of the values, such as the
// format codes of a Bind.
fn pg_test_int16s(values []int) []u8 {
	mut b := pg_test_int16(values.len)
	for value in values {
		pg_test_put_int16(mut b, value)
	}

	return b
}

// pg_test_tag changes the tag of a CommandComplete to the msg of a Result
// from the V API. An INSERT tag has an OID ("INSERT 0 3"), and the tag of a
// START TRANSACTION is BEGIN.
fn pg_test_tag(tag string) string {
	if tag.starts_with('INSERT 0 ') {
		return 'INSERT ${tag[9..]}'
	}
	if tag == 'BEGIN' {
		return 'START TRANSACTION'
	}

	return tag
}

fn (mut c PGTestClient) close() {
	// A local, because -autofree does not free an array literal that is an
	// argument (https://github.com/vlang/v/issues/33491).
	terminate := [u8(`X`), 0, 0, 0, 4]
	c.conn.write(terminate) or {}
	c.conn.close() or {}
}

// PGTestMessage is a message from the server.
struct PGTestMessage {
	typ  u8
	body []u8
}

// read_message returns the next message. It returns a struct, because
// -autofree does not free the values of a multiple assignment
// (https://github.com/vlang/v/issues/33544).
fn (mut c PGTestClient) read_message() !PGTestMessage {
	header := c.read_exactly(5)!
	body := c.read_exactly(pg_test_read_int32(header, 1) - 4)!

	return PGTestMessage{
		typ:  header[0]
		body: body
	}
}

fn (mut c PGTestClient) read_exactly(n int) ![]u8 {
	mut buf := []u8{len: n}
	mut read := 0
	for read < n {
		read += c.conn.read(mut buf[read..])!
	}

	return buf
}

// pg_test_fields returns the fields of an ErrorResponse or NoticeResponse.
fn pg_test_fields(msg []u8) map[string]string {
	mut fields := map[string]string{}
	mut at := 0
	for at < msg.len && msg[at] != 0 {
		end := pg_test_string_end(msg, at + 1)
		fields[msg[at].ascii_str()] = msg[at + 1..end].bytestr()
		at = end + 1
	}

	return fields
}

// pg_test_string_end gives the position of the zero byte at the end of the
// string that starts at the position at.
fn pg_test_string_end(b []u8, at int) int {
	mut end := at
	for b[end] != 0 {
		end++
	}

	return end
}

// pg_test_put_int32 appends x to b. It does not make an array, because
// -autofree does not free an array that a push appends
// (https://github.com/vlang/v/issues/33499).
//
// The messages are never sliced while they grow, so b can free each buffer
// that it outgrows.
fn pg_test_put_int32(mut b []u8, x int) {
	b << u8(x >> 24)
	b << u8(x >> 16)
	b << u8(x >> 8)
	b << u8(x)
}

// pg_test_put_int16 appends x to b, like pg_test_put_int32.
fn pg_test_put_int16(mut b []u8, x int) {
	b << u8(x >> 8)
	b << u8(x)
}

fn pg_test_int32(x int) []u8 {
	mut b := []u8{len: 4}
	binary.big_endian_put_u32(mut b, u32(x))

	return b
}

fn pg_test_read_int32(b []u8, at int) int {
	return int(i32(binary.big_endian_u32(b[at..at + 4])))
}

fn pg_test_read_int16(b []u8, at int) int {
	return int(binary.big_endian_u16(b[at..at + 2]))
}

// start_sql_test_server_with starts a server with the given options. The
// server of the SQL tests comes from start_sql_test_server.
fn start_sql_test_server_with(options ServerOptions) !&Server {
	mut server := new_server(options)
	server.listen()!
	spawn fn (mut server Server) {
		server.serve() or { eprintln('server stopped: ${err}') }
	}(mut server)

	return server
}

// run_in_child runs the child function with the name (see child_function) in
// a child process. It returns the exit code of the child and the text that
// the child wrote to stderr. Use it for code that stops the process, such as
// a panic (you cannot recover from a panic). The coverage of the child is
// still counted, because the child writes it when it exits.
//
// Windows has no fork. Thus, on Windows the child is this test program again,
// with VSQL_TEST_CHILD set to the name. Then the program runs only that
// function (see testsuite_begin in storage_test.v). The result also has the
// text that the child wrote to stdout, because os.exec cannot keep the two
// apart. run_in_child changes the line endings from \r\n to \n.
fn run_in_child(name string) !(int, string) {
	$if windows {
		os.setenv('VSQL_TEST_CHILD', name, true)
		result := os.exec([os.executable()])
		os.unsetenv('VSQL_TEST_CHILD')

		return result.exit_code, result.output.replace('\r\n', '\n')
	} $else {
		stderr_path := os.join_path(os.temp_dir(), 'vsql-sql-test-child-${os.getpid()}.txt')
		pid := os.fork()
		if pid == 0 {
			stderr_file := os.create(stderr_path) or { exit(100) }
			C.dup2(stderr_file.fd, 2)
			child_function(name)()
			exit(0)
		}

		mut status := 0
		C.waitpid(pid, &status, 0)
		stderr := os.read_file(stderr_path)!
		os.rm(stderr_path)!

		return (status >> 8) & 0xff, stderr
	}
}

// child_function is the code that run_in_child runs in a child process.
fn child_function(name string) fn () {
	return match name {
		'catalog' {
			fn () {
				mut db := open(':memory:') or { panic(err) }
				db.current_catalog = 'NOPE'
				_ := db.catalog()
			}
		}
		'catalog_for' {
			fn () {
				mut db := open(':memory:') or { panic(err) }
				_ := db.catalog_for(Identifier{ catalog_name: 'NOPE' })
			}
		}
		'page_add' {
			fn () {
				mut page := new_page(kind_leaf, 64)
				page.add(new_page_object('k'.bytes(), 1, 0, []u8{len: 100})) or {}
			}
		}
		'crash_point' {
			fn () {
				mut state := unsafe { &CrashPoint(crash_point_state) }
				unsafe {
					*state = CrashPoint{
						at: 2
					}
				}
				crash_point()
				eprintln('first crash point passed')
				crash_point()
				eprintln('second crash point passed')
			}
		}
		'remove_log' {
			// It stops at the crash point in CatalogConnection.remove_log (see
			// test_last_connection_stops_before_removing_log).
			fn () {
				mut db := open(os.getenv('VSQL_TEST_REMOVE_LOG_PATH')) or { panic(err) }
				db.query('CREATE TABLE t (x INT)') or { panic(err) }
				db.query('INSERT INTO t (x) VALUES (1)') or { panic(err) }
				db.query('INSERT INTO t (x) VALUES (2)') or { panic(err) }
				mut state := unsafe { &CrashPoint(crash_point_state) }
				unsafe {
					*state = CrashPoint{
						at:    state.count + 1
						count: state.count
					}
				}
				eprintln('closing')
				db.close()
				eprintln('closed')
			}
		}
		else {
			panic('unknown child function: ${name}')
		}
	}
}

// A panic is for a condition that cannot occur. Thus, the child functions
// break an invariant directly, to make sure that vsql stops and does not
// continue with bad data.
//
// The exit code is 1. But on Linux ARM64 the backtrace of V (after the
// message) can crash, and then the exit code is 255
// (https://github.com/vlang/v/issues/31422).
const panic_exit_codes = $if linux && arm64 { [1, 255] } $else { [1] }

const flagging_prepare = 'PROCEDURE s (SQLSTATE, :q CHAR(9)); PREPARE s FROM :q; '

const flagging_dynamic_cursor = flagging_prepare + 'DECLARE c CURSOR FOR s; '

// The features of SQL-client modules. Each module needs its language (B112),
// but the rows here do not include B112.
const flagging_modules = {
	// A host parameter is not a <dynamic parameter specification> (B031). A
	// cursor statement in a module is standard, so it does not get the V codes
	// that it gets outside of a module (such as V108-01).
	'PROCEDURE p (SQLSTATE); COMMIT;':                                                                                                                                                                                                                                                  []string{}
	'PROCEDURE p (SQLSTATE, :x INT); DELETE FROM t WHERE x = :x;':                                                                                                                                                                                                                      []string{}
	'PROCEDURE p (SQLSTATE, :x INT); SELECT x INTO :x FROM t;':                                                                                                                                                                                                                         []string{}
	"PROCEDURE p (SQLSTATE); SET SCHEMA 'x';":                                                                                                                                                                                                                                          ['F761']
	'DECLARE c CURSOR FOR SELECT x FROM t; PROCEDURE o (SQLSTATE); OPEN c; PROCEDURE f (SQLSTATE, :x INT); FETCH c INTO :x; PROCEDURE d (SQLSTATE); DELETE FROM t WHERE CURRENT OF c; PROCEDURE u (SQLSTATE); UPDATE t SET x = 1 WHERE CURRENT OF c; PROCEDURE e (SQLSTATE); CLOSE c;': []string{}
	// The parser and the lexer still find features, also in a host parameter
	// that the statement does not use.
	'PROCEDURE p (SQLSTATE); DELETE FROM t WHERE x = CURRENT_SCHEMA;':                                                                                                                                                                                                                  ['F763']
	'PROCEDURE p (SQLSTATE, :x BIGINT); COMMIT;':                                                                                                                                                                                                                                       ['T071']
	"PROCEDURE p (SQLSTATE); DELETE FROM t WHERE x = 'a'\n'b';":                                                                                                                                                                                                                        ['F271']
	'DECLARE c CURSOR WITHOUT HOLD FOR SELECT x FROM t FETCH FIRST 1 ROW ONLY; PROCEDURE o (SQLSTATE); OPEN c;':                                                                                                                                                                        [
		'F857',
		'T551',
	]
	'DECLARE c CURSOR FOR SELECT x FROM t; PROCEDURE o (SQLSTATE); OPEN c; PROCEDURE f (SQLSTATE, :x INT); FETCH NEXT FROM c INTO :x;':                                                                                                                                                 ['F432']
	// Connection statements.
	'PROCEDURE p (SQLSTATE); CONNECT TO DEFAULT;':                                                                                                                                                                                                                                      ['F771']
	'PROCEDURE p (SQLSTATE); SET CONNECTION DEFAULT;':                                                                                                                                                                                                                                  ['F771']
	'PROCEDURE p (SQLSTATE); DISCONNECT ALL;':                                                                                                                                                                                                                                          ['F771']
	// A descriptor name that is an identifier also needs B035.
	'PROCEDURE p (SQLSTATE); ALLOCATE DESCRIPTOR d;':                                                                                                                                                                                                                                   [
		'B031',
		'B035',
	]
	'PROCEDURE p (SQLSTATE); ALLOCATE SQL DESCRIPTOR "d";':                                                                                                                                                                                                                             [
		'B031',
		'B035',
	]
	"PROCEDURE p (SQLSTATE); ALLOCATE DESCRIPTOR 'd' WITH MAX 5;":                                                                                                                                                                                                                      ['B031']
	"PROCEDURE p (SQLSTATE); ALLOCATE DESCRIPTOR GLOBAL 'd';":                                                                                                                                                                                                                          ['B031']
	"PROCEDURE p (SQLSTATE, :n INT); ALLOCATE DESCRIPTOR 'd' WITH MAX :n;":                                                                                                                                                                                                             [
		'B031',
		'B032',
	]
	"PROCEDURE p (SQLSTATE); DEALLOCATE DESCRIPTOR 'd';":                                                                                                                                                                                                                               ['B031']
	'PROCEDURE p (SQLSTATE); DEALLOCATE DESCRIPTOR d;':                                                                                                                                                                                                                                 [
		'B031',
		'B035',
	]
	"PROCEDURE p (SQLSTATE, :n INT); GET DESCRIPTOR 'd' :n = COUNT;":                                                                                                                                                                                                                   ['B031']
	"PROCEDURE p (SQLSTATE, :n INT); GET DESCRIPTOR 'd' VALUE 1 :n = KEY_MEMBER;":                                                                                                                                                                                                      [
		'B031',
		'T301',
	]
	"PROCEDURE p (SQLSTATE); SET DESCRIPTOR 'd' COUNT = 1;":                                                                                                                                                                                                                            ['B031']
	// Prepared statements. A literal is an extension.
	flagging_prepare:                                                                                                                                                                                                                                                                   ['B031']
	"PROCEDURE s (SQLSTATE); PREPARE s FROM 'VALUES 1';":                                                                                                                                                                                                                               [
		'B031',
		'V117-01',
	]
	'PROCEDURE p (SQLSTATE, :q CHAR(9)); EXECUTE IMMEDIATE :q;':                                                                                                                                                                                                                        ['B031']
	"PROCEDURE p (SQLSTATE); EXECUTE IMMEDIATE 'COMMIT';":                                                                                                                                                                                                                              [
		'B031',
		'V118-01',
	]
	flagging_prepare + 'PROCEDURE p (SQLSTATE); DEALLOCATE PREPARE s;':                                                                                                                                                                                                                 [
		'B031',
		'B032',
	]
	flagging_prepare + "PROCEDURE p (SQLSTATE); DESCRIBE s USING DESCRIPTOR 'd';":                                                                                                                                                                                                      ['B031']
	flagging_prepare + "PROCEDURE p (SQLSTATE); DESCRIBE INPUT s USING DESCRIPTOR 'd';":                                                                                                                                                                                                [
		'B031',
		'B036',
	]
	flagging_prepare + 'PROCEDURE p (SQLSTATE); DESCRIBE s USING SQL DESCRIPTOR d;':                                                                                                                                                                                                    [
		'B031',
		'B035',
	]
	flagging_prepare + 'PROCEDURE p (SQLSTATE, :n INT); EXECUTE s USING :n;':                                                                                                                                                                                                           ['B031']
	flagging_prepare + 'PROCEDURE p (SQLSTATE, :n INT); EXECUTE s INTO :n;':                                                                                                                                                                                                            [
		'B031',
		'B032',
	]
	flagging_prepare + 'PROCEDURE p (SQLSTATE); EXECUTE s INTO DESCRIPTOR d;':                                                                                                                                                                                                          [
		'B031',
		'B032',
		'B035',
	]
	// A statement or a host parameter can have the name DESCRIPTOR.
	flagging_prepare + 'PROCEDURE p (SQLSTATE, :descriptor INT, :i INT); EXECUTE s USING :descriptor INDICATOR :i;':                                                                                                                                                                    ['B031']
	'PROCEDURE s (SQLSTATE, :q CHAR(9)); PREPARE descriptor FROM :q; PROCEDURE p (SQLSTATE); EXECUTE descriptor;':                                                                                                                                                                      ['B031']
	// Dynamic cursors, each statement on its own.
	flagging_dynamic_cursor + 'PROCEDURE p (SQLSTATE, :n INT); OPEN c USING :n;':                                                                                                                                                                                                       ['B031']
	flagging_dynamic_cursor + 'PROCEDURE p (SQLSTATE, :n INT); FETCH c INTO :n;':                                                                                                                                                                                                       ['B031']
	flagging_dynamic_cursor + 'PROCEDURE p (SQLSTATE, :n INT); FETCH NEXT FROM c INTO :n;':                                                                                                                                                                                             [
		'B031',
		'F432',
	]
	flagging_dynamic_cursor + 'PROCEDURE p (SQLSTATE); CLOSE c;':                                                                                                                                                                                                                       ['B031']
	flagging_dynamic_cursor + 'PROCEDURE p (SQLSTATE); DELETE FROM t WHERE CURRENT OF c;':                                                                                                                                                                                              ['B031']
	flagging_dynamic_cursor + 'PROCEDURE p (SQLSTATE); UPDATE t SET x = 1 WHERE CURRENT OF c;':                                                                                                                                                                                         ['B031']
	flagging_prepare + 'DECLARE c CURSOR WITHOUT HOLD FOR s; PROCEDURE p (SQLSTATE); CLOSE c;':                                                                                                                                                                                         [
		'B031',
		'T551',
	]
	// Diagnostics.
	'PROCEDURE p (SQLSTATE, :n INT); GET DIAGNOSTICS :n = NUMBER;':                                                                                                                                                                                                                     ['F120']
	'PROCEDURE p (SQLSTATE, :n INT, :m INT); GET DIAGNOSTICS :n = TRANSACTIONS_COMMITTED, :m = ROW_COUNT;':                                                                                                                                                                             [
		'F120',
		'T511',
	]
	'PROCEDURE p (SQLSTATE, :s VARCHAR(9), :n INT); GET DIAGNOSTICS CONDITION 1 :s = MESSAGE_TEXT, :n = CONDITION_NUMBER;':                                                                                                                                                             ['F120']
	'PROCEDURE p (SQLSTATE, :s CHAR(9)); GET DIAGNOSTICS CONDITION 1 :s = MESSAGE_TEXT;':                                                                                                                                                                                               [
		'F120',
		'F122',
	]
	// Indicator parameters that have different data types, in any statement.
	'PROCEDURE p (SQLSTATE, :x INT, :i SMALLINT); DELETE FROM t WHERE x = :x :i; PROCEDURE q (SQLSTATE, :x INT, :i SMALLINT); SELECT x INTO :x INDICATOR :i FROM t;':                                                                                                                   []string{}
	'PROCEDURE p (SQLSTATE, :x INT, :i SMALLINT); DELETE FROM t WHERE x = :x :i; PROCEDURE q (SQLSTATE, :x INT, :i INT); SELECT x INTO :x INDICATOR :i FROM t;':                                                                                                                        ['F611']
	"PROCEDURE p (SQLSTATE, :x INT, :i SMALLINT); DELETE FROM t WHERE x = :x :i; DECLARE c CURSOR FOR SELECT x FROM t WHERE x = :x :i AND y = ':' AND z = ':'; PROCEDURE o (SQLSTATE, :x INT, :i INT); OPEN c;":                                                                        ['F611']
	// A long name that only the module reads (not the parser) also gets F391.
	// A descriptor name in a literal does not get F391.
	'PROCEDURE procedure_name_18c (SQLSTATE, :parameter_name_18c INT); DELETE FROM t WHERE x = :parameter_name_18c;':                                                                                                                                                                   []string{}
	'PROCEDURE procedure_name_19ch (SQLSTATE); COMMIT;':                                                                                                                                                                                                                                ['F391']
	'PROCEDURE p (SQLSTATE, :parameter_name_19ch INT); DELETE FROM t WHERE x = :parameter_name_19ch;':                                                                                                                                                                                  ['F391']
	'PROCEDURE p (SQLSTATE, :s VARCHAR(99)); PREPARE statement_name_18c FROM :s;':                                                                                                                                                                                                      ['B031']
	'PROCEDURE p (SQLSTATE, :s VARCHAR(99)); PREPARE statement_name_19ch FROM :s;':                                                                                                                                                                                                     [
		'B031',
		'F391',
	]
	'PROCEDURE p (SQLSTATE, :s VARCHAR(99)); PREPARE "statement name 18c" FROM :s;':                                                                                                                                                                                                    ['B031']
	'PROCEDURE p (SQLSTATE, :s VARCHAR(99)); PREPARE "statement ""name"" 19" FROM :s;':                                                                                                                                                                                                 [
		'B031',
		'F391',
	]
	'PROCEDURE p (SQLSTATE); ALLOCATE DESCRIPTOR descriptor_name_19c;':                                                                                                                                                                                                                 [
		'B031',
		'B035',
		'F391',
	]
	"PROCEDURE p (SQLSTATE); ALLOCATE DESCRIPTOR 'descriptor_name_18';":                                                                                                                                                                                                                ['B031']
	'DECLARE cursor_name_19chars CURSOR FOR SELECT x FROM t; PROCEDURE o (SQLSTATE); OPEN cursor_name_19chars; PROCEDURE c (SQLSTATE); CLOSE cursor_name_19chars;':                                                                                                                     ['F391']
}

fn query_error(mut db Connection, sql_stmt string) string {
	db.query(sql_stmt) or { return '${sqlstate_from_int(err.code())} ${err.msg()}' }

	return ''
}

// transaction_state is the state of the transaction in the storage of the
// current catalog.
fn transaction_state(db &Connection) TransactionState {
	catalog := unsafe { db.catalogs[db.current_catalog] }
	return catalog.storage.transaction_state
}
