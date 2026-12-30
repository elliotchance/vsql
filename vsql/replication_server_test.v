// replication_server_test.v tests the replication endpoint that sends the
// spool to replicas (see replication_server.v).

module vsql

import encoding.binary
import io
import net
import os
import time

// replication_server_test_record is one record for the spool of a test.
fn replication_server_test_record(tail int) ReplicationRecord {
	return ReplicationRecord{
		position: ReplicationPosition{
			salt:     7
			tail:     tail
			checksum: 99
		}
		batch:    ReplicationBatch{
			page_size:    4096
			pages:        {
				1: [u8(10), 11]
			}
			header_bytes: []u8{len: 8}
			total_pages:  3
		}
	}
}

// replication_server_test_spool returns an empty spool and the database path of
// one test. name keeps the tests from sharing a file.
fn replication_server_test_spool(name string) (ReplicationSpool, string) {
	path := os.join_path(os.vtmp_dir(), 'vsql_replication_server_${name}_${os.getpid()}.vsql')

	return ReplicationSpool{
		path: replication_path(path)
	}, path
}

// start_replication_test_server starts a server that accepts clients in its own
// thread.
fn start_replication_test_server(options ReplicationServerOptions) !&ReplicationServer {
	mut server := new_replication_server(options)
	server.listen()!
	spawn fn (mut server ReplicationServer) {
		server.serve() or {}
	}(mut server)

	return server
}

// replication_test_exchange sends request, and returns the reply line (without
// its newline) and the bytes after it, until the server closes the connection.
fn replication_test_exchange(port int, request string) !(string, []u8) {
	mut client := net.dial_tcp('127.0.0.1:${port}')!
	defer {
		client.close() or {}
	}
	client.write_string(request)!
	mut all := []u8{}
	mut buf := []u8{len: 4096}
	for {
		n := client.read(mut buf) or {
			if err is io.Eof {
				break
			}
			return err
		}
		all << buf[..n]
	}
	text := all.bytestr()
	newline := text.index('\n') or { return error('the reply has no line') }

	return text[..newline], all[newline + 1..]
}

// A replica reads the spool from its start, or from the start of a later
// record. The server sends the rest of the spool, and closes.
fn test_replication_server_stream() ! {
	spool, path := replication_server_test_spool('stream')
	defer {
		os.rm(spool.path) or {}
	}
	a := encode_replication_record(replication_server_test_record(40))
	b := encode_replication_record(replication_server_test_record(41))
	spool.append(a)!
	spool.append(b)!

	mut server := start_replication_test_server(ReplicationServerOptions{
		db_file: path
		token:   'secret'
		verbose: true
	})!
	defer {
		server.stop() or {}
	}
	assert server.address()! == '127.0.0.1:${server.port()!}'

	reply, data := replication_test_exchange(server.port()!, 'VSQLREPL 1 secret 0\n')!
	assert reply == 'OK 0'
	mut expected := a.clone()
	expected << b
	assert data == expected

	reply2, data2 := replication_test_exchange(server.port()!, 'VSQLREPL 1 secret ${a.len}\n')!
	assert reply2 == 'OK ${a.len}'
	assert data2 == b

	// At the end of the spool, there is nothing to send.
	reply3, data3 := replication_test_exchange(server.port()!, 'VSQLREPL 1 secret ${a.len + b.len}\n')!
	assert reply3 == 'OK ${a.len + b.len}'
	assert data3.len == 0
}

// A wrong token gets an error and none of the spool, which a replica could
// read the whole database from.
fn test_replication_server_token() ! {
	spool, path := replication_server_test_spool('token')
	defer {
		os.rm(spool.path) or {}
	}
	spool.append(encode_replication_record(replication_server_test_record(40)))!

	mut server := start_replication_test_server(ReplicationServerOptions{
		db_file: path
		token:   'secret'
	})!
	defer {
		server.stop() or {}
	}

	reply, data := replication_test_exchange(server.port()!, 'VSQLREPL 1 wrong 0\n')!
	assert reply == 'ERR invalid token'
	assert data.len == 0
}

// The server speaks version 1 of the protocol.
fn test_replication_server_version() ! {
	spool, path := replication_server_test_spool('version')
	defer {
		os.rm(spool.path) or {}
	}
	spool.append(encode_replication_record(replication_server_test_record(40)))!

	mut server := start_replication_test_server(ReplicationServerOptions{
		db_file: path
		token:   'secret'
	})!
	defer {
		server.stop() or {}
	}

	reply, data := replication_test_exchange(server.port()!, 'VSQLREPL 2 secret 0\n')!
	assert reply == 'ERR unsupported version 2'
	assert data.len == 0
}

// An offset must be the start of a record or the end of the spool.
fn test_replication_server_offset() ! {
	spool, path := replication_server_test_spool('offset')
	defer {
		os.rm(spool.path) or {}
	}
	a := encode_replication_record(replication_server_test_record(40))
	b := encode_replication_record(replication_server_test_record(41))
	spool.append(a)!
	spool.append(b)!

	mut server := start_replication_test_server(ReplicationServerOptions{
		db_file: path
		token:   'secret'
	})!
	defer {
		server.stop() or {}
	}
	port := server.port()!

	// In the middle of the first record.
	reply, data := replication_test_exchange(port, 'VSQLREPL 1 secret ${a.len - 1}\n')!
	assert reply == 'ERR invalid offset ${a.len - 1}'
	assert data.len == 0

	// Past the end of the spool.
	reply2, _ := replication_test_exchange(port, 'VSQLREPL 1 secret ${a.len + b.len + 1}\n')!
	assert reply2 == 'ERR invalid offset ${a.len + b.len + 1}'

	// A negative offset is not a position in the spool.
	reply3, _ := replication_test_exchange(port, 'VSQLREPL 1 secret -1\n')!
	assert reply3 == 'ERR invalid offset'
}

