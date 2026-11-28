module vsql

// Without -d vsql_arena there is no statement arena (see arena_d_vsql_arena.v).

fn (mut c Connection) arena_begin() bool {
	return false
}

fn (mut c Connection) arena_pop() {
}

fn (mut c Connection) setup_arena_begin() voidptr {
	return unsafe { nil }
}

fn setup_arena_end(h voidptr) {
}

fn kept_arena_begin() (voidptr, voidptr) {
	return unsafe { nil }, unsafe { nil }
}

fn kept_arena_end(h voidptr, paused voidptr) {
}

fn (mut c Connection) free_kept_arena(h voidptr) {
}

fn (mut c Connection) kept_arena_fail(h voidptr, paused voidptr, err IError) IError {
	return err
}

fn kept_arena_push(h voidptr) voidptr {
	return unsafe { nil }
}

fn kept_arena_pop(h voidptr, paused voidptr) {
}

fn prepared_arena_begin() voidptr {
	return unsafe { nil }
}

fn prepared_arena_end(h voidptr) {
}

fn (mut c Connection) prepared_arena_fail(h voidptr, err IError) IError {
	return err
}

fn (mut c Connection) error_copy(err IError) IError {
	return err
}

fn connection_arena_new() voidptr {
	return unsafe { nil }
}

fn connection_to_heap(mut c Connection, h voidptr) &Connection {
	return c
}

fn (mut c Connection) connection_arena_push() {
}

fn (mut c Connection) connection_arena_pop() {
}

fn (mut f Storage) definitions_begin() voidptr {
	return unsafe { nil }
}

fn (mut f Storage) definitions_end(h voidptr) {
}

fn (mut c Connection) arena_release() {
}

fn arena_pause() voidptr {
	return unsafe { nil }
}

fn arena_resume(h voidptr) {
}

fn cache_arena_begin(statement_arena voidptr) voidptr {
	return unsafe { nil }
}

fn cache_arena_end(h voidptr) {
}

fn arena_free_handle(h voidptr) {
}

// detached is r: without the arena, nothing points into one.
fn (r Result) detached() Result {
	return r
}

fn (mut c Connection) scratch_arena_begin() voidptr {
	return unsafe { nil }
}

fn (mut c Connection) scratch_arena_pop(h voidptr) {
}

fn (mut c Connection) scratch_arena_release(h voidptr) {
}

fn (mut f Storage) chunk_arena_begin() voidptr {
	return unsafe { nil }
}

fn (mut f Storage) chunk_arena_end(h voidptr, ok bool) {
}

fn (mut f Storage) chunk_arena_free() {
}

// detached_rows is rows: without the arena, nothing points into one.
fn detached_rows(h voidptr, rows []Row) []Row {
	return rows
}

// detached is v: without the arena, nothing points into one.
fn (v Value) detached() Value {
	return v
}

fn in_current_arena(p voidptr) bool {
	return false
}

fn (mut f Storage) free_file_pager() {
}

fn (mut c Connection) arena_close() {
}

fn (mut p MemoryPager) free_pages() {
}
