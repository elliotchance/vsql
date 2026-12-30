// replication_server.v has the server that sends the replication spool of a
// database to replicas (see docs/replication.rst).
//
// The protocol is one line from the client:
//
//     VSQLREPL 1 <token> <offset>\n
//
// The version is 1, and the token has no white space. If they are valid, and
// offset is the start of a record in the spool (or its end), the server replies
// with one line and the bytes of the spool from offset to its end at that time:
//
//     OK <offset>\n
//
// Otherwise it replies with an error, and sends no spool bytes:
//
//     ERR <message>\n
//
// Then the server closes the connection, so the client reads the spool until
// its end. A replica reconnects with the offset after the records that it
// applied.

module vsql

import encoding.binary
import io
import net
import strconv
import sync

// replication_protocol_version is the version of the protocol that this server
// speaks (see the protocol at the top of this file).
const replication_protocol_version = 1

// replication_request_max_length is the longest request line, without its
// newline. The token is part of it.
const replication_request_max_length = 1024

// ReplicationServerOptions are the options for new_replication_server.
pub struct ReplicationServerOptions {
pub:
	// db_file is the database file whose replication spool is served.
	db_file string
	// host is the address to listen on. If it is empty, the server uses
	// ``127.0.0.1``, which only accepts clients on the same machine.
	host string
	// port to listen on. If it is 0, the server uses any free port, see
	// ReplicationServer.port().
	port int
	// token is the secret that a client must send. It must not contain white
	// space, because it is a field of the request line.
	token string
	// verbose prints every request and error.
	verbose bool
}

// ReplicationServer serves the replication spool of one database to replicas,
// see new_replication_server.
@[heap]
pub struct ReplicationServer {
	options ReplicationServerOptions
mut:
	listener &net.TcpListener = unsafe { nil }
	// mutex is the lock of stopping and serving, like Server.mutex. Thus, stop
	// and serve agree about which of them closes the listener.
	mutex    &sync.Mutex = sync.new_mutex()
	stopping bool
	serving  bool
}

// new_replication_server creates a server. Start it with listen() and serve().
pub fn new_replication_server(options ReplicationServerOptions) &ReplicationServer {
	return &ReplicationServer{
		options: options
	}
}

// listen starts to listen on the port, but the server does not accept clients
// until you call serve().
pub fn (mut s ReplicationServer) listen() ! {
	host := if s.options.host == '' { '127.0.0.1' } else { s.options.host }
	mut family := net.AddrFamily.ip
	mut address := '${host}:${s.options.port}'
	if host.contains(':') {
		family = .ip6
		address = '[${host}]:${s.options.port}'
	}

	s.listener = net.listen_tcp(family, address) or {
		return error('cannot listen on ${address}: ${err}')
	}
}

// address is the address and port that the server listens on, such as
// "127.0.0.1:3210" or "[::]:3210".
pub fn (s &ReplicationServer) address() !string {
	if s.listener == unsafe { nil } {
		return error('replication server is not listening')
	}

	return s.listener.addr()!.str()
}

// port is the port that the server listens on, which is only known after
// listen() when ReplicationServerOptions.port is 0.
pub fn (s &ReplicationServer) port() !int {
	if s.listener == unsafe { nil } {
		return error('replication server is not listening')
	}

	return s.listener.addr()!.port()!
}

// serve accepts clients until stop() is called. Each client is handled in its
// own thread.
pub fn (mut s ReplicationServer) serve() ! {
	if s.listener == unsafe { nil } {
		return error('replication server is not listening')
	}

	s.mutex.lock()
	if s.stopping {
		s.mutex.unlock()
		return
	}
	s.serving = true
	s.mutex.unlock()

	for {
		mut conn := s.accept() or {
			s.log('${err}')
			continue
		}

		// stop holds the mutex while it connects to wake up this loop. Thus,
		// the loop does not close the listener (below) before stop connects.
		s.mutex.lock()
		stopping := s.stopping
		s.mutex.unlock()
		if stopping {
			conn.close() or {}
			break
		}

		spawn s.handle_client(mut conn)
	}

	// serve closes the listener, not stop. If stop closes it, a new listener
	// can get the same file descriptor while serve is about to wait for a
	// client. Then serve accepts the clients of the new listener.
	s.listener.close()!
}

// accept waits for the next client.
fn (mut s ReplicationServer) accept() !&net.TcpConn {
	return s.listener.accept()!
}