// A request has four fields, and a line can end with "\r\n".
fn test_replication_server_request() ! {
	spool, path := replication_server_test_spool('request')
	defer {
		os.rm(spool.path) or {}
	}
	spool.append(encode_replication_record(replication_server_test_record(40)))!

	mut server := start_replication_test_server(ReplicationServerOptions{
		db_file: path
		token:   'secret'
	})!
	defer {
		server.stop() or {}
	}
	port := server.port()!

	reply, _ := replication_test_exchange(port, 'HELLO\n')!
	assert reply == 'ERR expected VSQLREPL <version> <token> <offset>'
	reply2, _ := replication_test_exchange(port, 'VSQLREPL 1 secret\n')!
	assert reply2 == 'ERR expected VSQLREPL <version> <token> <offset>'
	reply3, _ := replication_test_exchange(port, 'VSQLREPL x secret 0\n')!
	assert reply3 == 'ERR invalid version'
	reply4, _ := replication_test_exchange(port, 'VSQLREPL 1 secret x\n')!
	assert reply4 == 'ERR invalid offset'

	// The carriage return of a Windows line ending is ignored.
	reply5, data5 := replication_test_exchange(port, 'VSQLREPL 1 secret 0\r\n')!
	assert reply5 == 'OK 0'
	assert data5.len > 0

	// A line that is too long is read to its end, and then it is an error.
	reply6, _ := replication_test_exchange(port, 'VSQLREPL 1 secret 0 ${'a'.repeat(2000)}\n')!
	assert reply6 == 'ERR the request is too long'
}

// A spool that does not exist is empty, so only offset 0 is valid.
fn test_replication_server_missing_spool() ! {
	_, path := replication_server_test_spool('missing')
	defer {
		os.rm(path) or {}
	}
	mut server := start_replication_test_server(ReplicationServerOptions{
		db_file: path
		token:   'secret'
	})!
	defer {
		server.stop() or {}
	}
	port := server.port()!

	reply, data := replication_test_exchange(port, 'VSQLREPL 1 secret 0\n')!
	assert reply == 'OK 0'
	assert data.len == 0
	reply2, _ := replication_test_exchange(port, 'VSQLREPL 1 secret 1\n')!
	assert reply2 == 'ERR invalid offset 1'
}

// A client that disconnects before its request does not stop the server.
fn test_replication_server_disconnect() ! {
	spool, path := replication_server_test_spool('disconnect')
	defer {
		os.rm(spool.path) or {}
	}
	mut server := start_replication_test_server(ReplicationServerOptions{
		db_file: path
		token:   'secret'
	})!
	defer {
		server.stop() or {}
	}

	mut client := net.dial_tcp('127.0.0.1:${server.port()!}')!
	client.close()!
	// The server handles the client in its own thread.
	time.sleep(50 * time.millisecond)
}

// replication_boundary walks records from the start, so an offset in the middle
// of one, or in a record that is not whole, is not a boundary.
fn test_replication_boundary() {
	data := encode_replication_record(replication_server_test_record(40))
	assert replication_boundary(data, 0)
	assert replication_boundary(data, data.len)
	assert !replication_boundary(data, 1)
	assert !replication_boundary(data, data.len + 1)

	// A record with a length that is too small for a checksum.
	mut short := data.clone()
	binary.big_endian_put_u32_at(mut short, u32(0), 0)
	assert !replication_boundary(short, short.len)

	// A record with a length that is longer than the data.
	mut long := data.clone()
	binary.big_endian_put_u32_at(mut long, u32(1000), 0)
	assert !replication_boundary(long, long.len)

	// Not even a length.
	assert !replication_boundary([]u8{len: 4}, 4)
}

// The address and port are known only after listen, and a server that stops
// before it serves does not serve.
fn test_replication_server_listen() ! {
	mut server := new_replication_server(ReplicationServerOptions{
		db_file: 'test.vsql'
		token:   'secret'
	})
	if _ := server.address() {
		assert false, 'has an address before listening'
	} else {
		assert err.msg() == 'replication server is not listening'
	}
	if _ := server.port() {
		assert false, 'has a port before listening'
	} else {
		assert err.msg() == 'replication server is not listening'
	}
	if _ := server.serve() {
		assert false, 'served before listening'
	} else {
		assert err.msg() == 'replication server is not listening'
	}
	// stop before listen does nothing.
	server.stop()!

	// 192.0.2.1 is only for documentation, so it cannot be a local address.
	mut remote := new_replication_server(ReplicationServerOptions{
		db_file: 'test.vsql'
		token:   'secret'
		host:    '192.0.2.1'
	})
	if _ := remote.listen() {
		assert false, 'listened on an address that is not local'
	} else {
		assert err.msg().starts_with('cannot listen on 192.0.2.1:0: ')
	}

	// An IPv6 address does not need brackets.
	mut ip6 := new_replication_server(ReplicationServerOptions{
		db_file: 'test.vsql'
		token:   'secret'
		host:    '::1'
	})
	ip6.listen()!
	assert ip6.address()!.starts_with('[::1]:')
	assert ip6.port()! > 0
	ip6.stop()!

	// A stopped server does not serve, and stopping it again does nothing.
	server.listen()!
	server.stop()!
	server.stop()!
	server.serve()!
}
