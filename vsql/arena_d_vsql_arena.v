module vsql

import arena
import builtin.closure

// The statement arena (-d vsql_arena) is a prototype: everything that's
// allocated while the outermost statement of a connection runs (parsing,
// planning and executing it) comes from an arena that's released when the
// statement ends, rather than being freed one value at a time. Whatever must
// outlive the statement (the pages the pager keeps, the statement cache, the
// result) is allocated while the arena is paused (see arena_pause), or copied
// out of it after it's popped.
//
// With -d vsql_arena_debug each statement gets a new arena that's freed at the
// end, so its memory goes back to malloc and ASan reports anything that still
// points into it.

// arena_begin starts the arena of a statement, unless one is already running
// (a statement run by another one uses its arena). It's true if it started.
fn (mut c Connection) arena_begin() bool {
	if !isnil(c.arena) || arena.active() {
		return false
	}
	$if vsql_arena_debug ? {
		c.arena = unsafe { v_arena_new(0) }
	} $else {
		if isnil(c.arena_kept) {
			c.arena_kept = unsafe { v_arena_new(0) }
		}
		c.arena = c.arena_kept
	}
	unsafe { v_arena_push(c.arena) }
	return true
}

// kept_arena_begin pauses the arenas that are running (see arena_pause) and
// pushes a new arena for something that's kept after the statement, until
// it's replaced or removed, which frees the arena (such as a savepoint, a
// cursor or the rows of the last VACUUM). kept_arena_end pops it and resumes
// the paused arenas. Connection.kept_arena_fail does the same, frees the arena
// (once the statement ends, since closures that it made may still be
// released, see deferred_arenas), and returns err, copied out of it.
fn kept_arena_begin() (voidptr, voidptr) {
	paused := arena_pause()
	h := unsafe { v_arena_new(0) }
	unsafe { v_arena_push(h) }
	return h, paused
}

fn kept_arena_end(h voidptr, paused voidptr) {
	unsafe { v_arena_pop(h) }
	arena_resume(paused)
}

fn (mut c Connection) kept_arena_fail(h voidptr, paused voidptr, err IError) IError {
	kept_arena_end(h, paused)
	cond := condition_of(err)
	c.free_kept_arena(h)
	return cond.ierror()
}

// free_kept_arena frees a kept arena (see kept_arena_begin), such as the rows of
// a cursor that's closed. While a statement is running, it's freed when the
// statement ends instead, since closures that were made in it may still be
// released then (see deferred_arenas).
fn (mut c Connection) free_kept_arena(h voidptr) {
	if isnil(h) {
		return
	}
	if isnil(c.arena) {
		arena_free_handle(h)
		return
	}
	list_h := arena_pause()
	free_when_grown(mut c.deferred_arenas)
	c.deferred_arenas << h
	arena_resume(list_h)
}

// kept_arena_push pauses the arenas that are running and pushes h, a kept
// arena (see kept_arena_begin) that's still in use, to add to what it has.
// kept_arena_pop pops it, and resumes the paused arenas.
fn kept_arena_push(h voidptr) voidptr {
	paused := arena_pause()
	if !isnil(h) {
		unsafe { v_arena_push(h) }
	}
	return paused
}

fn kept_arena_pop(h voidptr, paused voidptr) {
	if !isnil(h) {
		unsafe { v_arena_pop(h) }
	}
	arena_resume(paused)
}

// prepared_arena_begin pushes a new arena for Connection.prepare to parse a
// statement in, which the statement keeps until it's freed (see
// PreparedStmt.free), unless another arena is running (it's nil then).
// prepared_arena_end pops it. prepared_arena_fail pops and frees it, and
// returns err, copied out of it.
fn prepared_arena_begin() voidptr {
	if arena.active() {
		return unsafe { nil }
	}
	h := unsafe { v_arena_new(0) }
	unsafe { v_arena_push(h) }
	return h
}

fn prepared_arena_end(h voidptr) {
	if !isnil(h) {
		unsafe { v_arena_pop(h) }
	}
}

fn (mut c Connection) prepared_arena_fail(h voidptr, err IError) IError {
	if isnil(h) {
		return err
	}
	unsafe { v_arena_pop(h) }
	e := c.error_copy(err)
	arena_free_handle(h)
	return e
}

