module vsql

import encoding.binary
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

fn replication_record_example() ReplicationRecord {
	return ReplicationRecord{
		position: ReplicationPosition{
			salt:     7
			tail:     42
			checksum: 99
		}
		batch:    ReplicationBatch{
			page_size:    4096
			pages:        {
				2: [u8(1), 2]
				5: [u8(3)]
			}
			header_bytes: []u8{len: 8}
			total_pages:  10
		}
	}
}

// fix_replication_record_checksum makes the checksum of data match its body
// again, after a test changed the body.
fn fix_replication_record_checksum(mut data []u8) {
	binary.big_endian_put_u32_at(mut data, crc32_update(0, data[8..]), 4)
}

fn test_replication_record() {
	record := replication_record_example()
	data := encode_replication_record(record)

	decoded, used := decode_replication_record(data) or { panic('cannot decode the record') }
	assert used == data.len
	assert decoded.position.salt == 7
	assert decoded.position.tail == 42
	assert decoded.position.checksum == 99
	assert decoded.batch.page_size == 4096
	assert decoded.batch.total_pages == 10
	assert decoded.batch.header_bytes.len == 8
	assert decoded.batch.pages.len == 2
	assert decoded.batch.pages[2] == [u8(1), 2]
	assert decoded.batch.pages[5] == [u8(3)]

	// A record after another one only reads its own bytes.
	mut two := data.clone()
	two << data
	_, first_used := decode_replication_record(two) or {
		panic('cannot decode the first record')
	}
	assert first_used == data.len
}

fn test_replication_record_invalid() {
	data := encode_replication_record(replication_record_example())

	// Too short to have a length and a checksum.
	if _, _ := decode_replication_record([]u8{}) {
		assert false, 'decoded an empty record'
	}
	if _, _ := decode_replication_record(data[..4]) {
		assert false, 'decoded a record without a checksum'
	}

	// The length is longer than the data.
	mut bad_length := data.clone()
	binary.big_endian_put_u32_at(mut bad_length, u32(data.len), 0)
	if _, _ := decode_replication_record(bad_length) {
		assert false, 'decoded a record with a bad length'
	}

	// The checksum does not match.
	mut bad_checksum := data.clone()
	bad_checksum[data.len - 1] ^= 0xff
	if _, _ := decode_replication_record(bad_checksum) {
		assert false, 'decoded a record with a bad checksum'
	}

	// The body is too short for the fixed parts.
	body := []u8{len: 4}
	mut short_body := []u8{len: 8 + body.len}
	binary.big_endian_put_u32_at(mut short_body, u32(4 + body.len), 0)
	binary.big_endian_put_u32_at(mut short_body, crc32_update(0, body), 4)
	if _, _ := decode_replication_record(short_body) {
		assert false, 'decoded a record with a short body'
	}

	// The header is longer than the body.
	// The body is: the position and the fixed fields (24), the header (8),
	// the page count (4), and two pages of 4 + 2 and 4 + 1 bytes.
	mut long_header := data.clone()
	binary.big_endian_put_u32_at(mut long_header, u32(1000), 8 + 20)
	fix_replication_record_checksum(mut long_header)
	if _, _ := decode_replication_record(long_header) {
		assert false, 'decoded a record with a long header'
	}

	// The page count needs more pages than the body has.
	mut many_pages := data.clone()
	binary.big_endian_put_u32_at(mut many_pages, u32(100), 8 + 24 + 8)
	fix_replication_record_checksum(mut many_pages)
	if _, _ := decode_replication_record(many_pages) {
		assert false, 'decoded a record with too many pages'
	}

	// The first page is longer than the body has.
	mut long_page := data.clone()
	binary.big_endian_put_u32_at(mut long_page, u32(1000), 8 + 24 + 8 + 4 + 4)
	fix_replication_record_checksum(mut long_page)
	if _, _ := decode_replication_record(long_page) {
		assert false, 'decoded a record with a long page'
	}

	// There are bytes after the last page.
	mut trailing := data.clone()
	trailing << u8(0)
	binary.big_endian_put_u32_at(mut trailing, u32(trailing.len - 4), 0)
	fix_replication_record_checksum(mut trailing)
	if _, _ := decode_replication_record(trailing) {
		assert false, 'decoded a record with trailing bytes'
	}
}

fn test_replication_spool() ! {
	spool := ReplicationSpool{
		path: os.join_path(os.vtmp_dir(), 'vsql_replication_spool_${os.getpid()}.replication')
	}
	defer {
		os.rm(spool.path) or {}
	}
	a := encode_replication_record(replication_record_example())
	second_record := ReplicationRecord{
		position: ReplicationPosition{
			salt:     7
			tail:     43
			checksum: 99
		}
		batch:    replication_record_example().batch
	}
	b := encode_replication_record(second_record)

	spool.append(a)!
	spool.append(b)!
	assert spool.size() == i64(a.len + b.len)

	all := spool.read_from(0)!
	assert all.len == a.len + b.len
	only_second := spool.read_from(a.len)!
	assert only_second.len == b.len
	assert spool.read_from(spool.size())!.len == 0

	record, used := decode_replication_record(only_second) or {
		panic('cannot decode the second record')
	}
	assert used == b.len
	assert record.position.tail == 43

	// The first record is removed, so the spool starts with the second one.
	spool.truncate(a.len)!
	after := spool.read_from(0)!
	assert after.len == b.len
	// Nothing is removed after the end.
	spool.truncate(spool.size())!
	assert spool.size() == i64(b.len)
}

