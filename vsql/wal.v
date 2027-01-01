// wal.v contains the write-ahead log, which makes each statement that changes
// a database file atomic and durable. See "Write-Ahead Log" in the "File
// Format" docs.

module vsql

import encoding.binary
import io
import os
import rand
import time

const wal_magic = 'vsqlwal\n'.bytes()

// wal_version is the version of the layout of the log file. It is not
// file_format_version, because vsql needs the log only until it syncs the
// statements of the log in the database file.
const wal_version = u16(2)

const wal_header_size = 32

const wal_frame_header_size = 16

// wal_state_offset, wal_tail_offset and wal_tail_checksum_offset are the
// positions in the log header that change when vsql adds a statement. Thus the
// checksum of the header does not include them.
const wal_state_offset = 10

const wal_tail_offset = 20

const wal_tail_checksum_offset = 24

// wal_max_size is the size at which a log starts again. After a power failure,
// vsql must copy all of the log, so the log must not be too large. One
// statement can be larger.
//
// When the log starts again, vsql syncs the database file and the new log.
// After that, a statement in an explicit transaction skips the sync only if
// vsql synced the frames of its pages in the new log (see
// WalLog.can_skip_sync). Thus vsql syncs a larger log less frequently, but the
// log uses more space. The log does not become smaller when it starts again,
// but the last connection to close removes it (see
// CatalogConnection.remove_log).
const wal_max_size = 16 * 1024 * 1024

const wal_state_committed = u8(0)

const wal_state_checkpointed = u8(1)

const wal_frame_page = u8(1)

const wal_frame_commit = u8(2)

fn wal_path(path string) string {
	return '${path}.wal'
}

// WalLog is the log of a database file. After the log exists, it stays open
// between statements (like Storage.file).
struct WalLog {
	path string
	// full_fsync is ConnectionOptions.full_fsync.
	full_fsync bool
mut:
	file     os.File
	identity FileIdentity
	// The remaining fields are the data that this connection has about the
	// frames in the log. They tell if a statement in an explicit transaction
	// can skip the sync of the log (see can_skip_sync). The data is for the log
	// with salt, while its tail is at tail or after it. (A different connection
	// starts a new log with a new salt and a smaller tail.) If known is false,
	// vsql does not use the data.
	known bool
	salt  u32
	tail  int
	// synced_pages are the pages that this connection wrote frames for, and then
	// synced. synced_total_pages is the number of pages at the last sync.
	// unsynced_pages are the pages that it wrote after the last sync. The next
	// statement that syncs the log also syncs them.
	synced_pages       map[int]bool
	unsynced_pages     map[int]bool
	synced_total_pages int
	// io_ns is the time that vsql waited for the log and the database file, in
	// nanoseconds, while it read or changed the log (see Connection.io_wait_ns).
	io_ns u64
}

// sync opens the log again if the open log is not the file at path. Call it
// each time vsql locks the database file. While the file was not locked, a
// different connection possibly created the log, or a different process
// replaced or deleted it. The log is unbuffered, so vsql does not use data
// that it read before the lock.
fn (mut l WalLog) sync() {
	identity := path_file_identity(l.path) or {
		l.file.close()
		return
	}
	if l.file.is_opened && identity == l.identity {
		return
	}

	l.file.close()
	l.known = false
	// Windows needs the "b". Without it, Windows opens the file in text mode.
	l.file = os.open_file(l.path, 'rb+') or { return }
	l.opened()
}

// create starts a new log. The log must not exist. vsql also opens the log to
// read it, because it stays open for the statements after this statement.
fn (mut l WalLog) create() ! {
	l.known = false
	l.file = os.open_file(l.path, 'wb+')!
	l.opened()
}

// A WalPosition is the position of the end of the log (see WalLog.position).
struct WalPosition {
	salt u32
	tail int
}

