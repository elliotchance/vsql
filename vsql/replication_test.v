module vsql

import os

fn test_replication_batch() ! {
	path := os.join_path(os.vtmp_dir(), 'vsql_replication_batch_${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm('${path}.wal') or {}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!

	batch := replication_batch(path) or { panic('the log has no committed statements') }
	assert batch.page_size > 0
	assert batch.total_pages > 0
	assert batch.pages.len > 0
	assert batch.header_bytes.len == 4096

	db.close()
}

fn test_replication_batch_none() {
	path := os.join_path(os.vtmp_dir(), 'vsql_replication_batch_no_such_file_${os.getpid()}.vsql')
	assert replication_batch(path) == none
}

fn test_apply_replication_batch() ! {
	dir := os.join_path(os.vtmp_dir(), 'vsql_apply_replication_${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	primary := os.join_path(dir, 'primary.vsql')
	replica := os.join_path(dir, 'replica.vsql')

	// The replica starts as a copy of the database with no log.
	mut db := open(primary)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	db.close()
	os.write_file_array(replica, os.read_bytes(primary)!)!

	// The changes after that are only in the log of the primary.
	mut primary_db := open(primary)!
	primary_db.query('INSERT INTO t (x) VALUES (2)')!
	batch := replication_batch(primary) or { panic('the log has no committed statements') }
	primary_db.close()

	apply_replication_batch(replica, batch)!

	mut replica_db := open(replica)!
	result := replica_db.query('SELECT x FROM t ORDER BY x')!
	mut values := []int{}
	for row in result {
		values << row.get_int('X')!
	}
	assert values == [1, 2]
	replica_db.close()
}

fn test_apply_replication_batch_in_use() ! {
	path := os.join_path(os.vtmp_dir(), 'vsql_apply_replication_in_use_${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm('${path}.wal') or {}
		os.rm('${path}.session') or {}
		os.rm('${path}.lock') or {}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	batch := replication_batch(path) or { panic('the log has no committed statements') }

	apply_replication_batch(path, batch) or {
		assert err.msg().contains('in use')
		db.close()
		return
	}
	db.close()
	assert false, 'the database was not in use'
}

fn test_apply_replication_batch_page_size() ! {
	dir := os.join_path(os.vtmp_dir(), 'vsql_apply_replication_page_size_${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	source := os.join_path(dir, 'source.vsql')
	target := os.join_path(dir, 'target.vsql')

	mut db := open(source)!
	db.query('CREATE TABLE t (x INT)')!
	batch := replication_batch(source) or { panic('the log has no committed statements') }
	db.close()

	mut other := open_database(target, ConnectionOptions{
		...default_connection_options()
		page_size: 512
	})!
	other.close()

	apply_replication_batch(target, batch) or {
		assert err.msg().contains('page size')
		return
	}
	assert false, 'the page size did not fail'
}
