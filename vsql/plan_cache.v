// plan_cache.v keeps the plans of queries (and of searched UPDATE and DELETE
// statements), so that a query that runs again does not make its plan again.

module vsql

import builtin.closure

// plan_cache_size is the most plans that a connection keeps.
const plan_cache_size = 64

// A ParamBox has the values of the dynamic parameters of a cached plan. A
// plan that vsql keeps reads its parameters from the box, not from the values
// that it was made with. Each time that the plan runs again, vsql puts the new
// values in the box.
@[heap]
struct ParamBox {
mut:
	// values has the value of each parameter, in the order of slots. names
	// gives the slot of each parameter name. A parameter in the plan reads its
	// value from its slot, which is faster than a search by name.
	values []Value
	names  map[string]int
	// reads is the number of times that a parameter was read. If vsql reads a
	// parameter while it makes the plan, the plan depends on its value, and
	// vsql cannot keep it.
	reads int
}

// A CachedPlan is a plan that a PlanCache keeps. Each one has a frame of
// PlanCache.lifetime with the closures of the plan.
@[heap]
struct CachedPlan {
	key string
mut:
	// plan is none when the statement cannot use a kept plan (see
	// PlanCache.uncacheable), or the statement failed before vsql made the
	// plan, or the schema changed.
	plan        ?&Plan
	box         &ParamBox = unsafe { nil }
	versions    string
	uncacheable bool
}

// A PlanCache keeps the plans of the queries that a connection runs. The key
// of a plan is the statement, the types of its parameters, and the current
// catalog and schema.
// A plan is correct only for the schema that it was made with. Thus, vsql
// also keeps the versions of the schemas (see versions) and makes the plan
// again when they change.
//
// The closures of a plan must stay after the statement ends. Thus, the first
// time that a query runs, it runs in a frame of lifetime (not of
// Connection.lifetime). Each plan has one frame, in the order of plans. When
// there are more than plan_cache_size plans, vsql releases the oldest frames.
struct PlanCache {
mut:
	lifetime closure.Lifetime
	plans    []&CachedPlan
	// oldest is the position of the oldest plan when there are plan_cache_size
	// plans. The next plan replaces it.
	oldest int
	// memories own the plans, in the same order. Each one has the CachedPlan, its
	// box, its plan and its subplans.
	memories []PlanMemory
	by_key   map[string]&CachedPlan
	// next_id is the last ParsedStmt.plan_id.
	next_id u64
	// epoch increases when something that is not in the schema changes how vsql
	// makes a plan, such as a new function or catalog.
	epoch u64
	// key is the key of the query that runs now, or '' when it cannot use the
	// cache. building is true if it runs in a frame of lifetime. built is the
	// plan that it made then.
	key      string
	building bool
	built    ?&CachedPlan
	// box is the box of the plan that vsql makes now, or nil.
	box &ParamBox = unsafe { nil }
	// running is the box of the kept plan that runs now, or nil. A part of the
	// plan that compiles while it runs (such as the rows of VALUES) reads the
	// values of the parameters from it. It does not use the values that the
	// plan was made with.
	running &ParamBox = unsafe { nil }
	// running_plan is the kept plan that cached_plan returned last, or nil.
	running_plan &Plan = unsafe { nil }
	// generation increases each time a kept plan runs, see BoundExpr.fold.
	generation u64
}

// plan_cache_key is the key of a query in the PlanCache, or '' if it cannot use
// the cache.
fn (mut c Connection) plan_cache_key(p &PreparedStmt, params map[string]Value) string {
	if p.plan_id == 0 || p.explain || p.writes || c.flagging
		|| !c.optimization_enabled(optimization_kept_plan) {
		return ''
	}
	// The plan of a searched UPDATE or DELETE reads the rows that it changes. A
	// positioned UPDATE or DELETE (CURRENT OF a cursor) is a different
	// statement, which does not use the cache.
	if p.stmt !is QueryExpression && p.stmt !is UpdateStatementSearched
		&& p.stmt !is DeleteStatementSearched {
		return ''
	}

	mut key := '${p.plan_id} ${c.plan_cache.epoch} ${c.name_scope.catalog}.${c.name_scope.schema} ${c.disabled_optimizations_key()}'
	mut names := params.keys()
	names.sort()
	for name in names {
		value := params[name] or { continue }
		key += ' ${name}:${value.typ}:${value.is_null}'
	}

	return key
}