// position returns the position of the end of the log. It is none if there is
// no log, or if the log is not valid (then the next statement starts a new
// log).
fn (mut l WalLog) position(page_size int) ?WalPosition {
	if !l.file.is_opened {
		return none
	}
	start := time.sys_mono_now()
	salt, tail, _ := wal_tail(mut l.file, page_size)
	l.io_ns += io_ns_since(start)
	if tail <= 0 {
		return none
	}

	return WalPosition{salt, tail}
}

// can_skip_sync returns true if the statement can commit without a sync of the
// log. Only a statement in an explicit transaction can do this (see
// wal_prepare).
//
// vsql copies the pages of the statement into the database file immediately.
// If the power fails, some of these pages can be on the disk when the log is
// not. This is safe only if wal_replay puts back each page that changed after
// the last sync of the database file. (wal_replay copies the statements until
// the last synced statement, and truncates the file to its number of pages.)
//
// Thus, for each page, one of these conditions must be true:
//
// - The log already has a synced frame for the page.
// - The page number is equal to or more than the number of pages at the last
//   sync. The file never becomes smaller, so this is a new page.
fn (l WalLog) can_skip_sync(prepared &WalPrepared) bool {
	if !l.knows(prepared) {
		return false
	}

	for page_number, _ in prepared.pages {
		if page_number < l.synced_total_pages && page_number !in l.synced_pages {
			return false
		}
	}

	return true
}

// knows returns true if the data that this connection has about the log is
// for the log of the statement.
fn (l WalLog) knows(prepared &WalPrepared) bool {
	return l.known && !prepared.new_log && prepared.salt == l.salt && prepared.tail >= l.tail
}

// finished records a statement that wal_finish added to the log.
fn (mut l WalLog) finished(prepared &WalPrepared) {
	if !l.knows(prepared) {
		l.known = false
		l.synced_pages.clear()
		l.unsynced_pages.clear()
		l.synced_total_pages = 0
	}

	for page_number, _ in prepared.pages {
		l.unsynced_pages[page_number] = true
	}
	if prepared.sync {
		// A sync of the log also syncs the frames before this statement.
		for page_number, _ in l.unsynced_pages {
			l.synced_pages[page_number] = true
		}
		l.unsynced_pages.clear()
		l.synced_total_pages = prepared.total_pages
		l.known = true
	}

	l.salt = prepared.salt
	l.tail = prepared.next_tail()
}

fn (mut l WalLog) opened() {
	l.file.set_unbuffered()
	l.identity = open_file_identity(l.file)
}

// WalPrepared is a statement that vsql added to the log, without the commit
// frame (see wal_prepare).
struct WalPrepared {
mut:
	// log is a copy of WalLog.file, which stays open.
	log          os.File
	log_path     string
	salt         u32
	tail         int
	size         i64
	checksum     u32
	page_size    int
	pages        map[int][]u8
	header_bytes []u8
	total_pages  int
	full_fsync   bool
	// new_log is true if the statement started a new log.
	new_log bool
	// streamed is true if the new pages are only in the log (VACUUM FULL).
	// frame is the buffer that vsql uses again for each page.
	streamed bool
	frame    []u8
	// sync is false if the log does not need a sync (see can_skip_sync).
	sync bool = true
	// io_ns is the time that vsql waited for the page writes and for
	// wal_finish, in nanoseconds (see Connection.io_wait_ns).
	io_ns u64
}

// next_tail returns the position of the next statement, or 0 to start
// a new log. The header has 32 bits for the tail and vsql reads it as
// a signed integer. The length of one statement can be larger.
fn (prepared &WalPrepared) next_tail() int {
	end := prepared.tail + prepared.size
	return if end > max_i32 { 0 } else { int(end) }
}

