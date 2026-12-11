// replication.v has the primitives that copy the changes of a database to
// another one (a replica).
//
// The write-ahead log already has the changes of each committed statement as
// page images with checksums (see wal.v), so a replica has the same database
// after it applies the same pages in the same order. The replica never writes
// to the database itself, so the primary is the only writer.
//
// replication_batch reads the committed changes of a database file, and
// apply_replication_batch applies them to a replica while no connection to it
// is open. apply_replication_batch_online applies them while other connections
// read the replica, with the locks of the file (see isolation.v) and a
// Connection API.

module vsql

import encoding.binary
import os
import time

// A ReplicationBatch is the committed changes in the write-ahead log of a
// database, as read by replication_batch. It is the state of the database after
// the last committed statement in the log, so applying it again does nothing.
struct ReplicationBatch {
	// page_size is the page size of the database.
	page_size int
	// pages are the page images, by page number.
	pages map[int][]u8
	// header_bytes is the header of the database after the last statement.
	header_bytes []u8
	// total_pages is the number of pages of the database after the last
	// statement.
	total_pages int
}

// replication_batch reads the committed statements of the write-ahead log of
// the database file at path. It returns none if there is no log, or it has no
// committed statements.
//
// Reading does not need a lock: frames are only added to the end of the log,
// and a frame that is not complete is ignored (see wal_read). A log that is
// replaced while it is read has frames that fail their checksum, so they are
// ignored too.
fn replication_batch(path string) ?ReplicationBatch {
	data := os.read_bytes(wal_path(path)) or { return none }
	commit := wal_read(data) or { return none }

	return ReplicationBatch{
		page_size:    commit.page_size
		pages:        commit.pages
		header_bytes: commit.header_bytes
		total_pages:  commit.total_pages
	}
}

// apply_replication_batch applies the batch to the database file at path, so
// that it has the same pages and header as the primary after the batch.
//
// No connection to the file may be open: it gets an exclusive lock on the
// session file, which every connection holds while it is open (see
// SessionLock). Thus a replica syncs while the application does not use it,
// like an embedded replica of libSQL.
//
// The batch is written through the write-ahead log of the replica (see
// wal_prepare), so a crash while it is applied leaves the replica as it was,
// or with the whole batch.
fn apply_replication_batch(path string, batch ReplicationBatch) ! {
	mut session := session_lock(session_path(path))!
	defer {
		session.close()
	}
	if !session.try_exclusive()! {
		return error('the database at ${path} is in use by another connection')
	}

	mut file := os.open_file(path, 'rb+')!
	defer {
		file.close()
	}
	header := read_header(mut file)!
	if header.page_size != batch.page_size {
		return sqlstate_58030('the database at ${path} has a page size of ${header.page_size}, but the batch has ${batch.page_size}')
	}

	mut log := WalLog{
		path: wal_path(path)
	}
	defer {
		if log.file.is_opened {
			log.file.close()
		}
	}
	log.sync()
	wal_recover(mut file, path, mut log)!

	// The batch is one statement, so it is added to the log like one (see
	// wal_prepare).
	write_replication_batch(mut file, path, mut log, batch)!
}

// write_replication_batch adds the batch to the write-ahead log of the
// database file, and commits it, like a statement (see wal_prepare). It
// returns the statement that it wrote, which has its position in the log.
//
// Call it only while the database file has an exclusive lock, and after
// wal_recover.
fn write_replication_batch(mut file os.File, path string, mut log WalLog, batch ReplicationBatch) !WalPrepared {
	mut prepared := WalPrepared{
		log_path:     log.path
		page_size:    batch.page_size
		header_bytes: batch.header_bytes
		total_pages:  batch.total_pages
	}
	mut page_numbers := batch.pages.keys()
	page_numbers.sort()
	prepared.size = wal_frame_header_size + prepared.header_bytes.len
	for page_number in page_numbers {
		prepared.pages[page_number] = batch.pages[page_number]
		prepared.size += wal_frame_header_size + prepared.pages[page_number].len
	}

	is_new := !log.file.is_opened
	if is_new {
		log.create()!
	}
	prepared.log = log.file
	wal_write_pages(mut file, path, is_new, page_numbers, mut prepared, mut log)!
	prepared.sync = true
	wal_finish(mut file, path, mut prepared)!
	log.finished(prepared)

	return prepared
}

