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