// wal_prepare and wal_finish make the changes of a statement permanent:
//
// - vsql adds the changed pages and the header to the log, and syncs the log
//   to the disk.
// - Then vsql copies them into the database file. It does not sync the
//   database file, because the log still has the changes.
//
// If the process stops or the power fails at any time, wal_recover or
// wal_replay repairs the database file.
//
// in_transaction is true for a statement in an explicit transaction. After a
// power failure, the transaction rolls back, so the statement does not have
// to stay. If it is safe, vsql does not sync the log for the statement (see
// WalLog.can_skip_sync). The COMMIT syncs the log.
//
// Call them only while the database file has an exclusive lock, and after
// wal_recover.
//
// wal_prepare is the first half. It adds the changed pages of a statement to
// the log. This is the part that can fail. It does not add the commit frame, so
// the statement does not commit yet. Thus a COMMIT that changes many catalogs
// (each with its own log) can find if it cannot write one of them, before any
// of them commits (see commit_catalogs).
//
// After wal_prepare, call wal_finish, or discard the WalPrepared to stop.
// wal_read ignores frames that do not have a commit frame after them.
fn wal_prepare(mut file os.File, path string, mut wal WalLog, header Header, pager &FilePager, in_transaction bool) !WalPrepared {
	mut page_numbers := pager.dirty.keys().filter(it < pager.total_pages)
	page_numbers.sort()

	mut prepared := WalPrepared{
		log_path:     wal.path
		page_size:    pager.page_size
		header_bytes: header.bytes()
		total_pages:  pager.total_pages
		full_fsync:   wal.full_fsync
	}

	prepared.size = wal_frame_header_size + prepared.header_bytes.len
	for page_number in page_numbers {
		prepared.pages[page_number] = pager.dirty[page_number]
		prepared.size += wal_frame_header_size + prepared.pages[page_number].len
	}

	wal_start(mut file, path, mut prepared, mut wal)!
	for page_number in page_numbers {
		prepared.write_page(page_number, prepared.pages[page_number])!
	}
	crash_point()
	fault_point('wal_write')!
	prepared.sync = !in_transaction || !wal.can_skip_sync(prepared)

	return prepared
}

// wal_start prepares the log for the page frames. VACUUM FULL always
// starts a new log. It does not know the number of pages yet.
fn wal_start(mut file os.File, path string, mut prepared WalPrepared, mut wal WalLog) ! {
	log_path := prepared.log_path
	is_new := !wal.file.is_opened
	// vsql uses the same log file again, because a new file takes more time.
	// Frames from the previous log are never valid, because each log has a new
	// salt.
	if is_new {
		start := time.sys_mono_now()
		wal.create() or { return sqlstate_58030('unable to create ${log_path}: ${err}') }
		wal.io_ns += io_ns_since(start)
	}
	prepared.log = wal.file

	mut log := prepared.log
	mut start := time.sys_mono_now()
	mut salt, mut tail, mut checksum := wal_tail(mut log, prepared.page_size)
	wal.io_ns += io_ns_since(start)
	if prepared.streamed || tail <= 0 || tail + prepared.size > wal_max_size {
		// The new log replaces the statements in the log, so the database file
		// must have them. The new header must be on the disk before its frames
		// replace the old frames. If not, after a power failure, vsql can find
		// only some of the old statements, and copy them over newer pages.
		start = time.sys_mono_now()
		file.flush()
		fsync(file, path, prepared.full_fsync)!
		wal.io_ns += io_ns_since(start)
		salt = rand.u32()
		tail = wal_header_size
		checksum = salt
		prepared.new_log = true
		start = time.sys_mono_now()
		log.seek(0, .start)!
		log.write(wal_header(salt, prepared.page_size, wal_state_committed, tail, checksum))!
		log.flush()
		fsync(log, log_path, prepared.full_fsync)!

		// vsql must also sync the directory of a new file. If not, the file
		// possibly does not exist after a crash.
		if is_new {
			fsync_dir(os.dir(os.real_path(log_path)))!
		}
		wal.io_ns += io_ns_since(start)
	}

	wal_corrupt_fault(mut log, wal_header(salt, prepared.page_size, wal_state_committed,
		tail, checksum), salt)!

	// If the process stops after this line, the next statement must look for
	// this statement in the log.
	start = time.sys_mono_now()
	log.seek(wal_state_offset, .start)!
	log.write([wal_state_committed])!

	log.seek(tail, .start)!
	wal.io_ns += io_ns_since(start)
	prepared.salt = salt
	prepared.tail = tail
	prepared.checksum = checksum
	prepared.frame = []u8{cap: wal_frame_header_size + prepared.page_size}
}