// stop stops accepting new clients. Clients that are already connected are not
// disconnected.
pub fn (mut s ReplicationServer) stop() ! {
	if s.listener == unsafe { nil } {
		return
	}

	s.mutex.lock()
	defer {
		s.mutex.unlock()
	}
	if s.stopping {
		return
	}
	address := s.address()!
	s.stopping = true

	if !s.serving {
		s.listener.close()!
		return
	}

	// A connection wakes up serve, which closes the listener. stop holds the
	// mutex until it connects (see serve).
	mut wake := net.dial_tcp(address.replace('0.0.0.0:', '127.0.0.1:').replace('[::]:', '[::1]:'))!
	wake.close()!
}

// handle_client runs in its own thread for one client. It reads one request,
// and sends the spool from its offset, or an error. Then it closes the
// connection, so the client reads the spool until its end.
fn (s &ReplicationServer) handle_client(mut c net.TcpConn) {
	defer {
		c.close() or {}
	}
	line := read_replication_line(mut c, replication_request_max_length) or {
		s.reject(mut c, err.msg())
		return
	}
	request := parse_replication_request(line) or {
		s.reject(mut c, err.msg())
		return
	}
	s.log('request: version ${request.version}, offset ${request.offset}')

	if request.version != replication_protocol_version {
		s.reject(mut c, 'unsupported version ${request.version}')
		return
	}
	// The token is checked before the spool is read, so a client with a wrong
	// token never gets any of it.
	if request.token != s.options.token {
		s.reject(mut c, 'invalid token')
		return
	}

	spool := ReplicationSpool{
		path: replication_path(s.options.db_file)
	}
	data := spool.read_from(0) or { []u8{} }
	if !replication_boundary(data, request.offset) {
		s.reject(mut c, 'invalid offset ${request.offset}')
		return
	}

	c.write_string('OK ${request.offset}\n') or { return }
	if request.offset < i64(data.len) {
		c.write(data[int(request.offset)..]) or { return }
	}
	s.log('sent ${i64(data.len) - request.offset} bytes')
}

// reject sends an error line to a client, and logs it.
fn (s &ReplicationServer) reject(mut c net.TcpConn, message string) {
	s.log('error: ${message}')
	c.write_string('ERR ${message}\n') or {}
}

fn (s &ReplicationServer) log(message string) {
	if s.options.verbose {
		println(message)
	}
}

// A ReplicationRequest is one request line of a replica: the version of the
// protocol, the token and the offset in the spool to send from.
struct ReplicationRequest {
	version int
	token   string
	offset  i64
}

// parse_replication_request parses a request line (see the protocol at the top
// of this file). It does not put a field in an error, because a client can send
// any bytes.
fn parse_replication_request(line string) !ReplicationRequest {
	fields := line.fields()
	if fields.len != 4 || fields[0] != 'VSQLREPL' {
		return error('expected VSQLREPL <version> <token> <offset>')
	}
	version := strconv.atoi(fields[1]) or { return error('invalid version') }
	offset := strconv.atoi64(fields[3]) or { return error('invalid offset') }
	if offset < 0 {
		return error('invalid offset')
	}

	return ReplicationRequest{
		version: version
		token:   fields[2]
		offset:  offset
	}
}

// read_replication_line reads one request line, without its newline. A
// carriage return before the newline is ignored, because a client can send
// "\r\n". A line that is longer than max is an error, but it is read to its
// newline first, so the client gets the error rather than a reset connection.
fn read_replication_line(mut c net.TcpConn, max int) !string {
	mut line := []u8{}
	mut too_long := false
	for {
		mut b := []u8{len: 1}
		_ := c.read(mut b) or {
			if err is io.Eof {
				return error('the client disconnected')
			}
			return err
		}
		if b[0] == `\n` {
			break
		}
		if too_long {
			continue
		}
		if b[0] != `\r` {
			line << b[0]
		}
		if line.len > max {
			too_long = true
		}
	}

	if too_long {
		return error('the request is too long')
	}

	return line.bytestr()
}

// replication_boundary is true if offset is the start of a record in data, or
// its end. It walks the records from the start, because a record has its
// length at its start, so an offset in the middle of one is not a boundary.
fn replication_boundary(data []u8, offset i64) bool {
	mut at := i64(0)
	for at < offset {
		if i64(data.len) - at < 8 {
			return false
		}
		length := i64(binary.big_endian_u32_at(data, int(at)))
		if length < 4 || at + 4 + length > i64(data.len) {
			return false
		}
		at += 4 + length
	}

	return at == offset
}