// apply_replication_batch_online applies the batch to the current catalog of
// conn, while other connections read it (see docs/replication.rst).
//
// The catalog must be a replica (ConnectionOptions.replica), and conn must not
// be in an SQL-transaction. The apply takes the locks of a statement for its
// duration: the mutex of the file, an exclusive lock on the database file (so
// readers, which take a shared lock, wait), and the isolation lock (so it does
// not commit while a SERIALIZABLE transaction runs, see isolation.v).
//
// The batch is written through the write-ahead log, like
// apply_replication_batch. Then the apply refreshes the header and the schema
// in memory of conn. Other connections read them again at their next statement,
// because the position of the log changed (and the schema version).
//
// The header of the batch can have the active transactions of the primary.
// They are not transactions of this process, and the apply must not roll them
// back (see docs/replication.rst).
pub fn apply_replication_batch_online(mut conn Connection, batch ReplicationBatch) ! {
	mut catalog := conn.catalogs[conn.current_catalog] or {
		return sqlstate_3d000(conn.current_catalog)
	}
	if catalog.path == ':memory:' {
		return sqlstate_0a000('an online replica must be a database file')
	}
	if !catalog.options.replica {
		return sqlstate_25006('the catalog ${conn.current_catalog} is not a replica')
	}
	// The apply changes the file and the header and schema in memory of this
	// connection. A transaction of the connection can have a header or a
	// snapshot that the batch changes.
	if conn.in_transaction() || conn.direct_query_transaction {
		return sqlstate_25001()
	}

	// The isolation lock comes before the lock of the file, like a
	// SERIALIZABLE transaction (see isolation.v). It keeps a SERIALIZABLE
	// transaction from running while the batch commits.
	timeout := catalog.options.lock_timeout
	catalog.storage.isolation.acquire_cancelable(.exclusive, timeout, if timeout > 0 {
		'timed out after ${timeout} waiting for another connection to finish its transaction'
	} else {
		'another connection has a transaction that must finish first'
	}, catalog.cancel_state)!
	defer {
		catalog.storage.isolation.release()
	}

	catalog.lock_mutex()
	defer {
		catalog.options.mutex.unlock()
	}

	catalog.lock_file(true)!
	defer {
		catalog.unlock_file(true)
	}

	// The log can have a committed statement from a process that stopped
	// before it copied it into the file. A recovery only copies the log into
	// the file: it does not roll back a transaction.
	wal_recover(mut catalog.storage.file, catalog.path, mut catalog.storage.log)!

	header := read_header(mut catalog.storage.file)!
	if header.page_size != batch.page_size {
		return sqlstate_58030('the database at ${catalog.path} has a page size of ${header.page_size}, but the batch has ${batch.page_size}')
	}
	// The apply reads the header that it writes, to refresh the connection. A
	// batch that it cannot read must not be written.
	new_header := new_header_from_bytes(batch.header_bytes) or { return err }
	if new_header.page_size != header.page_size {
		return sqlstate_58030('the batch has a header with a page size of ${new_header.page_size}, but the database at ${catalog.path} has ${header.page_size}')
	}

	prepared := write_replication_batch(mut catalog.storage.file, catalog.path, mut catalog.storage.log,
		batch)!

	catalog.storage.refresh_after_replication(catalog.catalog_name, WalPosition{
		salt: prepared.salt
		tail: prepared.tail + prepared.size
	})!
}

// refresh_after_replication replaces the pages and the header in memory after
// an apply wrote a batch to the file, and loads the schema again if it changed.
// position is the end of the log after the batch (see WalPosition). The apply
// holds the exclusive lock of the file.
fn (mut f Storage) refresh_after_replication(catalog_name string, position WalPosition) ! {
	start := time.sys_mono_now()
	mut header := read_header(mut f.file)!
	f.io_ns += io_ns_since(start)

	schema_changed := header.schema_version != f.header.schema_version || f.header.page_size == 0

	// The batch changed pages in the file, so the cached pages are not valid.
	// A new pager reads them again. The position of the log says that it is
	// current, so the next statement does not make another one (see open).
	f.pager_wal = position
	f.pager_header = []u8{}
	f.file_pager = new_file_pager(mut f.file, header.page_size, header.root_page, f.cache_size)!
	f.file_pager.free = header.free_page
	f.btree = new_btree(f.file_pager, header.page_size)
	f.btree.undo = f.undo
	old_header := f.header
	f.header = header

	if schema_changed {
		// A replica is a reader: loading the schema must not change the
		// header.
		f.read_only = true
		f.load_schema(catalog_name) or {
			// The schema in memory is possibly only part of the new one. The
			// next statement loads it again, because the header differs.
			f.header = old_header
			return err
		}
	}
}

// A ReplicationPosition is where a replica is in the changes of its primary:
// the salt of the log, and the tail and checksum of the last statement that it
// applied.
struct ReplicationPosition {
	salt     u32
	tail     int
	checksum u32
}

// A ReplicationRecord is one committed statement in the spool of a primary
// (see docs/replication.rst).
struct ReplicationRecord {
	position ReplicationPosition
	batch    ReplicationBatch
}

// replication_record_min_length is the length of a record without its header
// and pages: the position, page size, total pages, header length and page
// count.
const replication_record_min_length = 12 + 4 + 4 + 4 + 4