// write_page adds one page frame to the log.
fn (mut prepared WalPrepared) write_page(number int, data []u8) ! {
	crash_point()
	prepared.checksum = wal_put_frame(mut prepared.frame, wal_frame_page, number, data,
		prepared.checksum)
	start := time.sys_mono_now()
	prepared.log.write(prepared.frame)!
	prepared.io_ns += io_ns_since(start)
}

// append_page adds a page of the new B-tree. It does not keep a copy.
fn (mut prepared WalPrepared) append_page(page Page) !int {
	number := prepared.total_pages
	prepared.write_page(number, page.bytes())!
	prepared.total_pages++
	prepared.size += prepared.frame.len

	return number
}

// wal_finish is the second half (see wal_prepare). It adds the commit frame,
// which commits the statement after vsql syncs it (if it needs a sync, see
// WalLog.can_skip_sync). Then it copies the statement into the database file.
// The log stays open.
fn wal_finish(mut file os.File, path string, mut prepared WalPrepared) ! {
	// The copy is the same open file.
	mut log := prepared.log

	commit_frame, commit_checksum := wal_frame(wal_frame_commit, prepared.total_pages,
		prepared.header_bytes, prepared.checksum)
	if fault_reached('wal_torn_frame') {
		log.write(commit_frame[..commit_frame.len / 2])!
		log.flush()
		return fault_error('wal_torn_frame')
	}
	if fault_reached('wal_corrupt_frame') {
		mut corrupt := commit_frame.clone()
		corrupt[corrupt.len - 1] ^= 0xff
		log.write(corrupt)!
		log.flush()
		return fault_error('wal_corrupt_frame')
	}
	mut start := time.sys_mono_now()
	log.write(commit_frame)!
	log.flush()
	if prepared.sync {
		fsync(log, prepared.log_path, prepared.full_fsync)!
	}
	prepared.io_ns += io_ns_since(start)

	// The statement is committed now, so it must not fail after this line. If
	// vsql cannot copy the log into the database file, it keeps the log as it
	// is. Then wal_recover copies it before the next statement or connection
	// reads the file.
	crash_point()
	start = time.sys_mono_now()
	defer {
		prepared.io_ns += io_ns_since(start)
	}
	if prepared.streamed {
		wal_copy(mut file, path, mut log, prepared.page_size, prepared.salt, prepared.tail +
			prepared.size) or { return }
	} else {
		wal_checkpoint(mut file, path, prepared.page_size, prepared.pages, prepared.header_bytes,
			prepared.total_pages) or { return }
	}

	// A tail of zero tells recovery that the log is empty. The statement
	// must be on the disk in the database file before that change.
	tail := prepared.next_tail()
	if tail == 0 {
		fsync(file, path, prepared.full_fsync) or { return }
	}

	// This is one write, so the state and the tail always agree. It does not
	// need to get to the disk, because vsql copies all of the log after a power
	// failure (see wal_has_statements). If vsql cannot write it, the State
	// stays Committed, so vsql copies the log again.
	wal_write_header(mut log, wal_header(prepared.salt, prepared.page_size, wal_state_checkpointed,
		tail, commit_checksum)) or {}
}

// wal_write_header replaces the header of the log.
fn wal_write_header(mut log os.File, header []u8) ! {
	log.seek(0, .start)!
	log.write(header)!
}

// wal_tail returns the salt of the log, the position of the next statement,
// and the checksum before that position. The position is zero if vsql must
// start a new log. wal_tail reads the header from the start of the log, at
// all current positions of the file.
fn wal_tail(mut log os.File, page_size int) (u32, int, u32) {
	mut header := []u8{len: wal_header_size}
	read := log.read_from(0, mut header) or { 0 }
	if read != wal_header_size || !wal_header_is_valid(header)
		|| binary.big_endian_u16_at(header, wal_magic.len) != wal_version
		|| int(binary.big_endian_u32_at(header, 12)) != page_size {
		return 0, 0, 0
	}

	return binary.big_endian_u32_at(header, 16), int(binary.big_endian_u32_at(header, wal_tail_offset)), binary.big_endian_u32_at(header,
		wal_tail_checksum_offset)
}

