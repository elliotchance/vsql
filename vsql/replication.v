// replication.v has the primitives that copy the changes of a database to
// another one (a replica).
//
// The write-ahead log already has the changes of each committed statement as
// page images with checksums (see wal.v), so a replica has the same database
// after it applies the same pages in the same order. The replica never writes
// to the database itself, so the primary is the only writer.
//
// This is the first step: reading the committed changes of a database file.
// Applying them to a replica needs the locks of the file (see isolation.v), so
// it is added with the Connection API that takes them.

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
