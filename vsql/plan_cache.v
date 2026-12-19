// plan_cache.v keeps the plans of queries, so that a query that runs again
// does not make its plan again.

module vsql

import builtin.closure
import strings

// plan_cache_size is the most plans that a connection keeps.
const plan_cache_size = 64

// A ParamBox has the values of the dynamic parameters of a cached plan. A
// plan that vsql keeps reads its parameters from the box, not from the values
// that it was made with. Each time that the plan runs again, vsql puts the new
// values in the box.
@[heap]
struct ParamBox {
mut:
	values map[string]Value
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
	// subquery_plans are the plans of the subqueries that the frame made (see
	// own_subquery_plan). The closures of the frame use them, so vsql frees
	// them when it releases the frame (see free_cached_subquery_plans).
	subquery_plans []&Plan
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
	// generation increases each time a kept plan runs, see BoundExpr.fold.
	generation u64
	// explain_operations are the operations of the kept plan that
	// last_explain borrows (see set_borrowed_last_explain), or nil. A plan
	// that the cache forgets is not freed while last_explain shows it.
	explain_operations voidptr
}

// plan_cache_key is the key of a query in the PlanCache, or '' if it cannot use
// the cache.
fn (mut c Connection) plan_cache_key(p &PreparedStmt, params map[string]Value) string {
	if p.plan_id == 0 || p.explain || p.writes || c.flagging {
		return ''
	}
	if p.stmt !is QueryExpression {
		return ''
	}

	// A builder, because -autofree does not free the string that "+="
	// replaces.
	mut sb := strings.new_builder(64)
	sb.write_decimal(i64(p.plan_id))
	sb.write_u8(` `)
	sb.write_decimal(i64(c.plan_cache.epoch))
	sb.write_u8(` `)
	sb.write_string(c.current_catalog)
	sb.write_u8(`.`)
	sb.write_string(c.current_schema)
	mut names := params.keys()
	names.sort()
	for name in names {
		value := params[name] or { continue }
		// A local, because -autofree does not free a call result that is an
		// argument.
		typ := value.typ.str()
		sb.write_u8(` `)
		sb.write_string(name)
		sb.write_u8(`:`)
		sb.write_string(typ)
		sb.write_string(if value.is_null { ':true' } else { ':false' })
	}

	return builder_string(mut sb)
}

// clear_key sets key to ''. -autofree does not free the string that an
// assignment to a field replaces, so it frees the old key first.
fn (mut c PlanCache) clear_key() {
	$if autofree {
		$if !vsql_arena ? {
			if c.key != '' {
				unsafe { c.key.free() }
			}
		}
	}
	c.key = ''
}

// schema_versions identifies the schemas that the connection can see now.
fn (c Connection) schema_versions() string {
	// A builder, because -autofree does not free the string that "+="
	// replaces.
	mut sb := strings.new_builder(32)
	for name, catalog in c.catalogs {
		sb.write_string(name)
		sb.write_u8(`:`)
		sb.write_decimal(i64(catalog.storage.header.schema_version))
		sb.write_u8(`:`)
		sb.write_decimal(i64(catalog.storage.schema_loads))
		sb.write_u8(` `)
	}

	return builder_string(mut sb)
}

// start_frame sets the key of the query that runs now. It is building if the
// query must run in a frame of lifetime, so that vsql can keep its plan.
fn (mut c Connection) start_plan_frame(p &PreparedStmt, params map[string]Value) {
	c.plan_cache.clear_key()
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
	c.plan_cache.clear_key()
	c.plan_cache.building = false
	if !ran {
		return
	}

	mut cached := c.plan_cache.built or {
		&CachedPlan{
			key: ''
		}
	}
	c.plan_cache.built = none
	// The kept plan owns the plans of its subqueries, not the statement.
	cached.subquery_plans << c.subquery_plans
	c.subquery_plans.clear()
	c.plan_cache.plans << cached
	if cached.key != '' {
		c.plan_cache.by_key[cached.key] = cached
	}

	if c.plan_cache.plans.len > plan_cache_size {
		// reclaim fails only on a different thread or in a frame. The frame of
		// the plan ran on this thread, and it ended. If reclaim fails, the
		// old frames stay, which uses more memory but is safe.
		mut reclaimed := true
		c.plan_cache.lifetime.reclaim(plan_cache_size) or { reclaimed = false }
		for old in c.plan_cache.plans[..c.plan_cache.plans.len - plan_cache_size] {
			if reclaimed {
				free_cached_subquery_plans(old)
			}
			if found := c.plan_cache.by_key[old.key] {
				if voidptr(found) == voidptr(old) {
					c.plan_cache.by_key.delete(old.key)
				}
			}
			// The cache is the only owner of the plan when its frame is
			// released, except when last_explain borrows it (see
			// set_borrowed_last_explain). That plan then moves to
			// explain_plans, which frees it after a different plan replaces it
			// (as in cached_plan).
			if reclaimed {
				if c.shows_cached_plan(old) {
					$if autofree {
						$if !vsql_arena ? {
							if plan := old.plan {
								c.plan_cache.explain_operations = unsafe { nil }
								c.explain_plans << plan
							}
							mut owner := unsafe { old }
							owner.plan = none
						}
					}
				}
				free_cached_plan(old)
			}
		}
		c.plan_cache.plans = c.plan_cache.plans[c.plan_cache.plans.len - plan_cache_size..].clone()
	}
}