// wal_corrupt_fault writes a corrupt log (and then returns an error) if a test
// armed one of the faults for a corrupt log. The log seems to have a committed
// statement, so wal_recover must ignore it.
fn wal_corrupt_fault(mut log os.File, header []u8, salt u32) ! {
	mut name := ''
	mut corrupt := header.clone()
	if fault_reached('wal_bad_magic') {
		name = 'wal_bad_magic'
		corrupt[0] ^= 0xff
	} else if fault_reached('wal_bad_header') {
		// The checksum of the header includes the page size.
		name = 'wal_bad_header'
		corrupt[12] ^= 0xff
	} else if fault_reached('wal_unknown_frame') {
		name = 'wal_unknown_frame'
		frame, _ := wal_frame(0xff, 0, []u8{}, salt)
		corrupt << frame
	} else {
		return
	}

	log.seek(0, .start)!
	log.write(corrupt)!
	log.flush()

	return fault_error(name)
}

// wal_checkpoint copies the pages and header of a committed statement into
// the database file. It does not sync the file.
fn wal_checkpoint(mut file os.File, path string, page_size int, pages map[int][]u8, header_bytes []u8, total_pages int) ! {
	fault_point('checkpoint')!

	for page_number, page in pages {
		wal_copy_page(mut file, page_size, page_number, page)!
	}
	wal_copy_header(mut file, path, page_size, header_bytes, total_pages)!
}

fn wal_copy_page(mut file os.File, page_size int, page_number int, page []u8) ! {
	crash_point()
	file.seek(i64(header_size) + i64(page_size) * page_number, .start)!
	file.write(page)!
}

fn wal_copy_header(mut file os.File, path string, page_size int, header_bytes []u8, total_pages int) ! {
	crash_point()
	file.seek(0, .start)!
	file.write(header_bytes)!
	file.flush()

	truncate_file(file, path, u64(header_size) + u64(page_size) * u64(total_pages))!
}

// wal_read_header returns the header of the log. It returns none if the log
// does not exist, or if the log is too short to have a header.
fn wal_read_header(mut wal WalLog) ?[]u8 {
	mut header := []u8{len: wal_header_size}
	start := time.sys_mono_now()
	read := wal.file.read_from(0, mut header) or { return none }
	wal.io_ns += io_ns_since(start)

	return if read == wal_header_size { header } else { none }
}

// wal_needs_recovery returns true if a process stopped before it copied a
// statement in the log into the database file. It does not need a lock, but
// wal_recover needs one.
fn wal_needs_recovery(mut wal WalLog) bool {
	header := wal_read_header(mut wal) or { return false }

	return header[wal_state_offset] != wal_state_checkpointed
}

// wal_has_statements returns true if the log has statements that are possibly
// not on the disk in the database file. If the power did not fail, the database
// file has all of them. The power can fail only before the first connection to
// the file (see CatalogConnection.recover_log).
fn wal_has_statements(mut wal WalLog) bool {
	header := wal_read_header(mut wal) or { return false }

	return header[wal_state_offset] != wal_state_checkpointed
		|| binary.big_endian_u32_at(header, wal_tail_offset) > wal_header_size
}

// wal_recover copies the log into the database file if a process stopped
// before it did this. Call it only while the database file has an exclusive
// lock.
fn wal_recover(mut file os.File, path string, mut wal WalLog) ! {
	if wal_needs_recovery(mut wal) {
		wal_replay(mut file, path, mut wal)!
	}
}

