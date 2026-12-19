// wal.v contains the write-ahead log, which makes each statement that changes
// a database file atomic and durable. See "Write-Ahead Log" in the "File
// Format" docs.

module vsql

import encoding.binary
import os
import rand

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
	salt, tail, _ := wal_tail(mut l.file, page_size)
	if tail == 0 {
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
	l.tail = prepared.tail + prepared.size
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
	size         int
	checksum     u32
	page_size    int
	pages        map[int][]u8
	header_bytes []u8
	total_pages  int
	full_fsync   bool
	// new_log is true if the statement started a new log.
	new_log bool
	// sync is false if the log does not need a sync (see can_skip_sync).
	sync bool = true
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
fn wal_prepare(mut file os.File, path string, mut wal WalLog, header Header, pager &FilePager, in_transaction bool) !&WalPrepared {
	// A local, because -autofree does not free a call result that the code
	// calls a method of.
	dirty_pages := pager.dirty.keys()
	// A loop, because -autofree does not free the result of filter() in a
	// variable (https://github.com/vlang/v/issues/33831).
	mut page_numbers := []int{cap: dirty_pages.len}
	for page_number in dirty_pages {
		if page_number < pager.total_pages {
			page_numbers << page_number
		}
	}
	page_numbers.sort()

	// It is a reference, thus -autofree does not copy it (with all of its
	// pages) when Storage.wal_prepared keeps it.
	mut prepared := &WalPrepared{
		log_path:     wal.path
		page_size:    pager.page_size
		header_bytes: header.bytes()
		total_pages:  pager.total_pages
		full_fsync:   wal.full_fsync
	}

	prepared.size = wal_frame_header_size + prepared.header_bytes.len
	for page_number in page_numbers {
		share_page(mut prepared.pages, page_number, pager.dirty[page_number])
		prepared.size += wal_frame_header_size + pager.dirty[page_number].len
	}

	log_path := prepared.log_path
	is_new := !wal.file.is_opened
	// vsql uses the same log file again, because a new file takes more time.
	// Frames from the previous log are never valid, because each log has a new
	// salt.
	if is_new {
		// The log stays open after the statement ends (see arena_pause).
		h := arena_pause()
		wal.create() or {
			arena_resume(h)
			return sqlstate_58030('unable to create ${log_path}: ${err}')
		}
		arena_resume(h)
	}
	prepared.log = wal.file

	wal_write_pages(mut file, path, is_new, page_numbers, mut prepared)!
	prepared.sync = !in_transaction || !wal.can_skip_sync(prepared)

	return prepared
}

// wal_write_pages writes the page frames for wal_prepare.
fn wal_write_pages(mut file os.File, path string, is_new bool, page_numbers []int, mut prepared WalPrepared) ! {
	// The copy is the same open file.
	mut log := prepared.log
	log_path := prepared.log_path
	mut salt, mut tail, mut checksum := wal_tail(mut log, prepared.page_size)
	if tail == 0 || tail + prepared.size > wal_max_size {
		// The new log replaces the statements in the log, so the database file
		// must have them. The new header must be on the disk before its frames
		// replace the old frames. If not, after a power failure, vsql can find
		// only some of the old statements, and copy them over newer pages.
		file.flush()
		fsync(file, path, prepared.full_fsync)!
		salt = rand.u32()
		tail = wal_header_size
		checksum = salt
		prepared.new_log = true
		log.seek(0, .start)!
		// A local, because -autofree does not free a call result that is an
		// argument of a call with "!".
		header := wal_header(salt, prepared.page_size, wal_state_committed, tail, checksum)
		log.write(header)!
		log.flush()
		fsync(log, log_path, prepared.full_fsync)!

		// vsql must also sync the directory of a new file. If not, the file
		// possibly does not exist after a crash.
		if is_new {
			// Locals, because -autofree does not free a call result that is
			// an argument.
			real_path := os.real_path(log_path)
			dir := os.dir(real_path)
			fsync_dir(dir)!
		}
	}

	// A local, because -autofree does not free a call result that is an
	// argument of a call with "!".
	committed_header := wal_header(salt, prepared.page_size, wal_state_committed, tail,
		checksum)
	wal_corrupt_fault(mut log, committed_header, salt)!

	// If the process stops after this line, the next statement must look for
	// this statement in the log.
	log.seek(wal_state_offset, .start)!
	// A local, because -autofree does not free a new array that is an
	// argument of os.File.write.
	committed := [wal_state_committed]
	log.write(committed)!

	log.seek(tail, .start)!
	// vsql uses one frame for all of the pages, not a new frame for each page.
	mut frame := []u8{cap: wal_frame_header_size + prepared.page_size}
	for page_number in page_numbers {
		crash_point()
		checksum = wal_put_frame(mut frame, wal_frame_page, page_number, prepared.pages[page_number],
			checksum)
		log.write(frame)!
	}

	crash_point()
	fault_point('wal_write')!

	prepared.salt = salt
	prepared.tail = tail
	prepared.checksum = checksum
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
	log.write(commit_frame)!
	log.flush()
	if prepared.sync {
		fsync(log, prepared.log_path, prepared.full_fsync)!
	}

	// The statement is committed now, so it must not fail after this line. If
	// vsql cannot copy the log into the database file, it keeps the log as it
	// is. Then wal_recover copies it before the next statement or connection
	// reads the file.
	crash_point()
	wal_checkpoint(mut file, path, prepared.page_size, prepared.pages, prepared.header_bytes,
		prepared.total_pages) or { return }

	// This is one write, so the state and the tail always agree. It does not
	// need to get to the disk, because vsql copies all of the log after a power
	// failure (see wal_has_statements). If vsql cannot write it, the State
	// stays Committed, so vsql copies the log again.
	// A local, because -autofree does not free a new array that is an
	// argument of a function that writes it to a file.
	header := wal_header(prepared.salt, prepared.page_size, wal_state_checkpointed,
		prepared.tail + prepared.size, commit_checksum)
	wal_write_header(mut log, header) or {}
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
	// A check before read_from, because V never frees its error
	// (https://github.com/vlang/v/issues/33843).
	if !log.is_opened {
		return 0, 0, 0
	}
	mut header := []u8{len: wal_header_size}
	read := log.read_from(0, mut header) or {
		free_eof(err)
		0
	}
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

// wal_checkpoint copies the pages and header of committed statements into the
// database file. It does not sync the file.
fn wal_checkpoint(mut file os.File, path string, page_size int, pages map[int][]u8, header_bytes []u8, total_pages int) ! {
	fault_point('checkpoint')!

	// The pages are read by key, because -autofree copies each value of a
	// "for k, v in" loop on a map.
	// A local, because -autofree does not free an array that a for loop
	// reads from a call (https://github.com/vlang/v/issues/34958).
	page_numbers := pages.keys()
	for page_number in page_numbers {
		crash_point()
		file.seek(i64(header_size) + i64(page_size) * page_number, .start)!
		file.write(pages[page_number])!
	}

	crash_point()
	file.seek(0, .start)!
	file.write(header_bytes)!
	file.flush()

	truncate_file(file, path, u64(header_size) + u64(page_size) * u64(total_pages))!
}

// wal_read_header returns the header of the log. It returns none if the log
// does not exist, or if the log is too short to have a header.
fn wal_read_header(mut wal WalLog) ?[]u8 {
	// A check before read_from, because V never frees its error
	// (https://github.com/vlang/v/issues/33843).
	if !wal.file.is_opened {
		return none
	}
	mut header := []u8{len: wal_header_size}
	read := wal.file.read_from(0, mut header) or { return none }

	return if read == wal_header_size { header } else { none }
}

// wal_needs_recovery returns true if a process stopped before it copied a
// statement in the log into the database file. It does not need a lock, but
// wal_recover needs one.
//
// It frees the header (as wal_has_statements does), because a statement that
// opens the file can pause its arena (see arena_pause).
@[manualfree]
fn wal_needs_recovery(mut wal WalLog) bool {
	header := wal_read_header(mut wal) or { return false }
	defer {
		unsafe { header.free() }
	}

	return header[wal_state_offset] != wal_state_checkpointed
}

// wal_has_statements returns true if the log has statements that are possibly
// not on the disk in the database file. If the power did not fail, the database
// file has all of them. The power can fail only before the first connection to
// the file (see CatalogConnection.recover_log).
@[manualfree]
fn wal_has_statements(mut wal WalLog) bool {
	header := wal_read_header(mut wal) or { return false }
	defer {
		unsafe { header.free() }
	}

	return header[wal_state_offset] != wal_state_checkpointed
		|| int(binary.big_endian_u32_at(header, wal_tail_offset)) > wal_header_size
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

	log_path := wal.path
	data := os.read_bytes(log_path) or { return sqlstate_58030('unable to read ${log_path}: ${err}') }

	if data.len >= wal_header_size && data[..wal_magic.len] == wal_magic {
		version := binary.big_endian_u16_at(data, wal_magic.len)
		if version > wal_version {
			return sqlstate_0a000('${log_path} uses version ${version} of the write-ahead log, but this version of vsql only supports up to ${wal_version}')
		}
	}

	// An or block, and not "if commit := ...", because -autofree does not
	// free the value of an if guard.
	mut committed := true
	commit := wal_read(data) or {
		committed = false
		WalCommit{}
	}
	if committed {
		wal_checkpoint(mut file, path, commit.page_size, commit.pages, commit.header_bytes,
			commit.total_pages)!
		fsync(file, path, wal.full_fsync)!
	}

	// The copy is the same open file.
	mut log := wal.file

	// A tail of zero tells the next statement to start a new log. vsql writes it
	// first, so nothing is added to the log if the process stops here.
	log.seek(wal_tail_offset, .start)!
	// A local, because -autofree does not free a new array that is an
	// argument of os.File.write.
	zeros := []u8{len: 8}
	log.write(zeros)!
	log.seek(wal_state_offset, .start)!
	// A local, because -autofree does not free a new array that is an
	// argument of os.File.write.
	checkpointed := [wal_state_checkpointed]
	log.write(checkpointed)!
}

struct WalCommit {
	page_size    int
	pages        map[int][]u8
	header_bytes []u8
	total_pages  int
}

// wal_read returns the changes of all of the committed statements in the log,
// or none if there are no committed statements. It stops at the first frame
// that is not valid, where a process stopped while it wrote the log.
fn wal_read(data []u8) ?WalCommit {
	if data.len < wal_header_size || !wal_header_is_valid(data[..wal_header_size]) {
		return none
	}

	page_size := int(binary.big_endian_u32_at(data, 12))
	salt := binary.big_endian_u32_at(data, 16)

	// The frames are positions in data, and only the pages of the last commit
	// are copied, at the end. -autofree does not free a value that a map
	// assignment replaces.
	mut pages := map[int]WalSpan{}
	mut pending := map[int]WalSpan{}
	mut header := WalSpan{}
	mut total_pages := 0
	mut committed := false
	mut checksum := salt
	mut offset := wal_header_size
	for offset + wal_frame_header_size <= data.len {
		kind := data[offset]
		number := int(binary.big_endian_u32_at(data, offset + 4))
		len := int(binary.big_endian_u32_at(data, offset + 8))
		frame_checksum := binary.big_endian_u32_at(data, offset + 12)
		start := offset + wal_frame_header_size
		if len < 0 || start + len > data.len {
			break
		}

		// Not a local, because -autofree copies a slice in a local.
		if wal_checksum(checksum, data, offset, data[start..start + len]) != frame_checksum {
			break
		}

		checksum = frame_checksum
		offset = start + len

		match kind {
			wal_frame_page {
				pending[number] = WalSpan{start, len}
			}
			wal_frame_commit {
				for page_number, span in pending {
					pages[page_number] = span
				}
				pending.clear()
				header = WalSpan{start, len}
				total_pages = number
				committed = true
			}
			else {
				break
			}
		}
	}

	if !committed {
		return none
	}

	mut page_bytes := map[int][]u8{}
	for page_number, span in pages {
		page_bytes[page_number] = data[span.start..span.start + span.len].clone()
	}
	header_bytes := data[header.start..header.start + header.len].clone()
	return WalCommit{page_size, page_bytes, header_bytes, total_pages}
}

// WalSpan is the position of the data of a frame in the log.
struct WalSpan {
	start int
	len   int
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
	checksum := wal_checksum(previous_checksum, frame, 0, data)
	binary.big_endian_put_u32_at(mut frame, checksum, 12)
	frame << data

	return checksum
}

// share_page puts data in pages, but does not copy data. -autofree copies a
// value when the code assigns it to a map, so the map gets the value directly.
// The pages of a WalPrepared are the dirty pages of the pager. The pager
// releases them only after wal_finish (see FilePager.committed), and until
// then, vsql only reads them.
fn share_page(mut pages map[int][]u8, page_number int, data []u8) {
	$if autofree {
		unsafe { C.map__set(&pages, &page_number, &data) }
	} $else {
		pages[page_number] = data
	}
}

// free_wal_prepared frees prepared, but not its pages, which the pager has (see
// share_page).
fn free_wal_prepared(prepared &WalPrepared) {
	$if autofree {
		$if !vsql_arena ? {
			unsafe {
				free_map(&prepared.pages)
				prepared.header_bytes.free()
				prepared.log_path.free()
				free(prepared)
			}
		}
	}
}

// wal_checksum is the CRC-32 of the previous checksum, the frame header and the
// data, one after the other. The frame header is the 12 bytes of buf from
// header_start. It calculates each part separately, so it does not copy the
// data or make a slice.
fn wal_checksum(previous_checksum u32, buf []u8, header_start int, data []u8) u32 {
	// The bytes are put in a new array. -autofree does not free the result of
	// big_endian_get_u32 (https://github.com/vlang/v/issues/33525).
	mut previous := []u8{len: 4}
	binary.big_endian_put_u32(mut previous, previous_checksum)
	checksum := crc32_update(0, previous)

	return crc32_update(crc32_update_range(checksum, buf, header_start, header_start + 12),
		data)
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

// free_eof frees err if it is the os.Eof of a read of an empty file, because
// V never frees an error (https://github.com/vlang/v/issues/33843). os.Eof has
// no fields to free.
fn free_eof(err IError) {
	$if autofree {
		$if !vsql_arena ? {
			// The object is read before "is", because "is" makes err an
			// os.Eof in the if.
			object := unsafe { (&C.IError(&err))._object }
			if err is os.Eof {
				if !isnil(object) {
					unsafe { free(object) }
				}
			}
		}
	}
}