// error_copy copies err (the error of a statement, whose arena must be popped)
// into the connection's error arena, which only has the last error that a
// statement returned: it's freed when the next one is returned, or when the
// connection is closed. -autofree never frees an error that's returned, even
// when the caller ignores it, so an error that was copied to the heap would
// leak.
fn (mut c Connection) error_copy(err IError) IError {
	paused := arena_pause()
	old := c.error_arena
	h := unsafe { v_arena_new(0) }
	unsafe { v_arena_push(h) }
	e := condition_of(err).ierror()
	unsafe { v_arena_pop(h) }
	arena_resume(paused)
	c.error_arena = h
	arena_free_handle(old)
	return e
}

// connection_arena_new pushes a new setup arena (see setup_arena_begin) for
// open_connection to make the connection in, so that the empty maps and arrays
// that it starts with are freed with the arena, rather than leaking when the
// first statement replaces them. connection_to_heap pops it and copies the
// connection to the heap (it's freed after the arena). It's nil when another
// arena is running.
fn connection_arena_new() voidptr {
	if arena.active() {
		return unsafe { nil }
	}
	h := unsafe { v_arena_new(0) }
	unsafe { v_arena_push(h) }
	return h
}

@[manualfree]
fn connection_to_heap(mut c Connection, h voidptr) &Connection {
	if isnil(h) {
		return c
	}
	unsafe { v_arena_pop(h) }
	mut conn := unsafe { &Connection(malloc(int(sizeof(Connection)))) }
	unsafe { vmemcpy(conn, c, int(sizeof(Connection))) }
	conn.setup_arena = h
	return conn
}

// setup_arena_begin pushes the connection's setup arena, when no other arena
// is running, so that what opening the connection (or adding a catalog) makes
// lives until the connection is closed (see arena_close). Most of what it
// makes is kept that long anyway (catalogs, tables, functions and the
// information schema), and the rest (the tokens and syntax trees of the
// definitions it parses) is freed with it rather than one value at a time.
// It's nil if it wasn't pushed. setup_arena_end pops it.
fn (mut c Connection) setup_arena_begin() voidptr {
	if !isnil(c.arena) || arena.active() {
		return unsafe { nil }
	}
	if isnil(c.setup_arena) {
		c.setup_arena = unsafe { v_arena_new(0) }
	}
	unsafe { v_arena_push(c.setup_arena) }
	return c.setup_arena
}

// connection_arena_push pushes the setup arena (see setup_arena_begin) for a
// statement that doesn't run in the statement arena (see runs_in_arena), such
// as one that changes the schema, so that everything it makes lives until the
// connection is closed. connection_arena_pop pops it.
fn (mut c Connection) connection_arena_push() {
	if isnil(c.setup_arena) {
		c.setup_arena = unsafe { v_arena_new(0) }
	}
	unsafe { v_arena_push(c.setup_arena) }
}

fn (mut c Connection) connection_arena_pop() {
	unsafe { v_arena_pop(c.setup_arena) }
}

fn setup_arena_end(h voidptr) {
	if !isnil(h) {
		unsafe { v_arena_pop(h) }
	}
}

// arena_pop stops allocating from the statement's arena, so that what it
// returns can be copied out of it before arena_release.
fn (mut c Connection) arena_pop() {
	unsafe { v_arena_pop(c.arena) }
}

// arena_release releases the memory of the statement's arena (it must be
// popped).
fn (mut c Connection) arena_release() {
	for h in c.deferred_arenas {
		unsafe { v_arena_free(h) }
	}
	c.deferred_arenas.clear()
	$if vsql_arena_debug ? {
		unsafe { v_arena_free(c.arena) }
	} $else {
		unsafe { v_arena_reset(c.arena) }
	}
	c.arena = unsafe { nil }
}

// arena_pause pops the arenas that are allocating (if any), so that values
// that must outlive the statement come from the heap until arena_resume. It's
// the arena, or (when a scratch arena is pushed on the statement's, see
// scratch_arena_begin) an ArenaPause with the low bit set.
fn arena_pause() voidptr {
	h := v_arena_current()
	if isnil(h) {
		return h
	}
	unsafe { v_arena_pop(h) }
	if isnil(v_arena_current()) {
		return h
	}
	mut paused := unsafe { &ArenaPause(C.calloc(1, sizeof(ArenaPause))) }
	paused.handles[0] = h
	paused.len = 1
	for paused.len < paused.handles.len {
		next := v_arena_current()
		if isnil(next) {
			break
		}
		unsafe { v_arena_pop(next) }
		paused.handles[paused.len] = next
		paused.len++
	}
	return voidptr(uint(paused) | 1)
}