// wal_replay copies the committed statements in the log into the database file,
// syncs the file, and then empties the log. It ignores a statement that did not
// commit (it does not have a valid commit frame after it), because that
// statement did not change the database file. A copy of a statement that the
// database file already has does not change the file.
//
// Call it only while the database file has an exclusive lock.
fn wal_replay(mut file os.File, path string, mut wal WalLog) ! {
	fault_point('recover')!

	// The copy of the log is almost all of the time, so all of it counts as
	// time that vsql waited for the files.
	start := time.sys_mono_now()
	defer {
		wal.io_ns += io_ns_since(start)
	}
	// The copy is the same open file.
	mut log := wal.file
	page_size, salt, end := wal_read(mut log, wal.path)!
	if end > 0 {
		wal_copy(mut file, path, mut log, page_size, salt, end)!
		fsync(file, path, wal.full_fsync)!
	}

	// A tail of zero tells the next statement to start a new log. vsql writes it
	// first, so nothing is added to the log if the process stops here.
	log.seek(wal_tail_offset, .start)!
	log.write([]u8{len: 8})!
	log.seek(wal_state_offset, .start)!
	log.write([wal_state_checkpointed])!
}

// A WalReader reads one frame at a time. offset is the position of the
// next frame. The data of the current frame stays only until the next read.
struct WalReader {
	page_size int
mut:
	offset   i64 = wal_header_size
	checksum u32
	kind     u8
	number   int
	header   []u8 = []u8{len: wal_frame_header_size}
	data     []u8 = []u8{len: max_page_size}
}

// next returns false at the end of the log or at the first frame that is
// not valid. A read error must stop recovery. Otherwise, vsql can lose
// a statement that it committed after the part that it cannot read.
fn (mut r WalReader) next(mut log os.File, end i64) !bool {
	if r.offset + wal_frame_header_size > end {
		return false
	}
	io.read_exact(mut log, mut r.header)!
	r.kind = r.header[0]
	r.number = int(binary.big_endian_u32_at(r.header, 4))
	size := int(binary.big_endian_u32_at(r.header, 8))
	r.offset += wal_frame_header_size
	expected := if r.kind == wal_frame_page { r.page_size } else { header_size }
	if r.number < 0 || r.offset + size > end || r.kind !in [wal_frame_page, wal_frame_commit]
		|| size != expected {
		return false
	}

	io.read_exact(mut log, mut r.data[..size])!
	r.offset += size
	r.checksum = wal_checksum(r.checksum, r.header[..12], r.data[..size])

	return r.checksum == binary.big_endian_u32_at(r.header, 12)
}

// wal_read finds the end of the last committed statement. It must check
// the frames before it copies any pages. A statement without a commit frame
// can have a new version of a page that an earlier statement changed.
fn wal_read(mut log os.File, log_path string) !(int, u32, i64) {
	log.seek(0, .end)!
	size := log.tell()!
	if size < wal_header_size {
		return 0, 0, 0
	}

	log.seek(0, .start)!
	mut header := []u8{len: wal_header_size}
	io.read_exact(mut log, mut header)!
	version := binary.big_endian_u16_at(header, wal_magic.len)
	if header[..wal_magic.len] == wal_magic && version > wal_version {
		return sqlstate_0a000('${log_path} uses version ${version} of the write-ahead log, but this version of vsql only supports up to ${wal_version}')
	}
	page_size := int(binary.big_endian_u32_at(header, 12))
	if !wal_header_is_valid(header) || page_size <= page_header_size || page_size > max_page_size {
		return 0, 0, 0
	}

	salt := binary.big_endian_u32_at(header, 16)
	mut reader := WalReader{
		page_size: page_size
		checksum:  salt
	}
	mut end := i64(0)
	for reader.next(mut log, size)! {
		if reader.kind == wal_frame_commit {
			end = reader.offset
		}
	}

	return page_size, salt, end
}

// wal_copy copies the frames through the commit frame at end. A later
// version of a page replaces an earlier one. Only the last header sets
// the length of the file. The exclusive lock prevents changes to the log.
fn wal_copy(mut file os.File, path string, mut log os.File, page_size int, salt u32, end i64) ! {
	fault_point('checkpoint')!
	log.seek(wal_header_size, .start)!
	mut reader := WalReader{
		page_size: page_size
		checksum:  salt
	}
	for reader.next(mut log, end)! {
		if reader.kind == wal_frame_page {
			wal_copy_page(mut file, page_size, reader.number, reader.data[..page_size])!
		} else if reader.offset == end {
			return wal_copy_header(mut file, path, page_size, reader.data[..header_size],
				reader.number)
		}
	}

	return sqlstate_58030('cannot read the committed statement from the log')
}

