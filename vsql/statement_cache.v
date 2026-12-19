// statement_cache.v keeps the statements that a connection parsed, by their
// text. Thus vsql does not parse a statement again when it runs again.

module vsql

// statement_cache_size is the most statements that a connection keeps parsed.
const statement_cache_size = 256

// statement_cache_max_length is the maximum length (in bytes) of the text of a
// statement that the cache keeps. A longer statement does not usually run
// again, and it uses more memory.
const statement_cache_max_length = 4096

// A ParsedStmt is the result of parse_sql for the text of a statement. It
// depends only on the text (not on the schema, the connection or values), so
// it never becomes incorrect. vsql still makes the plan, which depends on the
// schema, each time that the statement runs.
//
// All of the PreparedStmts from the same text use the same statement. This is
// safe, because vsql does not change a statement after it parses it (a
// PreparedStmt can already run many times).
struct ParsedStmt {
	// plan_id identifies the statement in the PlanCache. It is 0 when the
	// statement is too long for the cache.
	plan_id            u64
	stmt               Stmt
	explain            bool
	writes             bool
	dynamic_parameters int
	features           []string
	// ast_boxes are the nodes of stmt on the heap (see AstBoxes).
	ast_boxes &AstBoxes = unsafe { nil }
}

// A StatementSlot is one entry of a StatementCache. find sets used each time
// that it finds the entry (see StatementCache.add).
struct StatementSlot {
	sql_stmt string
	parsed   ParsedStmt
	// arena is the arena the statement was parsed in, if any (see
	// cache_arena_begin), which is freed when the slot is replaced.
	arena voidptr
mut:
	used bool
}

// A StatementCache keeps a maximum of statement_cache_size ParsedStmts, by
// their text. When it is full, the CLOCK algorithm selects the slot to replace.
// The hand goes past each slot that a statement used after the last time that
// the hand passed it, and clears used. Thus statements that run frequently stay
// in the cache, even when many statements run only once (for example,
// statements with different literal values).
struct StatementCache {
mut:
	slot_of map[string]int
	slots   []StatementSlot
	hand    int
}

fn (mut c StatementCache) find(sql_stmt string) ?ParsedStmt {
	i := c.slot_of[sql_stmt] or { return none }
	c.slots[i].used = true

	return c.slots[i].parsed
}

@[manualfree]
fn (mut c StatementCache) add(sql_stmt string, parsed &ParsedStmt, arena voidptr) {
	if sql_stmt.len > statement_cache_max_length {
		return
	}
	// The slot is a user of the nodes of the statement, until it is replaced.
	acquire_ast_boxes(parsed.ast_boxes)
	// With -d vsql_arena, vsql caches only a statement that it parsed in an
	// arena of its own (see cache_arena_begin). Then a removal frees all of the
	// statement.
	$if vsql_arena ? {
		if isnil(arena) {
			return
		}
	}

	// The copies are made in the statement's own arena, if it has one, so
	// they are freed with it (see cache_arena_begin).
	arena_resume(arena)
	slot := StatementSlot{
		sql_stmt: own_string(sql_stmt)
		parsed:   own_copy(parsed)
		arena:    arena
	}
	cache_arena_end(arena)
	if c.slots.len < statement_cache_size {
		c.slot_of[sql_stmt] = c.slots.len
		c.slots << slot
		return
	}

	for c.slots[c.hand].used {
		c.slots[c.hand].used = false
		c.hand = (c.hand + 1) % c.slots.len
	}
	c.slot_of.delete(c.slots[c.hand].sql_stmt)
	arena_free_handle(c.slots[c.hand].arena)
	release_ast_boxes(c.slots[c.hand].parsed.ast_boxes)
	c.slot_of[sql_stmt] = c.hand
	// The slot is moved, since -autofree would clone it.
	unsafe { vmemcpy(&c.slots[c.hand], &slot, int(sizeof(StatementSlot))) }
	c.hand = (c.hand + 1) % c.slots.len
}

// arena_handles is the arena of each statement in the cache, for
// Connection.arena_close.
fn (c &StatementCache) arena_handles() []voidptr {
	mut handles := []voidptr{cap: c.slots.len}
	for i in 0 .. c.slots.len {
		handles << c.slots[i].arena
	}
	return handles
}
