// VACUUM INTO writes one catalog to a new file (V004-02).
module vsql

import os
import time

// copy_catalog uses the file names and permissions of WRITE_FILE. Without
// ON, it copies the current catalog. The source loses no pages.
fn (run VacuumRun) copy_catalog(mut conn Connection, name string, elapsed_parse time.Duration) !Result {
	catalog_name := if run.stmt.objects.len == 0 {
		conn.current_catalog
	} else {
		conn.resolve_catalog_identifier(run.stmt.objects[0].name)!.catalog_name
	}
	dest := resolve_file(conn, name)!
	dest.must_be_writable()!
	dest.parent_must_exist()!
	if dest.kind != .missing {
		return sqlstate_22023('${dest.name} already exists')
	}
	dest.must_have_no_log()!

	mut catalog := conn.catalog_for(Identifier{ catalog_name: catalog_name })
	scanned, finished := catalog.copy_to(dest, run) or { return io_error(err) }
	target := VacuumTarget{
		catalog:         catalog_name
		file_pages_read: scanned
		shrunk:          finished
		ordered:         finished
	}
	conn.last_vacuum = target.rows(map[string][]string{})
	return new_result_msg('VACUUM ${scanned} 0', elapsed_parse, run.timer.elapsed())
}

// The first connection would replay a log left from a different file.
fn (dest ResolvedFile) must_have_no_log() ! {
	if os.exists(wal_path(dest.path)) {
		return sqlstate_22023('${dest.name} already has a log')
	}
}

// copy_to writes in the same directory as the destination, so a hard link
// can give the complete file its name in one step. Unlike a rename, the
// link fails if somebody created the destination during the copy.
fn (mut catalog CatalogConnection) copy_to(dest ResolvedFile, run VacuumRun) !(int, bool) {
	if run.timed_out() {
		return 0, false
	}
	dir := os.dir(dest.path)
	fault_point('create_file')!
	path, file := os.create_temp_file(dir)!
	defer {
		os.rm(path) or {}
	}
	mut out := VacuumFile{ file: file }
	scanned, finished := catalog.write_copy(mut out, run)!
	if !finished || run.timed_out() || fault_reached('vacuum_timeout') {
		return scanned, false
	}
	// The link protects the name of the database, but not the name
	// of its log. A log could have appeared during the copy.
	dest.must_have_no_log()!
	crash_point()
	os.link(path, dest.path)!
	crash_point()
	// After the link the file is complete and another connection can
	// already have opened it. It cannot be taken back.
	fsync_dir(dir) or {}
	return scanned, true
}

struct VacuumFile {
mut:
	file  os.File
	pages int
}

fn (mut out VacuumFile) append_page(page Page) !int {
	crash_point()
	out.write(page.bytes())!
	number := out.pages
	out.pages++
	return number
}

// A write can succeed for only part of a page or the header. Do not
// give a file with missing bytes its final name.
fn (mut out VacuumFile) write(data []u8) ! {
	size := if fault_reached('vacuum_short_write') { data.len / 2 } else { data.len }
	if out.file.write(data[..size])! != data.len {
		return sqlstate_58030('incomplete write to the copy')
	}
}

// write_copy keeps the source under a read lock until the last page and
// the header come from the same state of the catalog. Readers can continue.
fn (mut catalog CatalogConnection) write_copy(mut out VacuumFile, run VacuumRun) !(int, bool) {
	defer {
		out.file.close()
	}
	out.file.seek(header_size, .start)!
	scanned, finished := catalog.copy_pages(mut out, run)!
	if finished {
		// A seek also flushes the header and can report a write error.
		out.file.seek(0, .end)!
		fsync(out.file, 'the copy', catalog.options.full_fsync)!
	}
	return scanned, finished
}

fn (mut catalog CatalogConnection) copy_pages(mut out VacuumFile, run VacuumRun) !(int, bool) {
	catalog.open_read_connection()!
	defer {
		catalog.release_read_connection()
	}
	mut f := &catalog.storage
	if !f.header.is_writable() || fault_reached('write_version') {
		return sqlstate_25006('database needs file format ${f.header.write_version} to be changed, but this version of vsql only supports up to ${file_format_version}')
	}
	mut iter := PageIterator{
		btree: f.btree
		min:   [u8(0)]
		max:   [u8(255)]
		raw:   true
	}
	root, finished := iter.pack(mut out, VacuumRun{ ...run, active: &f.header.active_transaction_ids })!
	if finished {
		crash_point()
		header := Header{
			...f.header
			root_page:              root
			free_page:              -1
			active_transaction_ids: TransactionIDs{}
		}
		out.file.seek(0, .start)!
		out.write(header.bytes())!
	}
	return iter.pages_read, finished
}

// copy_visible selects committed versions. Only transactions of the source
// need snapshots and older versions. For a large value only
// the reference has an expiry, so check it also for each part of the value.
fn (mut tree Btree) copy_visible(object PageObject, active &TransactionIDs) !bool {
	if !object_is_visible(object.tid, object.xid, 0, active) {
		return false
	}
	if object.key.len == 0 {
		return sqlstate_xx001('empty key')
	}
	if object.key[0] in [`G`, `P`] {
		return false
	}
	if object.key[0] in [`B`, `F`] {
		// A blob key also has a separator and a four-byte part number.
		end := if object.key[0] == `B` { object.key.len - 5 } else { object.key.len }
		if end < 2 {
			return sqlstate_xx001('invalid key of a large value')
		}
		ref := tree.get(object.key[1..end], object.tid)!
		return ref.key[0] !in [`G`, `P`] && object_is_visible(ref.tid, ref.xid, 0, active)
	}
	return true
}