// shows_cached_plan is true if last_explain is the kept plan of cached. It
// compares the operations, because last_explain has a copy of the plan (see
// PlanCache.explain_operations).
fn (c &Connection) shows_cached_plan(cached &CachedPlan) bool {
	if plan := cached.plan {
		return c.plan_cache.explain_operations == plan.operations.data
	}

	return false
}

// free_cached_subquery_plans frees the plans of the subqueries of cached, after
// vsql released its frame (see CachedPlan.subquery_plans).
@[manualfree]
fn free_cached_subquery_plans(cached &CachedPlan) {
	$if autofree {
		$if !vsql_arena ? {
			mut owner := unsafe { cached }
			for plan in owner.subquery_plans {
				free_plan(plan)
			}
			owner.subquery_plans.clear()
		}
	}
}

// free_cached_plan frees the kept plan of cached, its box (which has its own
// copy of the values) and cached, after vsql released its frame.
@[manualfree]
fn free_cached_plan(cached &CachedPlan) {
	$if autofree {
		$if !vsql_arena ? {
			mut owner := unsafe { cached }
			if plan := owner.plan {
				free_plan(plan)
			}
			unsafe {
				owner.key.free()
				owner.versions.free()
				owner.subquery_plans.free()
				if !isnil(owner.box) {
					drop_param_box(owner.box)
					free(owner.box)
				}
				free(cached)
			}
		}
	}
}

// drop_param_box frees the values of box, but not box. owned is a copy that the
// function owns, so -autofree frees each of its fields at the end.
fn drop_param_box(box &ParamBox) {
	owned := unsafe { *box }
	_ = owned
}

// reset_plan_cache forgets all of the plans. It is used when lifetime cannot
// run a frame (a different thread uses the connection). Then the closures of
// the plans are not released.
fn (mut c Connection) reset_plan_cache() {
	c.plan_cache.lifetime = closure.new_lifetime()
	c.plan_cache.plans = []
	c.plan_cache.by_key = map[string]&CachedPlan{}
}

// cached_plan returns the plan of a query. It is the kept plan, if it is
// correct for the schema now. If not, vsql makes the plan. It keeps the plan
// if it runs in a frame of lifetime, and the plan does not depend on the
// values of the parameters. The bool is true if the cache keeps the plan, so
// the caller only borrows it.
fn (mut conn Connection) cached_plan(stmt QueryExpression, params map[string]Value) !(Plan, bool) {
	key := conn.plan_cache.key
	if key == '' {
		return create_plan(stmt, params, mut conn)!, false
	}
	conn.plan_cache.clear_key()

	versions := conn.schema_versions()
	if mut cached := conn.plan_cache.by_key[key] {
		if mut plan := cached.plan {
			if cached.versions == versions {
				for _, value in params {
					if !value.is_null && value.typ.typ in [.is_character, .is_varchar] {
						check_noncharacters(value.string_value())!
					}
				}
				// The box owns a copy of the values. -autofree does not free
				// the copy that an assignment through a reference replaces.
				$if autofree {
					$if !vsql_arena ? {
						if !isnil(cached.box) {
							drop_param_box(cached.box)
						}
					}
				}
				cached.box.values = params
				conn.plan_cache.generation++
				conn.plan_cache.running = cached.box
				plan.reset_stats()

				// The cache keeps the plan, and the statement borrows it.
				return unsafe { *plan }, true
			}
			// The schema changed, so the plan never runs again. An assignment
			// to a field through a reference does not free the old value. The
			// closures of the plan stay in its frame until vsql reclaims it
			// (see end_plan_frame). If last_explain borrows the plan, it moves
			// to explain_plans, which frees it after a different plan replaces
			// it (see free_explain_plans).
			$if autofree {
				$if !vsql_arena ? {
					if conn.shows_cached_plan(cached) {
						conn.plan_cache.explain_operations = unsafe { nil }
						conn.explain_plans << plan
					} else {
						free_plan(plan)
					}
				}
			}
			cached.plan = none
		}
	}

	if !conn.plan_cache.building {
		return create_plan(stmt, params, mut conn)!, false
	}

	mut box := &ParamBox{
		values: params
	}
	warnings := conn.warning_count
	conn.plan_cache.box = box
	plan := create_plan(stmt, params, mut conn) or {
		conn.plan_cache.box = unsafe { nil }
		// Nothing keeps the box of a plan that vsql cannot make.
		$if autofree {
			$if !vsql_arena ? {
				drop_param_box(box)
				unsafe { free(box) }
			}
		}
		return err
	}
	conn.plan_cache.box = unsafe { nil }
	conn.plan_cache.generation++

	uncacheable := box.reads > 0 || conn.warning_count != warnings
	// The copy is only made when the cache keeps it. Nothing frees it if not.
	mut kept := ?&Plan(none)
	if !uncacheable {
		kept = &Plan{
			...plan
		}
	}
	conn.plan_cache.built = &CachedPlan{
		key:         key
		plan:        kept
		box:         box
		versions:    versions
		uncacheable: uncacheable
	}

	return plan, !uncacheable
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