// encode_replication_record returns the bytes of record in the spool format
// (see docs/replication.rst).
fn encode_replication_record(record ReplicationRecord) []u8 {
	mut page_numbers := record.batch.pages.keys()
	page_numbers.sort()

	mut body_size := replication_record_min_length + record.batch.header_bytes.len
	for page_number in page_numbers {
		body_size += 4 + 4 + record.batch.pages[page_number].len
	}
	mut body := []u8{len: body_size}
	binary.big_endian_put_u32_at(mut body, record.position.salt, 0)
	binary.big_endian_put_u32_at(mut body, u32(record.position.tail), 4)
	binary.big_endian_put_u32_at(mut body, record.position.checksum, 8)
	binary.big_endian_put_u32_at(mut body, u32(record.batch.page_size), 12)
	binary.big_endian_put_u32_at(mut body, u32(record.batch.total_pages), 16)
	binary.big_endian_put_u32_at(mut body, u32(record.batch.header_bytes.len), 20)
	mut offset := 24
	for i, b in record.batch.header_bytes {
		body[offset + i] = b
	}
	offset += record.batch.header_bytes.len
	binary.big_endian_put_u32_at(mut body, u32(page_numbers.len), offset)
	offset += 4
	for page_number in page_numbers {
		page := record.batch.pages[page_number]
		binary.big_endian_put_u32_at(mut body, u32(page_number), offset)
		binary.big_endian_put_u32_at(mut body, u32(page.len), offset + 4)
		offset += 8
		for i, b in page {
			body[offset + i] = b
		}
		offset += page.len
	}

	mut data := []u8{len: 8 + body.len}
	binary.big_endian_put_u32_at(mut data, u32(4 + body.len), 0)
	binary.big_endian_put_u32_at(mut data, crc32_update(0, body), 4)
	for i, b in body {
		data[8 + i] = b
	}

	return data
}

// decode_replication_record reads one record from the start of data, and
// returns it with the number of bytes that it used. It returns none if data
// does not start with a whole record that has its checksum.
fn decode_replication_record(data []u8) ?(ReplicationRecord, int) {
	if data.len < 8 {
		return none
	}
	length := int(binary.big_endian_u32_at(data, 0))
	if length < 4 || 4 + length > data.len {
		return none
	}
	body := data[8..4 + length]
	if crc32_update(0, body) != binary.big_endian_u32_at(data, 4) {
		return none
	}
	if body.len < replication_record_min_length {
		return none
	}

	position := ReplicationPosition{
		salt:     binary.big_endian_u32_at(body, 0)
		tail:     int(binary.big_endian_u32_at(body, 4))
		checksum: binary.big_endian_u32_at(body, 8)
	}
	page_size := int(binary.big_endian_u32_at(body, 12))
	total_pages := int(binary.big_endian_u32_at(body, 16))
	header_length := int(binary.big_endian_u32_at(body, 20))
	mut offset := 24
	if header_length > body.len - offset {
		return none
	}
	header_bytes := body[offset..offset + header_length].clone()
	offset += header_length
	if body.len - offset < 4 {
		return none
	}
	page_count := int(binary.big_endian_u32_at(body, offset))
	offset += 4
	mut pages := map[int][]u8{}
	for _ in 0 .. page_count {
		if body.len - offset < 8 {
			return none
		}
		page_number := int(binary.big_endian_u32_at(body, offset))
		page_length := int(binary.big_endian_u32_at(body, offset + 4))
		offset += 8
		if page_length > body.len - offset {
			return none
		}
		pages[page_number] = body[offset..offset + page_length].clone()
		offset += page_length
	}
	if offset != body.len {
		return none
	}

	return ReplicationRecord{
		position: position
		batch:    ReplicationBatch{
			page_size:    page_size
			pages:        pages
			header_bytes: header_bytes
			total_pages:  total_pages
		}
	}, 4 + length
}

// replication_path returns the name of the replication spool of the database
// file at path (see docs/replication.rst).
fn replication_path(path string) string {
	return '${path}.replication'
}

// A ReplicationSpool is the file of replication records of a primary (see
// docs/replication.rst). It is append-only while replicas read it, and a
// replica reads it from the offset that it stored.
struct ReplicationSpool {
	path string
}

// append adds whole records to the spool.
fn (s ReplicationSpool) append(data []u8) ! {
	mut file := os.open_append(s.path)!
	defer {
		file.close()
	}
	file.write(data)!
	file.flush()
}

// size returns the length of the spool, or 0 if it does not exist.
fn (s ReplicationSpool) size() i64 {
	stat := os.stat(s.path) or { return 0 }

	return stat.size
}

// read_from returns the bytes of the spool from offset to its end, or an empty
// array if the spool does not exist or offset is at its end. It is a prefix of
// whole records, unless a record is being appended. A record at the end that
// is not whole is ignored by decode_replication_record.
fn (s ReplicationSpool) read_from(offset i64) ![]u8 {
	data := os.read_bytes(s.path) or { return []u8{} }
	if offset >= data.len {
		return []u8{}
	}

	return data[int(offset)..]
}

// truncate removes the bytes before offset, to keep the spool from growing
// without bound. Call it while no replica reads the spool and the primary does
// not append to it, because it rewrites the file.
fn (s ReplicationSpool) truncate(offset i64) ! {
	data := os.read_bytes(s.path) or { return }
	if offset >= data.len {
		return
	}
	os.write_file_array(s.path, data[int(offset)..])!
}
