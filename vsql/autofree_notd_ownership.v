module vsql

// Without -autofree, the garbage collector frees everything, so these
// functions do nothing (see autofree_d_ownership.v).

fn (mut p Parser) box[T](v T) &T {
	return new_ref(v)
}

fn box_in[T](mut boxes AstBoxes, v T) &T {
	return new_ref(v)
}

fn box_result_in[T](mut boxes AstBoxes, v T) &T {
	return new_ref(v)
}

fn (mut p Parser) box_result[T](v T) &T {
	return new_ref(v)
}

fn (mut conn Connection) plan_ref[T](v T) &T {
	return new_ref(v)
}

@[unsafe]
fn new_ast_boxes() &AstBoxes {
	return unsafe { nil }
}

fn (mut p Plan) adopt_ast_boxes(boxes &AstBoxes) {}

fn acquire_ast_boxes(boxes &AstBoxes) {}

fn release_ast_boxes(boxes &AstBoxes) {}

fn release_unused_ast_boxes(boxes &AstBoxes) {}

fn free_ast_boxes(boxes &AstBoxes) {}

fn free_table(table &Table) {}

fn drop_value_expression(e &ValueExpression) {}

fn free_subquery_box(box &SubqueryPlan) {}

fn drop_with_lookup(l &WithLookup) {}

fn (mut p Plan) free_owned() {}

fn (mut p Btree) free_owned() {}

fn (mut p MemoryPager) free_pages() {}

fn (mut p FilePager) free_retired() {}

fn free_object_copies(objects []PageObject) {}

fn free_new_page(page &Page) {}

fn free_dirty_page(mut dirty map[int]Page, page_number int) {}

fn free_cached_subquery_plans(cached &CachedPlan) {}

fn free_cached_plan(cached &CachedPlan) {}

fn free_with_results(mut results []&WithResult) {}

fn (mut p Plan) free() {}

@[unsafe]
fn free_array_buffer(a voidptr) {}

fn (mut p Plan) free_operations() {}

fn free_operation(operation &PlanOperation) {}

fn free_compiler_table(table &Table) {}

fn free_order_locals(compiled &BoundExpr, spec_text string, operand_context string) {}

fn drop_indexes(a &[]Index) {}

fn free_columns(c &[]Column) {}

fn free_plan(plan &Plan) {}

fn free_scan_rows(mut rows []Row) {}

fn (mut conn Connection) free_plan_boxes(mark int) {}

fn (mut conn Connection) free_plan_tables(mark PlanMark) {}

fn (mut conn Connection) take_plan_tables(mut plan Plan, mark PlanMark) {}

fn free_view_usage(u &ViewUsage) {}

fn free_implementation_info(items &[]ImplementationInfo) {}

fn free_json_variable_errors(e &JsonVariableErrors) {}

@[unsafe]
fn (mut f Func) free_heap() {}

@[unsafe]
fn (mut s FilteredRows) free() {}

@[unsafe]
fn (mut r SqlFunctionCallRef) free() {}

fn (mut conn Connection) free_cursors() {}

fn free_cursor(cursor &Cursor) {}

fn free_default_identity(e &BoundExpr) {}

fn drop_common_columns(c &[]CommonColumn) {}

fn (mut b RecursiveQueryBox) free() {}

fn drop_with_list_element(element &WithListElement) {}

fn free_recursive_members(mut members []RecursiveMember) {}

@[unsafe]
fn (mut s SubqueryScope) free() {}

@[unsafe]
fn free_outer_keys(keys &[]OuterKey) {}

fn (mut conn Connection) free_added_aggregates(borrowed []SubqueryScope) {}

fn (mut conn Connection) own_subquery_plan(plan &Plan) {}

fn (mut conn Connection) free_subquery_plans() {}

@[unsafe]
fn (mut d InData) free() {}

fn (mut s StatementSnapshot) free_saved() {}

@[unsafe]
fn free_map(m voidptr) {}

@[unsafe]
fn free_unfreed_string(s string) {}

fn drop_map[T](mut m map[string]T) {}

fn free_sequence_values(mut values map[string]PageObject) {}

fn (mut f Storage) free_file_pager() {}

fn (mut o TableOperation) free() {}

fn free_vacuum_targets(targets []&VacuumTarget) {}

fn drop_statistics(mut m map[u64]TableStatistics) {}

@[unsafe]
fn (mut v Value) free() {}

fn (mut v Value) free_unless_shared(r Value) {}

fn free_wal_prepared(prepared &WalPrepared) {}

fn free_eof(err IError) {}

fn (mut a Agent) free_warnings() {}

@[unsafe]
fn (mut p Btree) free() {}

@[unsafe]
fn (mut p Btree) drop() {}

@[unsafe]
fn drop_bound_expr(e &BoundExpr) {}

@[unsafe]
fn drop_bound_exprs(exprs &[]BoundExpr) {}

@[unsafe]
fn (mut d LetData) free() {}

fn (mut conn Connection) free_funcs() {}

fn (mut conn Connection) free_warnings(start int, end int) {}

fn (mut c Connection) free_catalogs() {}

fn free_decorrelated_exists(d &DecorrelatedExists) {}

fn free_explain_error(e ?LastExplain) {}

fn (mut conn Connection) free_explain_plans() {}

fn free_join_memory(join &JoinOperation) {}

@[unsafe]
fn free_lazy_schema(l &LazySchema, owned bool) {}

fn (mut c PlanCache) reclaim_frames() bool {
	c.lifetime.reclaim(plan_cache_size) or {}
	return true
}

fn (mut c Connection) free_replaced_plan(old &CachedPlan) {}

fn (mut conn Connection) dispose_plan_cache() {
	conn.plan_cache.lifetime.dispose() or {}
}

fn drop_map_value[T](mut m map[string]map[string]T, key string) {}

fn own_page(page Page) Page {
	return page
}