fn wal_header(salt u32, page_size int, state u8, tail int, tail_checksum u32) []u8 {
	mut header := []u8{len: wal_header_size}
	for i, b in wal_magic {
		header[i] = b
	}
	binary.big_endian_put_u16_at(mut header, wal_version, wal_magic.len)
	binary.big_endian_put_u32_at(mut header, u32(page_size), 12)
	binary.big_endian_put_u32_at(mut header, salt, 16)
	binary.big_endian_put_u32_at(mut header, crc32_update(0, header[..wal_header_size - 4]),
		wal_header_size - 4)

	header[wal_state_offset] = state
	binary.big_endian_put_u32_at(mut header, u32(tail), wal_tail_offset)
	binary.big_endian_put_u32_at(mut header, tail_checksum, wal_tail_checksum_offset)

	return header
}

// wal_header_is_valid checks the magic number and the checksum of a log header.
fn wal_header_is_valid(data []u8) bool {
	if data[..wal_magic.len] != wal_magic {
		return false
	}

	mut header := data.clone()
	header[wal_state_offset] = 0
	for i in wal_tail_offset .. wal_header_size - 4 {
		header[i] = 0
	}

	return crc32_update(0, header[..wal_header_size - 4]) == binary.big_endian_u32_at(header,
		wal_header_size - 4)
}

// wal_frame returns the bytes of a frame and its checksum. The checksum starts
// from the checksum of the previous frame (or from the salt for the first
// frame).
fn wal_frame(kind u8, number int, data []u8, previous_checksum u32) ([]u8, u32) {
	mut frame := []u8{cap: wal_frame_header_size + data.len}
	checksum := wal_put_frame(mut frame, kind, number, data, previous_checksum)

	return frame, checksum
}

// wal_put_frame replaces the data in frame with a frame (see wal_frame), and
// returns its checksum.
fn wal_put_frame(mut frame []u8, kind u8, number int, data []u8, previous_checksum u32) u32 {
	frame.clear()
	for _ in 0 .. wal_frame_header_size {
		frame << 0
	}
	frame[0] = kind
	binary.big_endian_put_u32_at(mut frame, u32(number), 4)
	binary.big_endian_put_u32_at(mut frame, u32(data.len), 8)
	checksum := wal_checksum(previous_checksum, frame[..12], data)
	binary.big_endian_put_u32_at(mut frame, checksum, 12)
	frame << data

	return checksum
}

// wal_checksum is the CRC-32 of the previous checksum, the frame header and the
// data, one after the other. It calculates each part separately, so it does
// not copy the data.
fn wal_checksum(previous_checksum u32, frame_header []u8, data []u8) u32 {
	checksum := crc32_update(0, binary.big_endian_get_u32(previous_checksum))

	return crc32_update(crc32_update(checksum, frame_header), data)
}

// crash_point stops the process (without a flush of the files) at the call
// number that the VSQL_CRASH_AT environment variable has. Only tests use it,
// to make sure that vsql can recover a database after a process stops while
// it writes.
fn crash_point() {
	mut state := unsafe { &CrashPoint(crash_point_state) }
	if state.at == 0 {
		return
	}

	state.count++
	if state.count == state.at {
		// _exit does not run the atexit handlers, but a coverage build writes
		// its coverage in them. Thus a coverage build uses exit (see
		// test_crash_point).
		$if coverage ? {
			exit(1)
		} $else {
			C._exit(1)
		}
	}
}

fn C._exit(int)

struct CrashPoint {
	at int
mut:
	count int
}

const crash_point_state = &CrashPoint{
	at: os.getenv('VSQL_CRASH_AT').int()
}
