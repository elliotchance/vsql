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
// is open. A later step is to sync a replica while the application uses it,
// with the locks of the file (see isolation.v) and a Connection API.

module vsql

import os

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
}