// arena_resume pushes the arenas that arena_pause popped again.
fn arena_resume(h voidptr) {
	if isnil(h) {
		return
	}
	if uint(h) & 1 == 0 {
		unsafe { v_arena_push(h) }
		return
	}
	paused := unsafe { &ArenaPause(uint(h) & ~uint(1)) }
	for i := paused.len - 1; i >= 0; i-- {
		unsafe { v_arena_push(paused.handles[i]) }
	}
	unsafe { C.free(paused) }
}

// ArenaPause is the arenas that arena_pause popped, the top one first.
struct ArenaPause {
mut:
	handles [4]voidptr
	len     int
}

// cache_arena_begin starts the arena that a statement is parsed in when it'll
// be kept by the statement cache (only while a statement arena is running), so
// that the parsed statement lives as long as it's cached, without copying it.
// It's nil if there isn't one.
fn cache_arena_begin(statement_arena voidptr) voidptr {
	if isnil(statement_arena) {
		return unsafe { nil }
	}
	h := unsafe { v_arena_new(4096) }
	unsafe { v_arena_push(h) }
	return h
}

// cache_arena_end stops allocating from the cache arena (see
// cache_arena_begin).
fn cache_arena_end(h voidptr) {
	if !isnil(h) {
		unsafe { v_arena_pop(h) }
	}
}

// arena_free_handle frees an arena that isn't pushed, such as the one of a
// statement that's removed from the statement cache.
fn arena_free_handle(h voidptr) {
	if !isnil(h) {
		unsafe { v_arena_free(h) }
	}
}

// detached is a copy of r that doesn't point into the statement's arena, so it
// can be returned after the arena is released (the arena must be popped). A
// plain copy isn't enough: the strings, times and numbers of a Value are boxed
// behind pointers that a clone shares, RowData.clone shares its keys, and the
// columns have the names of the parsed statement.
//
// The copy is in an arena of its own, so that Result.free can free all of it
// at once (rows and values have empty free methods, since they share memory).
fn (r Result) detached() Result {
	h := unsafe { v_arena_new(0) }
	unsafe { v_arena_push(h) }
	defer {
		unsafe { v_arena_pop(h) }
	}
	mut columns := []Column{cap: r.columns.len}
	for i in 0 .. r.columns.len {
		columns << r.columns[i].detached()
	}
	mut rows := []Row{cap: r.rows.len}
	for i in 0 .. r.rows.len {
		rows << r.rows[i].detached()
	}
	return Result{
		columns:       columns
		rows:          rows
		elapsed_parse: r.elapsed_parse
		elapsed_exec:  r.elapsed_exec
		msg:           r.msg.clone()
		idx:           r.idx
		arena:         h
	}
}

// detached is a copy of c with its own names (see Result.detached). The
// default, identity and generation clause of a table's column belong to the
// schema, which isn't in the arena.
fn (c Column) detached() Column {
	return Column{
		name:          c.name.detached()
		typ:           c.typ
		not_null:      c.not_null
		default_value: c.default_value
		default_text:  c.default_text.clone()
		identity:      c.identity
		generated:     c.generated
		unnamed:       c.unnamed
	}
}

// detached is a copy of i with its own strings (see Result.detached).
fn (i Identifier) detached() Identifier {
	return Identifier{
		catalog_name:    i.catalog_name.clone()
		schema_name:     i.schema_name.clone()
		entity_name:     i.entity_name.clone()
		sub_entity_name: i.sub_entity_name.clone()
		custom_id:       i.custom_id.clone()
		custom_typ:      i.custom_typ
	}
}

// detached is a copy of r with its own keys and values (see Result.detached).
fn (r Row) detached() Row {
	mut keys := []string{cap: r.data.keys.len}
	for i in 0 .. r.data.keys.len {
		keys << r.data.keys[i].clone()
	}
	mut values := []Value{cap: r.data.values.len}
	for i in 0 .. r.data.values.len {
		values << r.data.values[i].detached()
	}
	return Row{
		id:   r.id.clone()
		tid:  r.tid
		data: RowData{
			keys:   keys
			values: values
		}
	}
}

