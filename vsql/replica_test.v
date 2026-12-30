// replica_test.v tests the client that applies the changes of a primary to a
// replica (see replica.v).

module vsql

import os

// replica_test_dir returns a new directory and the database paths of a
// primary and its replica in it. name keeps the tests from sharing a file.
fn replica_test_dir(name string) !(string, string, string) {
	dir := os.join_path(os.vtmp_dir(), 'vsql_replica_${name}_${os.getpid()}')
	os.mkdir_all(dir)!

	return dir, os.join_path(dir, 'primary.vsql'), os.join_path(dir, 'replica.vsql')
}

// replica_test_values returns the values of column X of table t in the
// database at path, in order.
fn replica_test_values(path string) ![]int {
	mut db := open(path)!
	result := db.query('SELECT x FROM t ORDER BY x')!
	mut values := []int{}
	for row in result {
		values << row.get_int('X')!
	}
	db.close()

	return values
}

// start_replica_test_server starts a server that accepts clients in its own
// thread.
fn start_replica_test_server(options ReplicationServerOptions) !&ReplicationServer {
	mut server := new_replication_server(options)
	server.listen()!
	spawn fn (mut server ReplicationServer) {
		server.serve() or {}
	}(mut server)

	return server
}

// A replica applies the records after its offset in order, and a second sync
// continues after them. A new Replica reads the stored offset, and a sync with
// nothing new applies 0 records.
fn test_replica_sync() ! {
	dir, primary, replica := replica_test_dir('sync')!
	defer {
		os.rmdir_all(dir) or {}
	}

	mut db := open(primary)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	db.close()
	// The replica starts as a copy of the database.
	os.write_file_array(replica, os.read_bytes(primary)!)!

	// The changes after that are only in the spool of the primary.
	mut primary_db := open_database(primary, ConnectionOptions{
		...default_connection_options()
		replication_spool: true
	})!
	defer {
		primary_db.close()
	}
	primary_db.query('INSERT INTO t (x) VALUES (2)')!
	primary_db.query('INSERT INTO t (x) VALUES (3)')!

	mut server := start_replica_test_server(ReplicationServerOptions{
		db_file: primary
		token:   'secret'
	})!
	defer {
		server.stop() or {}
	}
	url := '127.0.0.1:${server.port()!}'
	mut r := new_replica(ReplicaOptions{
		path:  replica
		url:   url
		token: 'secret'
	})
	assert r.position()! == 0
	assert r.sync()! == 2
	assert r.position()! > 0
	assert replica_test_values(replica)! == [1, 2, 3]

	// The next changes are after the stored offset.
	primary_db.query('INSERT INTO t (x) VALUES (4)')!
	assert r.sync()! == 1
	assert replica_test_values(replica)! == [1, 2, 3, 4]

	// Nothing new is nothing to apply.
	assert r.sync()! == 0

	// A new Replica continues where the last one stopped.
	primary_db.query('INSERT INTO t (x) VALUES (5)')!
	offset := r.position()!
	mut next := new_replica(ReplicaOptions{
		path:  replica
		url:   url
		token: 'secret'
	})
	assert next.position()! == offset
	assert next.sync()! == 1
	assert replica_test_values(replica)! == [1, 2, 3, 4, 5]
}

// A wrong token is an error from the server, so the replica and its offset do
// not change.
fn test_replica_wrong_token() ! {
	dir, primary, replica := replica_test_dir('wrong_token')!
	defer {
		os.rmdir_all(dir) or {}
	}

	mut db := open(primary)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	db.close()
	os.write_file_array(replica, os.read_bytes(primary)!)!

	mut primary_db := open_database(primary, ConnectionOptions{
		...default_connection_options()
		replication_spool: true
	})!
	defer {
		primary_db.close()
	}
	primary_db.query('INSERT INTO t (x) VALUES (2)')!

	mut server := start_replica_test_server(ReplicationServerOptions{
		db_file: primary
		token:   'secret'
	})!
	defer {
		server.stop() or {}
	}
	mut r := new_replica(ReplicaOptions{
		path:  replica
		url:   '127.0.0.1:${server.port()!}'
		token: 'wrong'
	})
	if _ := r.sync() {
		assert false, 'synced with a wrong token'
	} else {
		assert err.msg() == 'invalid token'
	}
	assert r.position()! == 0
	assert !os.exists(replication_offset_path(replica))
	assert replica_test_values(replica)! == [1]
}

// A record that cannot be decoded is an error. The records before it are
// applied, and the offset is after them, so the next sync continues there.
fn test_replica_bad_record() ! {
	dir, primary, replica := replica_test_dir('bad_record')!
	defer {
		os.rmdir_all(dir) or {}
	}

	mut db := open(primary)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	db.close()
	os.write_file_array(replica, os.read_bytes(primary)!)!

	mut primary_db := open_database(primary, ConnectionOptions{
		...default_connection_options()
		replication_spool: true
	})!
	defer {
		primary_db.close()
	}
	primary_db.query('INSERT INTO t (x) VALUES (2)')!

	spool := ReplicationSpool{
		path: replication_path(primary)
	}
	good := spool.read_from(0)!
	assert good.len > 0
	// Four bytes are not a whole record.
	spool.append([u8(0), 0, 0, 0])!

	mut server := start_replica_test_server(ReplicationServerOptions{
		db_file: primary
		token:   'secret'
	})!
	defer {
		server.stop() or {}
	}
	mut r := new_replica(ReplicaOptions{
		path:  replica
		url:   '127.0.0.1:${server.port()!}'
		token: 'secret'
	})
	if _ := r.sync() {
		assert false, 'applied a bad record'
	} else {
		assert err.msg() == 'invalid replication record at offset ${good.len}'
	}
	assert r.position()! == i64(good.len)
	assert replica_test_values(replica)! == [1, 2]

	// Without the bad record, the offset is at the end of the spool.
	os.write_file_array(spool.path, good)!
	assert r.sync()! == 0
	assert r.position()! == i64(good.len)
}

// The position is 0 before the first sync, and it is read from the offset
// file.
fn test_replica_position() ! {
	dir, _, replica := replica_test_dir('position')!
	defer {
		os.rmdir_all(dir) or {}
	}
	r := new_replica(ReplicaOptions{
		path: replica
	})
	assert r.position()! == 0

	os.write_file(replication_offset_path(replica), '42')!
	assert r.position()! == 42

	os.write_file(replication_offset_path(replica), 'not a number')!
	if _ := r.position() {
		assert false, 'read an invalid offset'
	} else {
		assert err.msg().starts_with('invalid replication offset in ')
	}
}

// The reply line is OK with the offset of the replica, or an error.
fn test_replication_reply() {
	check_replication_reply('OK 0', 0)!

	if _ := check_replication_reply('ERR invalid token', 0) {
		assert false, 'accepted an error reply'
	} else {
		assert err.msg() == 'invalid token'
	}
	if _ := check_replication_reply('HELLO', 0) {
		assert false, 'accepted an unknown reply'
	} else {
		assert err.msg() == 'unexpected reply from the replication server: HELLO'
	}
	if _ := check_replication_reply('OK x', 0) {
		assert false, 'accepted an invalid offset'
	} else {
		assert err.msg() == 'invalid offset in the reply: OK x'
	}
	if _ := check_replication_reply('OK 1', 0) {
		assert false, 'accepted a different offset'
	} else {
		assert err.msg() == 'the replication server sent offset 1, but the replica is at 0'
	}
}