// schema_versions identifies the schemas that the connection can see now.
fn (c Connection) schema_versions() string {
	mut versions := ''
	for name, catalog in c.catalogs {
		versions += '${name}:${catalog.storage.header.schema_version}:${catalog.storage.schema_loads} '
	}

	return versions
}

// start_frame sets the key of the query that runs now. It is building if the
// query must run in a frame of lifetime, so that vsql can keep its plan.
fn (mut c Connection) start_plan_frame(p &PreparedStmt, params map[string]Value) {
	c.plan_cache.key = ''
	c.plan_cache.built = none
	c.plan_cache.building = false
	if p == unsafe { nil } || c.frame_describe != none {
		return
	}
	c.plan_cache.key = c.plan_cache_key(p, params)
	if c.plan_cache.key == '' {
		return
	}

	if cached := c.plan_cache.by_key[c.plan_cache.key] {
		if cached.plan != none || cached.uncacheable {
			return
		}
	}

	c.plan_cache.building = true
}

// end_plan_frame keeps the plan that the frame of lifetime made. ran is false
// if the frame did not run, then the frame does not exist.
fn (mut c Connection) end_plan_frame(ran bool) {
	c.plan_cache.key = ''
	c.plan_cache.building = false
	if !ran {
		return
	}

	cached := c.plan_cache.built or {
		c.own(&CachedPlan{
			key: ''
		})
	}
	c.plan_cache.built = none
	mut position := c.plan_cache.plans.len
	if position < plan_cache_size {
		c.plan_cache.plans << cached
		c.plan_cache.memories << PlanMemory{}
	} else {
		// reclaim fails only on a different thread or in a frame. The frame of
		// the plan ran on this thread, and it ended. If reclaim fails, the
		// old frames stay, which uses more memory but is safe.
		c.plan_cache.lifetime.reclaim(plan_cache_size) or {}
		position = c.plan_cache.oldest
		c.plan_cache.oldest = (position + 1) % plan_cache_size
		old := c.plan_cache.plans[position]
		if found := c.plan_cache.by_key[old.key] {
			if voidptr(found) == voidptr(old) {
				c.plan_cache.by_key.delete(old.key)
			}
		}
		c.released_memories << take(mut c.plan_cache.memories[position])
		c.plan_cache.plans[position] = cached
	}
	// The kept plan runs again, so the cache owns it, not the statement.
	c.plan_cache.memories[position] = take(mut c.memory)
	if cached.key != '' {
		c.plan_cache.by_key[cached.key] = cached
	}
}

// reset_plan_cache forgets all of the plans. It is used when lifetime cannot
// run a frame. This occurs when a different thread uses the connection, or when
// a statement of a different connection runs on this thread. Only the thread that made lifetime
// can release the closures of the plans.
fn (mut c Connection) reset_plan_cache() {
	c.plan_cache.lifetime.dispose() or {}
	c.plan_cache.lifetime = closure.new_lifetime()
	for i in 0 .. c.plan_cache.memories.len {
		c.released_memories << take(mut c.plan_cache.memories[i])
	}
	c.plan_cache.memories = []
	c.plan_cache.plans = []
	c.plan_cache.oldest = 0
	c.plan_cache.by_key = map[string]&CachedPlan{}
}

// kept_plan_id is the PlanId of PlanCache.running_plan. The statement does not
// own a kept plan, so the plan has no position in its plans.
const kept_plan_id = PlanId(-1)