// detached is a copy of v with its own box (see Result.detached). A large value
// is read now, because the pages it's read from may be in the arena. If it
// can't be read, it's left to be read (and fail) later, like it would be
// without the arena.
fn (v Value) detached() Value {
	if v.is_large {
		mut lv := v.large_value()
		s := lv.load() or { return v }
		return Value{
			typ: v.typ
			v:   InternalValue{
				string_value: box_string(s)
			}
		}
	}
	mut iv := v.v
	unsafe {
		match v.typ.typ {
			.is_varchar, .is_character, .is_clob, .is_binary, .is_varbinary, .is_blob {
				if !isnil(iv.string_value) {
					iv.string_value = box_string((&StringBox(iv.string_value)).s)
				}
			}
			.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
			.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
				if !isnil(iv.time_value) {
					iv.time_value = box_time(*(&Time(iv.time_value)))
				}
			}
			.is_decimal, .is_numeric {
				if !isnil(iv.numeric_value) {
					iv.numeric_value = box_numeric(*(&Numeric(iv.numeric_value)))
				}
			}
			.is_decfloat {
				if !isnil(iv.decfloat_value) {
					iv.decfloat_value = box_decfloat(*(&DecFloat(iv.decfloat_value)))
				}
			}
			else {}
		}
	}
	return Value{
		typ:     v.typ
		is_null: v.is_null
		v:       iv
	}
}

// scratch_arena_begin starts a scratch arena while the statement's arena is
// running (it's nil otherwise), such as for reading a virtual table (see
// VirtualTableOperation.execute). It's released once what it returns is copied
// out of it (see detached_rows), so work that's repeated for each row of a
// query (a virtual table in a correlated subquery) doesn't keep everything it
// allocated until the statement ends. The arenas are reused, one for each
// level of nesting.
//
// A subquery can't have one: the closures it makes are released when the
// statement ends (see Connection.run_frame), after its arena.
fn (mut c Connection) scratch_arena_begin() voidptr {
	if isnil(c.arena) || !arena.active() {
		return unsafe { nil }
	}
	mut h := unsafe { nil }
	$if vsql_arena_debug ? {
		h = unsafe { v_arena_new(0) }
	} $else {
		if c.scratch_depth >= c.scratch_arenas.len {
			ph := arena_pause()
			free_when_grown(mut c.scratch_arenas)
			c.scratch_arenas << voidptr(0)
			arena_resume(ph)
		}
		if isnil(c.scratch_arenas[c.scratch_depth]) {
			c.scratch_arenas[c.scratch_depth] = unsafe { v_arena_new(0) }
		}
		h = c.scratch_arenas[c.scratch_depth]
	}
	c.scratch_depth++
	ph := arena_pause()
	free_when_grown(mut c.scratch_closures)
	c.scratch_closures << tracked_closures(&c.lifetime)
	arena_resume(ph)
	unsafe { v_arena_push(h) }
	return h
}

// scratch_arena_pop stops allocating from a scratch arena, so that what it
// returns can be copied out of it (see scratch_arena_begin).
fn (mut c Connection) scratch_arena_pop(h voidptr) {
	if !isnil(h) {
		unsafe { v_arena_pop(h) }
	}
}

// scratch_arena_release releases the memory of a scratch arena (it must be
// popped).
fn (mut c Connection) scratch_arena_release(h voidptr) {
	if isnil(h) {
		return
	}
	c.scratch_depth--
	ph := arena_pause()
	closures := c.scratch_closures.pop()
	arena_resume(ph)

	// The closures made while it was pushed (by a virtual table that compiles
	// expressions) are released when the statement ends (see
	// Connection.run_frame), so the arena is kept until then.
	if tracked_closures(&c.lifetime) > closures {
		ah := arena_pause()
		free_when_grown(mut c.deferred_arenas)
		c.deferred_arenas << h
		arena_resume(ah)
		$if !vsql_arena_debug ? {
			c.scratch_arenas[c.scratch_depth] = unsafe { nil }
		}
		return
	}
	$if vsql_arena_debug ? {
		unsafe { v_arena_free(h) }
	} $else {
		unsafe { v_arena_reset(h) }
	}
}

// ClosureLifetimeStateView is the start of builtin.closure's
// ClosureLifetimeState, which is private, so that tracked_closures can count
// its records. It must be kept in step with V (it's only for the prototype).
struct ClosureLifetimeStateView {
	owner_thread     u64
	active           bool
	disposed         bool
	suspended        int
	frame_start      int
	frame_gen        u64
	generation       u64
	frame_generation u64
	records          []u8
}

