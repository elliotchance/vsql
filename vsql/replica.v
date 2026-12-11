// replica.v has the client that applies the changes of a primary to a replica
// (see docs/replication.rst).
//
// A Replica remembers the offset in the spool of the primary that it applied
// last in a file next to its database, so a new Replica continues where the
// last one stopped. The server and the protocol are in replication_server.v.

module vsql

import net
import os
import strconv

// ReplicaOptions are the options for new_replica.
pub struct ReplicaOptions {
pub:
	// path is the database file of the replica.
	path string
	// url is the host:port of the replication server of the primary.
	url string
	// token is the secret that the replication server requires.
	token string
}

// A Replica applies the changes of a primary to its database file. No
// connection to the database may be open while it syncs (see
// apply_replication_batch).
pub struct Replica {
pub:
	path  string
	url   string
	token string
}

// new_replica creates a replica. Call sync() to apply the changes.
pub fn new_replica(options ReplicaOptions) &Replica {
	return &Replica{
		path:  options.path
		url:   options.url
		token: options.token
	}
}

// replication_offset_path returns the file that has the offset in the spool
// that a replica applied last.
fn replication_offset_path(path string) string {
	return '${path}.replication-offset'
}

// position returns the offset in the spool of the primary that the replica
// applied last. It is 0 if the replica did not sync yet.
pub fn (r &Replica) position() !i64 {
	offset_path := replication_offset_path(r.path)
	if !os.exists(offset_path) {
		return 0
	}
	text := os.read_file(offset_path)!
	return strconv.atoi64(text.trim_space()) or {
		return error('invalid replication offset in ${offset_path}: ${text}')
	}
}

// set_position stores the offset for the next sync. sync() calls it after each
// record is applied, so a crash applies at most one record again, which does
// nothing (see apply_replication_batch).
fn (r &Replica) set_position(offset i64) ! {
	os.write_file(replication_offset_path(r.path), '${offset}')!
}

// sync connects to the replication server, applies the records after the
// stored position in order, and returns how many it applied.
//
// The position is stored after each record, so an error keeps the records
// that it applied before it, and the next sync continues after them. A record
// that cannot be decoded is an error, and the position stays at its start.
pub fn (r &Replica) sync() !int {
	offset := r.position()!
	mut conn := net.dial_tcp(r.url)!
	defer {
		conn.close() or {}
	}
	conn.write_string('VSQLREPL ${replication_protocol_version} ${r.token} ${offset}\n')!
	line := read_replication_line(mut conn, replication_request_max_length)!
	check_replication_reply(line, offset)!
	data := read_replication_data(mut conn)

	mut at := 0
	mut applied := 0
	for at < data.len {
		record, used := decode_replication_record(data[at..]) or {
			return error('invalid replication record at offset ${offset + i64(at)}')
		}
		apply_replication_batch(r.path, record.batch)!
		at += used
		r.set_position(offset + i64(at))!
		applied++
	}

	return applied
}

// check_replication_reply checks the first line of the reply of the server
// (see the protocol in replication_server.v), and the offset that it
// confirms.
fn check_replication_reply(line string, offset i64) ! {
	if line.starts_with('ERR ') {
		return error(line[4..])
	}
	if !line.starts_with('OK ') {
		return error('unexpected reply from the replication server: ${line}')
	}
	server_offset := strconv.atoi64(line[3..]) or {
		return error('invalid offset in the reply: ${line}')
	}
	if server_offset != offset {
		return error('the replication server sent offset ${server_offset}, but the replica is at ${offset}')
	}
}

// read_replication_data reads the records after the reply line, until the
// server closes the connection. A read error ends the data like the end of the
// connection: a record that is not whole is an error in sync(), and the
// records before it are whole.
fn read_replication_data(mut c net.TcpConn) []u8 {
	mut data := []u8{}
	mut buf := []u8{len: 64 * 1024}
	for {
		n := c.read(mut buf) or { break }
		data << buf[..n]
	}

	return data
}