fn test_replication_spool_missing() ! {
	spool := ReplicationSpool{
		path: os.join_path(os.vtmp_dir(), 'vsql_replication_spool_missing_${os.getpid()}.replication')
	}
	os.rm(spool.path) or {}
	assert spool.size() == 0
	assert spool.read_from(0)!.len == 0
	spool.truncate(1000)!
}

// replication_record_frame_size returns the length that the statement of
// record added to the write-ahead log: one frame for each page, and one frame
// for the commit.
fn replication_record_frame_size(record ReplicationRecord) int {
	mut size := wal_frame_header_size + record.batch.header_bytes.len
	for _, page in record.batch.pages {
		size += wal_frame_header_size + page.len
	}

	return size
}

// replication_record_checksums returns the checksum of the log after the
// pages of record (which the record has as its position), and after its commit
// frame (where the next record starts), when the log is at checksum before it.
// It writes the same frames as wal_prepare: the pages in page number order,
// and the commit frame.
fn replication_record_checksums(record ReplicationRecord, checksum u32) (u32, u32) {
	mut page_numbers := record.batch.pages.keys()
	page_numbers.sort()

	mut next := checksum
	for page_number in page_numbers {
		_, frame_checksum := wal_frame(wal_frame_page, page_number, record.batch.pages[page_number],
			next)
		next = frame_checksum
	}
	_, commit_checksum := wal_frame(wal_frame_commit, record.batch.total_pages,
		record.batch.header_bytes, next)

	return next, commit_checksum
}

fn test_replication_spool_at_commit() ! {
	path := os.join_path(os.vtmp_dir(), 'vsql_replication_spool_commit_${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm('${path}.wal') or {}
		os.rm(replication_path(path)) or {}
		os.rm('${path}.session') or {}
		os.rm('${path}.lock') or {}
	}

	mut db := open_database(path, ConnectionOptions{
		...default_connection_options()
		replication_spool: true
	})!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	db.query('INSERT INTO t (x) VALUES (2)')!
	db.query('UPDATE t SET x = x + 10')!
	db.close()

	spool := ReplicationSpool{
		path: replication_path(path)
	}
	data := spool.read_from(0)!
	assert data.len > 0

	// Each record continues the log from the one before it: the first one
	// starts after the log header, and each one adds its frames to the tail
	// and to the checksum.
	mut offset := 0
	mut salt := u32(0)
	mut checksum := u32(0)
	mut tail := wal_header_size
	mut records := 0
	mut last := ReplicationRecord{}
	for offset < data.len {
		record, used := decode_replication_record(data[offset..]) or {
			assert false, 'cannot decode the record at ${offset}'
			return
		}
		offset += used
		if records == 0 {
			salt = record.position.salt
			checksum = salt
		} else {
			assert record.position.salt == salt
		}
		before_commit, after_commit := replication_record_checksums(record, checksum)
		assert record.position.checksum == before_commit
		checksum = after_commit
		tail += replication_record_frame_size(record)
		assert record.position.tail == tail
		last = record
		records++
	}
	assert offset == data.len
	assert records > 0

	// The last record is the state of the database after the last statement,
	// so it is the same as the file.
	file := os.read_bytes(path)!
	assert last.batch.page_size == int(binary.big_endian_u32_at(file, 16))
	assert last.batch.header_bytes == file[..header_size]
	assert last.batch.total_pages == (file.len - header_size) / last.batch.page_size
	for page_number, page in last.batch.pages {
		start := header_size + page_number * last.batch.page_size
		assert page == file[start..start + page.len]
	}
}

fn test_replication_spool_off() ! {
	path := os.join_path(os.vtmp_dir(), 'vsql_replication_spool_off_${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm('${path}.wal') or {}
		os.rm(replication_path(path)) or {}
		os.rm('${path}.session') or {}
		os.rm('${path}.lock') or {}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	db.close()

	assert !os.exists(replication_path(path))
}

fn test_replication_spool_error() ! {
	path := os.join_path(os.vtmp_dir(), 'vsql_replication_spool_error_${os.getpid()}.vsql')
	spool_path := replication_path(path)
	defer {
		os.rmdir_all(spool_path) or {}
		os.rm(path) or {}
		os.rm('${path}.wal') or {}
		os.rm('${path}.session') or {}
		os.rm('${path}.lock') or {}
	}

	// The spool is a directory, so it cannot be written. The statement is
	// committed, so it must succeed, but the connection reports it.
	os.mkdir_all(spool_path)!
	mut db := open_database(path, ConnectionOptions{
		...default_connection_options()
		replication_spool: true
	})!
	db.query('CREATE TABLE t (x INT)')!
	assert db.warnings.len > 0
	db.close()
}