// tracked_closures is the number of closures that lifetime will release.
fn tracked_closures(lifetime &closure.Lifetime) int {
	state := unsafe { *(&voidptr(lifetime)) }
	if isnil(state) {
		return 0
	}
	return unsafe { (&ClosureLifetimeStateView(state)).records.len }
}

// detached_rows is a copy of rows that doesn't point into the arena h (see
// Row.detached), or rows when there's no arena.
fn detached_rows(h voidptr, rows []Row) []Row {
	if isnil(h) {
		return rows
	}
	mut copies := []Row{cap: rows.len}
	for i in 0 .. rows.len {
		copies << rows[i].detached()
	}
	return copies
}

// chunk_arena_begin pushes an arena for writing one chunk of a large value
// (see Storage.write_large_value), when a statement arena is running.
// chunk_arena_end pops it, and releases it when ok (an error may point into
// it, so it's then only released by the next chunk that's written).
fn (mut f Storage) chunk_arena_begin() voidptr {
	if !arena.active() {
		return unsafe { nil }
	}
	$if vsql_arena_debug ? {
		h := unsafe { v_arena_new(0) }
		unsafe { v_arena_push(h) }
		return h
	} $else {
		if isnil(f.chunk_arena) {
			ph := arena_pause()
			f.chunk_arena = unsafe { v_arena_new(0) }
			arena_resume(ph)
		}
		unsafe { v_arena_push(f.chunk_arena) }
		return f.chunk_arena
	}
}

fn (mut f Storage) chunk_arena_end(h voidptr, ok bool) {
	if isnil(h) {
		return
	}
	unsafe { v_arena_pop(h) }
	if !ok {
		return
	}
	$if vsql_arena_debug ? {
		unsafe { v_arena_free(h) }
	} $else {
		unsafe { v_arena_reset(h) }
	}
}

// definitions_begin pauses the statement's arena (see arena_pause) and pushes
// the catalog's definitions arena, so that the tables, views, schemas and
// indexes that it loads or changes (and the pages that store them) live until
// the connection is closed (see arena_close). They're shared by so many copies
// (plans, closures, the statement cache and the snapshot of a statement) that
// they're never freed one at a time. A definition that's replaced (by DDL, or
// by reloading the schema) is only freed when the connection is closed.
// definitions_end pops it, and resumes the arenas that were paused.
fn (mut f Storage) definitions_begin() voidptr {
	h := arena_pause()
	if isnil(f.definitions_arena) {
		f.definitions_arena = unsafe { v_arena_new(0) }
	}
	unsafe { v_arena_push(f.definitions_arena) }
	return h
}

fn (mut f Storage) definitions_end(h voidptr) {
	unsafe { v_arena_pop(f.definitions_arena) }
	arena_resume(h)
}

// free_heap frees what the storage keeps on the heap (rather than in an arena)
// when the connection is closed: the pages of an in-memory database, and the
// pages, keys and sequences of the current transaction and statement. Like
// Connection.arena_close, it frees each one explicitly, because -autofree
// doesn't free what it doesn't own (and Btree has an empty free method).
@[manualfree]
fn (mut f Storage) free_heap() {
	$if autofree {
		if mut f.btree.pager is MemoryPager {
			f.btree.pager.free_pages()
		}
		if f.undo != unsafe { nil } {
			// free() frees each entry (and its object) as well.
			unsafe {
				f.undo.entries.free()
				free(f.undo)
			}
		}
		f.snapshot.free_saved()
		f.free_file_pager()
		free_sequence_values(mut f.sequence_values)
		unsafe { f.transaction_snapshot.active.free() }
		unsafe {
			free_map(&f.log.synced_pages)
			free_map(&f.log.unsynced_pages)
			// set_header gave the header its own copy of reserved.
			f.header.reserved.free()
			free_map(&f.btree.written_pages)
			free_map(&f.btree.written_keys)
			free_map(&f.transaction_pages)
			free_map(&f.transaction_keys)
			free_map(&f.constraint_modes)
			free_map(&f.deferred_checks)
		}
	}
}

// free_file_pager frees the file pager (with -autofree), if there is one.
fn (mut f Storage) free_file_pager() {
	$if autofree {
		if f.file_pager != unsafe { nil } {
			f.file_pager.free_all()
			f.file_pager = unsafe { nil }
		}
	}
}

