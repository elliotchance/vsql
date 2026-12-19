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
	return move_error(err)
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
	return move_error(err)
}

fn (mut c Connection) error_copy(err IError) IError {
	return move_error(err)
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

// arena_close frees each catalog, and then everything else that the connection
// owns (with -autofree). V frees what a struct owns when a copy of it that a
// function owns goes out of scope (see drop_catalog), so vsql frees here only
// what V does not: the memory of each struct that a pointer has, and the
// structs that a pointer of the catalog has.
fn (mut c Connection) arena_close() {
	$if autofree {
		for _, mut catalog in c.catalogs {
			// The undo log is a pointer, so drop_catalog does not free it.
			if catalog.storage.btree.undo != unsafe { nil } {
				free_undo_entries(mut catalog.storage.btree.undo.entries)
				unsafe { free(catalog.storage.btree.undo) }
				catalog.storage.btree.undo = unsafe { nil }
			}
			catalog.storage.undo = unsafe { nil }
			catalog.storage.free_file_pager()
			// The snapshot of the last statement has copies that drop_catalog
			// does not free (see StatementSnapshot.free_saved).
			catalog.storage.snapshot.free_saved()
			catalog.storage.snapshot = StatementSnapshot{}
			drop_catalog(catalog)
			unsafe { free(catalog) }
		}
		// The warnings own their conditions (see free_warnings).
		c.clear_warnings()
		drop_connection(c)
	}
}

// drop_catalog frees what catalog owns (its storage, the B-tree and the
// virtual tables), but not the catalog itself. owned is a copy that the
// function owns, so -autofree frees each of its fields at the end.
fn drop_catalog(catalog &CatalogConnection) {
	owned := unsafe { *catalog }
	_ = owned
}

// drop_connection frees what conn owns, as drop_catalog does. It does not free
// the catalogs or the functions, which the pointers of conn have.
fn drop_connection(conn &Connection) {
	owned := unsafe { *conn }
	_ = owned
}