// cached_plan returns the plan of a query, or of the rows that a searched
// UPDATE or DELETE changes. It is the kept plan, if it is correct for the
// schema now. If not, vsql makes the plan. It keeps the plan if it runs in a
// frame of lifetime, and the plan does not depend on the values of the
// parameters. The caller must set PlanCache.running back to the value that it
// had before (see kept_plan_scope).
fn (mut conn Connection) cached_plan(stmt Stmt, params map[string]Value) !PlanId {
	key := conn.plan_cache.key
	if key == '' {
		return create_plan(stmt, params, mut conn)!
	}
	conn.plan_cache.key = ''

	versions := conn.schema_versions()
	if mut cached := conn.plan_cache.by_key[key] {
		if mut plan := cached.plan {
			if cached.versions == versions {
				for _, value in params {
					if !value.is_null && value.typ.typ in [.is_character, .is_varchar] {
						check_noncharacters(value.string_value())!
					}
				}
				cached.box.fill(params)
				conn.plan_cache.generation++
				conn.plan_cache.running = cached.box
				plan.reset_stats()

				plan.kept = true
				conn.plan_cache.running_plan = plan

				return kept_plan_id
			}
			cached.plan = none
		}
	}

	if !conn.plan_cache.building {
		return create_plan(stmt, params, mut conn)!
	}

	mut box := conn.own(&ParamBox{})
	box.fill(params)
	warnings := conn.warning_count
	conn.plan_cache.box = box
	plan_id := create_plan(stmt, params, mut conn) or {
		conn.plan_cache.box = unsafe { nil }
		return err
	}
	plan := conn.plan(plan_id)
	conn.plan_cache.box = unsafe { nil }
	conn.plan_cache.generation++

	uncacheable := box.reads > 0 || conn.warning_count != warnings
	conn.plan_cache.built = conn.own(&CachedPlan{
		key:         key
		plan:        if uncacheable { none } else { plan }
		box:         box
		versions:    versions
		uncacheable: uncacheable
	})

	return plan_id
}

// fill puts the values of params in the box. A parameter that does not have a
// slot gets the next slot.
fn (mut box ParamBox) fill(params map[string]Value) {
	for name, value in params {
		box.values[box.slot(name, value)] = value
	}
}

// slot returns the slot of the parameter name. If it does not have one, it
// gets the next slot, with the value.
fn (mut box ParamBox) slot(name string, value Value) int {
	if slot := box.names[name] {
		return slot
	}

	box.names[name] = box.values.len
	box.values << value
	return box.values.len - 1
}

// reset_stats clears the stats of each step of p (see StepStats). A kept plan
// runs again with the same operations, so its stats are only of the run that
// starts now.
fn (p Plan) reset_stats() {
	for _, subplan in p.subplans {
		subplan.reset_stats()
	}
	for operation in p.operations {
		mut stats := operation.step_stats()
		unsafe {
			*stats = StepStats{}
		}
		if operation is JoinOperation {
			mut build_stats := operation.build_step_stats()
			unsafe {
				*build_stats = StepStats{}
			}
		}
	}
}

// integer_width is the number of bytes of an integer type, or 0 for a different
// type.
fn integer_width(typ SQLType) int {
	return match typ {
		.is_smallint { 2 }
		.is_integer { 4 }
		.is_bigint { 8 }
		else { 0 }
	}
}

// kept_plan_scope starts a statement that can use a kept plan (see
// cached_plan). A statement that a different statement runs (such as a
// function) has its own parameters, so the box of the kept plan is only for
// this statement. The caller must give the result to end_kept_plan_scope when
// the statement ends.
fn (mut conn Connection) kept_plan_scope() &ParamBox {
	outer_running := conn.plan_cache.running
	conn.plan_cache.running = unsafe { nil }

	return outer_running
}

// end_kept_plan_scope ends a statement that kept_plan_scope started.
fn (mut conn Connection) end_kept_plan_scope(outer_running &ParamBox) {
	conn.plan_cache.running = outer_running
}