// free_all frees a file pager and its pages when its catalog is closed (with
// -autofree). The pages of each map are copies (see committed and store_page).
fn (mut p FilePager) free_all() {
	p.free_retired()
	for _, mut data in p.dirty {
		unsafe { data.free() }
	}
	for _, mut data in p.cache {
		unsafe { data.free() }
	}
	for _, mut data in p.undo {
		unsafe { data.free() }
	}
	unsafe {
		free_map(&p.dirty)
		free_map(&p.cache)
		free_map(&p.undo)
		free_map(&p.undo_new)
		p.cache_order.free()
		p.retired.free()
		free(p)
	}
}

// free_pages frees the pages of an in-memory database and the pager itself,
// see Storage.free_heap.
@[manualfree]
fn (mut p MemoryPager) free_pages() {
	for i in 0 .. p.pages.len {
		unsafe { p.pages[i].data.free() }
	}
	unsafe { p.pages.free() }
	for _, page in p.dirty {
		unsafe { page.data.free() }
	}
	unsafe {
		free_map(&p.dirty)
		free(p)
	}
}

// chunk_arena_free frees the arena of chunk_arena_begin, when the storage is
// closed.
fn (mut f Storage) chunk_arena_free() {
	if !isnil(f.chunk_arena) {
		unsafe { v_arena_free(f.chunk_arena) }
		f.chunk_arena = unsafe { nil }
	}
}

// in_current_arena is true if p is memory of the arena that's being allocated
// from, so a copy of it would live exactly as long as it does (see
// own_string).
fn in_current_arena(p voidptr) bool {
	h := unsafe { v_arena_current() }
	return !isnil(h) && unsafe { v_arena_owns(h, p) }
}

// arena_close frees every arena that the connection keeps between statements,
// when it's closed (unless it's closed by a statement that's running).
//
// Everything else that the connection has is freed first (with -autofree),
// while the arenas that some of it points into still exist: free() leaves the
// memory of an arena alone, but it can't tell once the arena is gone.
@[manualfree]
fn (mut c Connection) arena_close() {
	if !isnil(c.arena) {
		return
	}
	mut handles := []voidptr{}
	free_when_grown(mut handles)
	handles << c.arena_kept
	handles << c.setup_arena
	handles << c.scratch_arenas
	handles << c.deferred_arenas
	cached := c.statement_cache.arena_handles()
	handles << cached
	unsafe { cached.free() }
	for i in 0 .. c.savepoints.len {
		handles << c.savepoints[i].arena
	}
	handles << c.error_arena
	handles << c.warnings_arena
	handles << c.last_vacuum_arena
	handles << c.last_vacuum_analyze_arena
	for _, cursor in c.cursors {
		handles << cursor.arena
		handles << cursor.rows_arena
	}
	for _, catalog in c.catalogs {
		handles << catalog.storage.chunk_arena
		handles << catalog.storage.definitions_arena
		handles << catalog.storage.checks_arena
	}
	$if autofree {
		for _, mut catalog in c.catalogs {
			catalog.storage.free_heap()
			unsafe { free(catalog) }
		}
		// Only what's kept on the heap between statements is freed: the rest of
		// the connection is in its arenas, and some of it points into the
		// arenas of statements that have ended. c.free() would do nothing
		// anyway, because -autofree only frees a value that's owned by the
		// function. The maps are freed with free_map, because map.free() makes
		// a new (empty) map after freeing it.
		c.clear_collected_columns()
		c.clear_direct_query_headers()
		unsafe {
			// Each is a constant, in the connection's arena, or a copy that
			// set_current_names made.
			c.current_catalog.free()
			c.current_schema.free()
			free_map(&c.cursors)
			free_map(&c.collected_columns)
			free_map(&c.correlated_columns)
			free_map(&c.direct_query_headers)
			free_map(&c.catalogs)
			free_map(&c.row_sequence_values)
			free_map(&c.statement_cache.slot_of)
			c.savepoints.free()
			c.scratch_arenas.free()
			c.scratch_closures.free()
			c.deferred_arenas.free()
			c.statement_cache.slots.free()
			// Each scope is in the arena of a statement (see
			// push_subquery_scope).
			c.subquery_scopes.free()
			// What the warnings have is in warnings_arena (see push_warning).
			c.warnings.free()
		}
	}
	for h in handles {
		arena_free_handle(h)
	}
	unsafe { handles.free() }
}
