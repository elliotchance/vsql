module vsql

import os

// The functions in this file are only in a build with -autofree (V adds
// -d ownership to it). They free what -autofree does not free.

// free_errors frees a list of errors, because -autofree does not free the list
// that an assignment to a field replaces.
fn free_errors(mut list []IError) {
	// free also frees each error.
	unsafe { list.free() }
}

// push_warning adds a condition (that warning_copy made) to the warnings (with
// -autofree). The list is on the heap, and the function changes it in place. It
// copies the condition as bytes, because << copies the data of the condition.
fn (mut conn Connection) push_warning(cond IError) {
	// The array has no slices, so it frees the memory that it outgrows.
	unsafe {
		conn.warnings.flags |= .noslices
		conn.warnings.push_many(&cond, 1)
	}
	limit := conn.condition_area_limit
	if conn.warnings.len > limit {
		drop := conn.warnings.len - limit
		size := int(sizeof(IError))
		conn.free_warnings(0, drop)
		unsafe {
			C.memmove(conn.warnings.data, &u8(conn.warnings.data) + drop * size, limit * size)
		}
		conn.shorten_warnings(limit)
		conn.more_conditions = true
		conn.total_dropped_warnings += drop
	}
}

// shorten_warnings drops the warnings after the first n, but does not free them
// (with -autofree).
fn (mut conn Connection) shorten_warnings(n int) {
	unsafe {
		conn.warnings.len = n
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

// free_join_drive frees the operations of the JoinDrive of join. The fields of
// the limit and of the inner table belong to other operations, so only their own
// memory is freed (see join_drive). -autofree frees the other fields with the
// join.
@[manualfree]
fn free_join_drive(join &JoinOperation) {
	// A guard, because it does not copy the names of the drive.
	if drive := join.drive {
		unsafe {
			order := drive.order
			for _, table in order.tables {
				free(table)
			}
			free_order_operation(order)
			lookup := PlanOperation(drive.lookup)
			free_operation(&lookup)
			free(drive.limit)
		}
	}
}

// retire_cached keeps the data of a page in the cache until the next statement
// (see FilePager.retired). Thus, when vsql removes the page from the cache, it
// does not free the data.
fn (mut p FilePager) retire_cached(page_number int) {
	if page_number in p.cache {
		// Move the array into a different header, because vsql cannot free the
		// data of an array directly (see array.free). Then the array in the map
		// does not free the data when vsql deletes it.
		mut data := unsafe { &p.cache[page_number] }
		retired := unsafe { &[]u8(C.malloc(sizeof([]u8))) }
		unsafe { vmemcpy(retired, data, int(sizeof([]u8))) }
		data.flags.set(.nofree)
		p.retired << voidptr(retired)
	}
}

// free_all frees a file pager and its pages when its catalog is closed (with
// -autofree). The pages of each map are copies (see committed and store_page).
fn (mut p FilePager) free_all() {
	$if !autofree {
		return
	}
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
		free_map(&p.owned)
		free_map(&p.cache)
		free_map(&p.undo)
		free_map(&p.undo_new)
		p.cache_order.free()
		p.retired.free()
		free(p)
	}
}

// drop_param_box frees the values of box, but not box. owned is a copy that the
// function owns, so -autofree frees each of its fields at the end.
fn drop_param_box(box &ParamBox) {
	owned := unsafe { *box }
	_ = owned
}

// drop_query_expression frees the values of a query, but not the value at q
// or the nodes in its AstBoxes. owned is a copy that the function owns, so
// -autofree frees it at the end.
fn drop_query_expression(q &QueryExpression) {
	owned := unsafe { *q }
	_ = owned
}

// drop_columns frees the columns and the array, but not the value at c. owned
// is a copy that the function owns, so -autofree frees it at the end. The copy
// is in a struct, because -autofree does not free a copy of an array.
fn drop_columns(c &[]Column) {
	owned := ColumnsBox{unsafe { *c }}
	_ = owned
}

// drop_value_expressions frees the expressions and the array, but not the value
// at e. owned is a copy that the function owns, so -autofree frees it at the
// end. The copy is in a struct, because -autofree does not free a copy of an
// array.
fn drop_value_expressions(e &[]ValueExpression) {
	owned := ValueExpressionsBox{unsafe { *e }}
	_ = owned
}

// drop_column frees the values of a column, but not the value at c. owned is
// a copy that the function owns, so -autofree frees it at the end.
fn drop_column(c &Column) {
	owned := unsafe { *c }
	_ = owned
}

// drop_expr_operation frees the values of an operation that no plan owns, but
// not the value at o. owned is a copy that the function owns, so -autofree
// frees it at the end.
fn drop_expr_operation(o &ExprOperation) {
	owned := unsafe { *o }
	_ = owned
}

// free_compiler frees the values of a compiler that a manualfree function
// made. It does not free the connection.
@[unsafe]
fn free_compiler(c &Compiler) {
	owned := CompilerBox{unsafe { *c }}
	_ = owned
}

fn (mut conn Connection) move_plan_boxes(mut boxes AstBoxes, mark int) {
	n := conn.plan_boxes.len - mark
	if n <= 0 {
		return
	}
	// trim frees the boxes that it removes, so they are zeroed first.
	unsafe {
		boxes.boxes.push_many(&conn.plan_boxes[mark], n)
		vmemset(&conn.plan_boxes[mark], 0, n * int(sizeof(AstBox)))
	}
	conn.plan_boxes.trim(mark)
}

fn drop_implementation_info(items &[]ImplementationInfo) {
	owned := ImplementationInfoBox{unsafe { *items }}
	_ = owned
}

// free_order_operation frees an order operation on the heap that has no other
// owner. owned is a copy that the function owns, so -autofree frees its fields
// at the end.
fn free_order_operation(o &OrderOperation) {
	owned := unsafe { *o }
	_ = owned
	unsafe { free(o) }
}

// drop_correlation frees the values of c, but not c. owned is a copy in a
// struct, so -autofree frees it at the end.
fn drop_correlation(c &Correlation) {
	owned := CorrelationBox{unsafe { *c }}
	_ = owned
}

// drop_external_functions frees the functions and the array (see
// drop_values). free() of the array frees only the array.
fn drop_external_functions(f &[]ExternalFunction) {
	owned := ExternalFunctionsBox{unsafe { *f }}
	_ = owned
}

// free_error_fields frees the names and other strings that an error has
// after its message (see free_error). Each error has its own copy of them.
fn free_error_fields(err IError) {
	match err {
		SQLState01001 {
			unsafe { err.cursor_name.free() }
		}
		SQLState24000 {
			unsafe { err.cursor_name.free() }
		}
		SQLState2200H {
			unsafe { err.generator_name.free() }
		}
		SQLState23001 {
			drop_identifier(&err.constraint)
			drop_identifier(&err.table)
		}
		SQLState23502 {
			drop_identifier(&err.constraint)
			drop_identifier(&err.table)
		}
		SQLState23503 {
			drop_identifier(&err.constraint)
			drop_identifier(&err.table)
		}
		SQLState23505 {
			drop_identifier(&err.constraint)
			drop_identifier(&err.table)
		}
		SQLState23514 {
			drop_identifier(&err.constraint)
			drop_identifier(&err.table)
		}
		SQLState2BP01 {
			unsafe { err.object_name.free() }
		}
		SQLState3D000 {
			unsafe { err.catalog_name.free() }
		}
		SQLState3F000 {
			unsafe { err.schema_name.free() }
		}
		SQLState42601 {
			drop_identifier(&err.table)
		}
		SQLState42P03 {
			unsafe { err.cursor_name.free() }
		}
		SQLState42702 {
			unsafe { err.column_name.free() }
		}
		SQLState42703 {
			drop_identifier(&err.table)
			unsafe { err.column_name.free() }
		}
		SQLState42704 {
			unsafe { err.entity_type.free() }
			unsafe { err.entity_name.free() }
		}
		SQLState42710 {
			unsafe { err.entity_type.free() }
			unsafe { err.entity_name.free() }
		}
		SQLState42803 {
			unsafe { err.column_name.free() }
		}
		SQLState42804 {
			unsafe { err.expected.free() }
			unsafe { err.actual.free() }
		}
		SQLState428C9 {
			unsafe { err.column_name.free() }
		}
		SQLState42P01 {
			drop_identifier(&err.table)
			unsafe { err.entity_type.free() }
			unsafe { err.entity_name.free() }
		}
		SQLState42P06 {
			unsafe { err.schema_name.free() }
		}
		SQLState42P07 {
			drop_identifier(&err.table)
			unsafe { err.entity_type.free() }
			unsafe { err.entity_name.free() }
		}
		SQLState42P10 {
			unsafe { err.column_name.free() }
		}
		SQLState42P02 {
			unsafe { err.parameter_name.free() }
		}
		SQLState40002 {
			drop_identifier(&err.constraint)
			drop_identifier(&err.table)
		}
		SQLState42P04 {
			unsafe { err.catalog_name.free() }
		}
		SQLState44000 {
			drop_identifier(&err.table)
		}
		else {}
	}
}

fn (b RecursiveQueryBox) is_ast_box() bool {
	return true
}

// drop_group_aggregate frees the values of an aggregate function, but not the
// value at a. owned is a copy that the function owns, so -autofree frees it at
// the end.
fn drop_group_aggregate(a &GroupAggregate) {
	owned := unsafe { *a }
	_ = owned
}

// drop_row_scanner frees what s owns (such as its table), for a caller that
// is manualfree. owned is a copy that the function owns, so -autofree frees
// each of its fields at the end.
fn drop_row_scanner(s &RowScanner) {
	owned := unsafe { *s }
	_ = owned
}

// drop_rows frees the rows and the array, but not the value at r. owned is a
// copy that the function owns, so -autofree frees it at the end. The copy is
// in a struct, because -autofree does not free a copy of an array.
fn drop_rows(r &[]Row) {
	owned := RowsBox{unsafe { *r }}
	_ = owned
}

// drop_row frees the data of the row at r, but not the row. owned is a copy
// that the function owns, so -autofree frees it at the end.
fn drop_row(r &Row) {
	owned := RowBox{unsafe { *r }}
	_ = owned
}

// free_vacuum_target frees a target on the heap. owned is a copy that the
// function owns, so -autofree frees its values at the end.
fn free_vacuum_target(target &VacuumTarget) {
	owned := unsafe { *target }
	_ = owned
	unsafe { free(target) }
}

// drop_file_aliases frees the aliases and the array, but not the value at a.
// owned is a copy that the function owns, so -autofree frees it at the end.
fn drop_file_aliases(a &[]FileAlias) {
	owned := FileAliasesBox{unsafe { *a }}
	_ = owned
}

// heap is what v has on the heap. A NULL has nothing on the heap. Its
// InternalValue can still have a pointer that is not nil. V sets the string of
// a new InternalValue to '', which is also its pointers.
fn (v &Value) heap() ValueHeap {
	if v.is_null {
		return .nothing
	}
	if v.is_large {
		return .large
	}
	return match v.typ.typ {
		.is_character, .is_varchar, .is_clob, .is_binary, .is_varbinary, .is_blob, .is_json {
			.text
		}
		.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			.time
		}
		.is_numeric, .is_decimal {
			.numeric
		}
		.is_decfloat {
			.decfloat
		}
		else {
			.nothing
		}
	}
}

// free_type frees the name of the character set of the type, which each copy
// of a value has its own copy of (see Value.clone).
@[unsafe]
fn (mut v Value) free_type() {
	unsafe {
		v.typ.character_set.free()
		v.typ.character_set = ''
	}
}

@[unsafe]
fn (mut v Value) free_heap() {
	match v.heap() {
		.nothing {}
		.text {
			unsafe { v.v.string_value.free() }
		}
		.time {
			p := unsafe { v.v.time_value }
			if !isnil(p) {
				unsafe { free(p) }
			}
		}
		// -autofree frees the fields of n when the function ends (big.Integer
		// has no public free).
		.numeric {
			p := unsafe { v.v.numeric_value }
			if !isnil(p) {
				n := unsafe { *(&Numeric(p)) }
				unsafe { free(p) }
				_ = n
			}
		}
		.decfloat {
			p := unsafe { v.v.decfloat_value }
			if !isnil(p) {
				d := unsafe { *(&DecFloat(p)) }
				unsafe { free(p) }
				_ = d
			}
		}
		.large {
			p := unsafe { v.v.large_value }
			if !isnil(p) {
				lv := unsafe { *(&LargeValue(p)) }
				unsafe { free(p) }
				_ = lv
			}
		}
	}
	unsafe {
		v.v = InternalValue{}
	}
}

// box returns a copy of v on the heap, for a node of the statement that the
// parser reads.
fn (mut p Parser) box[T](v T) &T {
	if !isnil(p.ast_boxes) {
		b := AstBox(AstHolder[T]{own_value(v)})
		p.ast_boxes.boxes << b
		return unsafe { &T(C.vsql_ast_box_object(b)) }
	}
	return new_ref(v)
}

// box_in is Parser.box for boxes that are not of a parser, such as the
// definition boxes of a catalog (see Storage.table_definition_boxes).
fn box_in[T](mut boxes AstBoxes, v T) &T {
	b := AstBox(AstHolder[T]{own_value(v)})
	boxes.boxes << b
	return unsafe { &T(C.vsql_ast_box_object(b)) }
}

// box_result_in is Parser.box_result for boxes that are not of a parser.
fn box_result_in[T](mut boxes AstBoxes, v T) &T {
	b := AstBox(AstHolder[T]{v})
	boxes.boxes << b
	return unsafe { &T(C.vsql_ast_box_object(b)) }
}

// box_result is Parser.box for a value that nothing else frees: a call result,
// or a local that is only the argument (-autofree frees neither). The node
// takes the value, and does not copy it. Do not use it for any other value,
// because the value would be freed twice.
fn (mut p Parser) box_result[T](v T) &T {
	if !isnil(p.ast_boxes) {
		b := AstBox(AstHolder[T]{v})
		p.ast_boxes.boxes << b
		return unsafe { &T(C.vsql_ast_box_object(b)) }
	}
	return new_ref(v)
}

// plan_ref is Parser.box for a node that the planner makes, such as the select
// list item of a column of "t.*". The plan that vsql makes now owns it (see
// take_plan_tables).
fn (mut conn Connection) plan_ref[T](v T) &T {
	b := AstBox(AstHolder[T]{own_value(v)})
	conn.plan_boxes << b
	return unsafe { &T(C.vsql_ast_box_object(b)) }
}

// new_ast_boxes returns the nodes of a statement that the parser starts to
// read. It is @[unsafe], because it can return nil.
@[unsafe]
fn new_ast_boxes() &AstBoxes {
	mut boxes := &AstBoxes{}
	return boxes
}

// adopt_ast_boxes makes the plan the owner of the nodes in boxes, and frees
// boxes (but not the nodes).
@[manualfree]
fn (mut p Plan) adopt_ast_boxes(boxes &AstBoxes) {
	if isnil(boxes) {
		return
	}
	if isnil(p.ast_boxes) {
		p.ast_boxes = boxes
		return
	}
	mut from := unsafe { &AstBoxes(voidptr(boxes)) }
	n := from.boxes.len
	if n > 0 {
		// The bytes are copied, because V cannot copy an AstBox. trim frees
		// the boxes that it removes, so they are zeroed first.
		unsafe {
			p.ast_boxes.boxes.push_many(from.boxes.data, n)
			vmemset(from.boxes.data, 0, n * int(sizeof(AstBox)))
		}
		from.boxes.trim(0)
	}
	free_ast_boxes(from)
}

// acquire_ast_boxes adds a user of the nodes of a statement.
fn acquire_ast_boxes(boxes &AstBoxes) {
	if !isnil(boxes) {
		mut b := unsafe { &AstBoxes(voidptr(boxes)) }
		b.refs++
	}
}

// release_ast_boxes removes a user of the nodes of a statement. The last
// user frees them.
fn release_ast_boxes(boxes &AstBoxes) {
	if isnil(boxes) {
		return
	}
	mut b := unsafe { &AstBoxes(voidptr(boxes)) }
	b.refs--
	if b.refs <= 0 {
		free_ast_boxes(boxes)
	}
}

// release_unused_ast_boxes frees the nodes of a statement that has no users,
// for example if an error stops it before a user has it.
fn release_unused_ast_boxes(boxes &AstBoxes) {
	if !isnil(boxes) && boxes.refs <= 0 {
		free_ast_boxes(boxes)
	}
}

// free_ast_boxes frees the nodes and the AstBoxes. owned is a copy, so V frees
// each AstBox with the free of its type.
fn free_ast_boxes(boxes &AstBoxes) {
	if isnil(boxes) {
		return
	}
	owned := unsafe { *boxes }
	_ = owned
	unsafe { free(boxes) }
}

// free_table frees a table on the heap that has no other owner (see
// Plan.tables).
fn free_table(table &Table) {
	owned := TableBox{unsafe { *table }}
	_ = owned
	unsafe { free(table) }
}

// drop_value_expression frees the expression at e, but not e. owned is a copy
// that the function owns, so -autofree frees it at the end.
fn drop_value_expression(e &ValueExpression) {
	owned := ValueExpressionBox{unsafe { *e }}
	_ = owned
}

// free_subquery_box frees a copy that box_subquery_plan made, and its scope.
fn free_subquery_box(box &SubqueryPlan) {
	// The box owns the cache of the correlated subquery (see Subquery.plan).
	// -autofree does not free a reference field.
	if !isnil(box.outer) {
		outer := unsafe { box.outer }
		unsafe {
			free_outer_keys(&outer.keys)
			free(outer)
		}
	}
	owned := SubqueryPlanBox{unsafe { *box }}
	_ = owned
	unsafe { free(box) }
}

// drop_with_lookup frees the fields of l, but not the value at l. owned is a copy
// that the function owns, so -autofree frees it at the end.
fn drop_with_lookup(l &WithLookup) {
	owned := unsafe { *l }
	_ = owned
}

@[manualfree; unsafe]
fn (mut p Plan) free_owned() {
	p.free_operations()
	for _, subplan in p.subplans {
		free_plan(subplan)
	}
	for subplan in p.hidden_subplans {
		free_plan(subplan)
	}
	for table in p.tables {
		free_table(table)
	}
	for box in p.subquery_boxes {
		free_subquery_box(box)
	}
	unsafe {
		free_array_buffer(&p.tables)
		free_array_buffer(&p.subquery_boxes)
		free_array_buffer(&p.hidden_subplans)
		free_map(&p.subplans)
	}
	// A plan can be freed twice (see DeclareCursor.execute), so the pointer is
	// cleared, like the arrays above.
	free_ast_boxes(p.ast_boxes)
	p.ast_boxes = unsafe { nil }
	if !isnil(p.decorrelated_exists) {
		free_decorrelated_exists(p.decorrelated_exists)
		p.decorrelated_exists = unsafe { nil }
	}
	// The view of the plan has the only copy of its name (see
	// view_query_plan).
	if view := p.view {
		drop_identifier(&view.name)
		p.view = none
	}
	if lookup := p.with_lookup {
		drop_with_lookup(&lookup)
		p.with_lookup = none
	}
	// Each WithResult owns its rows (see Plan.execute).
	for result in p.with_results {
		mut owned := unsafe { result }
		owned.free_rows()
		drop_map(mut owned.hash_tables)
		unsafe { free(result) }
	}
	unsafe {
		free_array_buffer(&p.with_results)
		free_array_buffer(&p.with_keys)
	}
	// The plan owns pushed_factors, and the optimizations and their codes (see
	// add_optimization). It does not own params. A mut loop, because -autofree
	// copies each value of a for-in loop over a map.
	// The array is cleared, because a plan can be freed twice (see above).
	for i in 0 .. p.pushed_factors.len {
		unsafe { p.pushed_factors[i].free() }
	}
	p.pushed_factors.clear()
	unsafe { free_array_buffer(&p.pushed_factors) }
	// free also frees each code.
	for _, mut codes in p.optimizations {
		unsafe { codes.free() }
	}
	unsafe { free_map(&p.optimizations) }
}

@[unsafe]
fn (mut p Btree) free_owned() {
	if mut p.pager is MemoryPager {
		p.pager.free_pages()
	}
	if p.undo != unsafe { nil } {
		// trim frees each entry (and its object), but free() does not.
		p.undo.entries.trim(0)
		unsafe {
			p.undo.entries.free()
			free(p.undo)
		}
		p.undo = unsafe { nil }
	}
	unsafe {
		free_map(&p.written_pages)
		free_map(&p.written_keys)
	}
}

// free_pages frees the pages of an in-memory database and the pager itself
// (with -autofree), see Btree.free and Storage.free_heap.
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
		free_map(&p.owned)
		free(p)
	}
}

// free_retired frees the pages that vsql removed from the cache (see
// FilePager.retired).
@[manualfree]
fn (mut p FilePager) free_retired() {
	for ptr in p.retired {
		unsafe {
			mut retired := &[]u8(ptr)
			retired.free()
			C.free(ptr)
		}
	}
	p.retired.clear()
}

// clone is the copy that -autofree makes of d. The copy shares the slot.
fn (d LetData) clone() LetData {
	mut slot := unsafe { d.slot }
	slot.refs++

	return LetData{
		slot: slot
	}
}

fn (f Func) clone() Func {
	return Func{
		name:                 f.name.clone()
		arg_types:            f.arg_types.clone()
		is_agg:               f.is_agg
		func:                 f.func
		return_type:          f.return_type
		called_on_null_input: f.called_on_null_input
		is_deterministic:     f.is_deterministic
		features:             f.features.map(it.clone())
		arg_names:            f.arg_names.map(it.clone())
		is_variadic:          f.is_variadic
	}
}

// clone is the copy that -autofree makes of r. The copy shares the call.
fn (r SqlFunctionCallRef) clone() SqlFunctionCallRef {
	mut call := unsafe { r.call }
	if !isnil(call) {
		call.refs++
	}

	return SqlFunctionCallRef{
		call: call
	}
}

// clone is the copy that -autofree makes of d. The copy shares the plan and the
// hash table.
fn (d InData) clone() InData {
	mut hash := unsafe { d.hash }
	if !isnil(hash) {
		hash.refs++
	}

	return InData{
		not:    d.not
		plan:   d.plan
		fields: d.fields
		hash:   hash
	}
}

// free_object_copies frees the key and value of each object (see
// Storage.remove_expired), but not the list.
fn free_object_copies(objects []PageObject) {
	for obj in objects {
		unsafe {
			obj.key.free()
			obj.value.free()
		}
	}
}

// free_new_page frees a page that new_page allocated, after a pager stored it.
// A pager stores a copy, and V does not free the memory of a pointer.
@[manualfree]
fn free_new_page(page &Page) {
	unsafe {
		page.data.free()
		free(page)
	}
}

// free_dirty_page frees the page that the current statement changed before
// (the copy of the pager). Call it before you replace or remove the page,
// because -autofree does not free a value of a map when you replace it.
@[manualfree]
fn free_dirty_page(mut dirty map[int]Page, page_number int) {
	if page_number in dirty {
		mut page := unsafe { &dirty[page_number] }
		unsafe { page.data.free() }
	}
}

// free_cached_subquery_plans frees the plans of the subqueries of cached, after
// vsql released its frame (see CachedPlan.subquery_plans).
@[manualfree]
fn free_cached_subquery_plans(cached &CachedPlan) {
	mut owner := unsafe { cached }
	for plan in owner.subquery_plans {
		free_plan(plan)
	}
	owner.subquery_plans.clear()
}

// free_cached_plan frees the kept plan of cached, its box (which has its own
// copy of the values) and cached, after vsql released its frame.
@[manualfree]
fn free_cached_plan(cached &CachedPlan) {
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

// free_with_results frees the WithResults of a plan that vsql could not make
// (see Plan.with_results).
@[manualfree]
fn free_with_results(mut results []&WithResult) {
	for result in results {
		unsafe { free(result) }
	}
	unsafe { free_array_buffer(&results) }
}

// free frees what the plan owns: its operations, its subplans and its
// WithResults. A plan has one owner, and the other places that use it borrow a
// &Plan (see TableOperation, JoinOperation, SetOperationOperation,
// RecursiveUnionOperation and SubqueryPlan). Each operation owns its fields
// (see free_operation).
//
// A borrowed plan (see Plan.borrowed) frees nothing.
fn (mut p Plan) free() {
	if p.borrowed {
		return
	}
	unsafe { p.free_owned() }
}

// free_array_buffer frees the memory of an array, but not its elements. Under
// -autofree, the free() of a typed array also frees each element, but an
// operation shares its fields (see Plan.free). The array is then empty.
//
// It frees nothing with a garbage collector, because there "x << a" (where x
// is an array of arrays) keeps the buffer of a, which is not a copy.
@[unsafe]
fn free_array_buffer(a voidptr) {
	unsafe { (&array(a)).free() }
}

// free_operations frees each operation (see Plan.free). The array is then
// empty, so the caller can put other operations in it.
@[manualfree]
fn (mut p Plan) free_operations() {
	for i in 0 .. p.operations.len {
		free_operation(&p.operations[i])
	}
	unsafe { free_array_buffer(&p.operations) }
}

// free_operation frees an operation that vsql replaced or that its plan frees
// (see Plan.free). The plan is the only owner of the operation. An operation
// owns its fields, except the plans and the operations that it borrows. These
// operations have their own free method, see for example JoinOperation.free.
//
// The argument is a pointer, because the address of an interface argument
// makes V copy the argument to the heap.
fn free_operation(operation &PlanOperation) {
	// V frees the operation of an interface only when it made a box
	// for it. An interface that V made from a pointer (such as
	// "PlanOperation(&WhereOperation{...})") has no box. The plan
	// owns each operation, so it marks it as a box.
	if operation is JoinOperation {
		if !isnil(operation) {
			free_join_drive(operation)
		}
	}
	// V does not free the pointers of an array.
	if operation is KeyUnionOperation {
		if !isnil(operation) {
			for key in operation.keys {
				free_key_operation(key)
			}
		}
	}
	mut raw := unsafe { &C.vsql__PlanOperation(operation) }
	raw._object_is_boxed = true
	// -autofree frees the struct at the end, and with it the
	// operation and its box. V does not free a local copy of an
	// interface, so the copy is in a struct.
	owned := PlanOperationBox{unsafe { *operation }}
	_ = owned
}

// free_compiler_table frees a copy of a table that only a compiler borrowed
// (see CheckConstraintDefinition.compile).
fn free_compiler_table(table &Table) {
	free_table(table)
}

// free_order_locals frees the locals of a sort key in
// finish_query_expression_plan, which is manualfree.
fn free_order_locals(compiled &BoundExpr, spec_text string, operand_context string) {
	unsafe {
		drop_bound_expr(compiled)
		spec_text.free()
		operand_context.free()
	}
}

// drop_indexes frees the indexes and the array (in a manualfree function), but
// not the value at a.
fn drop_indexes(a &[]Index) {
	owned := IndexesBox{unsafe { *a }}
	_ = owned
}

// free_columns frees the result of a columns() method in a manualfree
// function. Each columns() returns a new copy, and an operation that gets the
// columns as an argument makes its own copy.
fn free_columns(c &[]Column) {
	drop_columns(c)
}

// free_plan frees a plan on the heap that has no other owner (see Plan.free).
@[manualfree]
fn free_plan(plan &Plan) {
	if !isnil(plan) {
		mut p := unsafe { plan }
		p.free()
		unsafe { free(plan) }
	}
}

// free_scan_rows frees the rows of Plan.execute_scan (which is manualfree)
// when it returns an error.
@[manualfree]
fn free_scan_rows(mut rows []Row) {
	unsafe { rows.free() }
}

fn (mut conn Connection) free_plan_boxes(mark int) {
	if conn.plan_boxes.len > mark {
		mut boxes := unsafe { new_ast_boxes() }
		conn.move_plan_boxes(mut boxes, mark)
		free_ast_boxes(boxes)
	}
}

fn (mut conn Connection) free_plan_tables(mark PlanMark) {
	for i in mark.tables .. conn.plan_tables.len {
		free_table(conn.plan_tables[i])
	}
	conn.plan_tables.trim(mark.tables)
	conn.free_plan_boxes(mark.boxes)
}

fn (mut conn Connection) take_plan_tables(mut plan Plan, mark PlanMark) {
	// A new list that never grows, because -autofree does not free
	// the buffer that a field outgrows.
	mut owned := []&Table{cap: plan.tables.len + conn.plan_tables.len - mark.tables}
	for i in 0 .. plan.tables.len {
		owned << plan.tables[i]
	}
	for i in mark.tables .. conn.plan_tables.len {
		owned << conn.plan_tables[i]
	}
	plan.tables = owned
	conn.plan_tables.trim(mark.tables)
	if conn.plan_boxes.len > mark.boxes {
		if isnil(plan.ast_boxes) {
			plan.ast_boxes = unsafe { new_ast_boxes() }
		}
		conn.move_plan_boxes(mut plan.ast_boxes, mark.boxes)
	}
}

// free_view_usage frees u and its values. owned is a copy that the function
// owns, so -autofree frees it at the end. The copy is in a struct, because
// ViewUsage is @[heap], and nothing frees the heap copy of a local.
fn free_view_usage(u &ViewUsage) {
	owned := ViewUsageBox{unsafe { *u }}
	_ = owned
	unsafe { free(u) }
}

// free_implementation_info frees the items, but not the value at items.
// -autofree does not free the result of a function with a pointer parameter.
fn free_implementation_info(items &[]ImplementationInfo) {
	drop_implementation_info(items)
}

// free_json_variable_errors frees the errors.
fn free_json_variable_errors(e &JsonVariableErrors) {
	if isnil(e) {
		return
	}
	for i in 0 .. e.list.len {
		unsafe { free_error(e.list[i]) }
	}
	unsafe {
		C.array__free(&e.list)
		e.names.free()
		free(e)
	}
}

// free_heap frees what a function has on the heap. Only Connection.funcs owns
// functions (see register_func), and it frees them when the connection closes.
// The others are borrows (&Func), such as the function that a call uses, which
// its closure keeps. func is not freed, because the frame of its closure has it
// (see Connection.keep).
//
// It is not named free, because -autofree then frees no field of a Func
// literal argument that has a borrowed field (such as a name from a loop).
@[unsafe]
fn (mut f Func) free_heap() {
	unsafe {
		f.name.free()
		f.arg_types.free()
		f.return_type.character_set.free()
		// With -autofree, free of a []string also frees each string.
		f.features.free()
		f.arg_names.free()
	}
}

@[unsafe]
fn (mut s FilteredRows) free() {
	free_array_buffer(&s.rows)
}

// free frees the call when no other RoutineData shares it (see LetData.free).
@[unsafe]
fn (mut r SqlFunctionCallRef) free() {
	mut call := unsafe { r.call }
	if isnil(call) {
		return
	}
	call.refs--
	if call.refs == 0 {
		// -autofree frees the fields of owned when the function ends.
		owned := unsafe { *call }
		unsafe { free(call) }
		_ = owned
	}
}

// free_cursors closes and frees each cursor when the connection closes.
fn (mut conn Connection) free_cursors() {
	for _, mut cursor in conn.cursors {
		cursor.close(mut conn)
		free_cursor(cursor)
	}
	conn.cursors.clear()
}

// free_cursor frees a closed cursor that the connection removed. The map of
// cursors has only a pointer, so freeing the map does not free the cursor.
// owned is a copy that the function owns, so -autofree frees its fields at
// the end.
fn free_cursor(cursor &Cursor) {
	owned := unsafe { *cursor }
	_ = owned
	unsafe { free(cursor) }
}

// free_default_identity frees the copy of the table that DEFAULT for an
// identity column has. -autofree does not free a reference in the data of an
// expression.
fn free_default_identity(e &BoundExpr) {
	if e.data is DefaultIdentity {
		unsafe { free(e.data.table) }
	}
}

// drop_common_columns frees the columns and the array, but not the value at c.
// owned is a copy that the function owns, so -autofree frees it at the end.
fn drop_common_columns(c &[]CommonColumn) {
	owned := CommonColumnsBox{unsafe { *c }}
	_ = owned
}

@[manualfree]
fn (mut b RecursiveQueryBox) free() {
	mut query := unsafe { b.query }
	drop_identifier(&query.name)
	drop_query_expression(&query.query)
	unsafe {
		query.columns.free()
		free_array_buffer(&query.reads)
		free_array_buffer(&query.stratum)
		free(query)
	}
}

// drop_with_list_element frees the values of an element before an assignment
// replaces it.
fn drop_with_list_element(element &WithListElement) {
	old := WithListElementBox{unsafe { *element }}
	_ = old
}

// free_recursive_members frees the plans and the columns of members when vsql
// cannot make the plan of their stratum (see create_recursive_union_plan).
@[manualfree]
fn free_recursive_members(mut members []RecursiveMember) {
	for i in 0 .. members.len {
		free_plan(members[i].anchor)
		free_plan(members[i].recursive)
		unsafe { members[i].columns.free() }
	}
	unsafe { free_array_buffer(&members) }
}

// free frees what a scope owns: its copies of tables, context, grouping_columns
// and row, and the array of aggregates. V calls only this function when it
// frees a scope, and not the frees of the fields. Code that reads a scope on
// Connection.subquery_scopes uses a reference, not a copy.
@[unsafe]
fn (mut s SubqueryScope) free() {
	unsafe {
		s.aggregates.free()
		free_map(&s.tables)
	}
	drop_identifier(&s.context)
	if columns := s.grouping_columns {
		drop_columns(&columns)
	}
	drop_row(&s.row)
	unsafe { free_outer_keys(&s.outer_keys) }
}

// free_outer_keys frees the names and expressions of keys, and the array.
// Under -autofree, free() of a typed array also frees each element.
@[unsafe]
fn free_outer_keys(keys &[]OuterKey) {
	unsafe { keys.free() }
}

// free_added_aggregates frees the aggregate functions that the compiler added
// to the borrowed scopes (see outer_key_value). borrowed are the scopes as the
// caller has them, so an array that did not grow is still theirs.
fn (mut conn Connection) free_added_aggregates(borrowed []SubqueryScope) {
	for i in 0 .. borrowed.len {
		unsafe {
			added := &conn.subquery_scopes[i]
			for j in borrowed[i].aggregates.len .. added.aggregates.len {
				drop_group_aggregate(&added.aggregates[j])
			}
			if added.aggregates.data != borrowed[i].aggregates.data {
				free_array_buffer(&added.aggregates)
			}
		}
	}
}

// own_subquery_plan makes the statement the owner of plan, the plan of a
// subquery. The closures of the compiled expression that contains the subquery
// use the plan (see compile_scalar_subquery). V does not free a closure, and
// vsql releases the closures of a statement when its frame ends (see
// run_frame). Thus, vsql frees the plan then (see free_subquery_plans). Outside
// of a frame, the closures stay, and the plan also stays.
fn (mut conn Connection) own_subquery_plan(plan &Plan) {
	if conn.frame_active || conn.unframed_subquery_plans {
		conn.subquery_plans << plan
	}
}

// free_subquery_plans frees the plans of the subqueries of the statement whose
// frame ended (see own_subquery_plan).
@[manualfree]
fn (mut conn Connection) free_subquery_plans() {
	for plan in conn.subquery_plans {
		free_plan(plan)
	}
	conn.subquery_plans.clear()
}

// free frees the hash table when no other InData shares it (see LetData.free).
@[unsafe]
fn (mut d InData) free() {
	mut hash := unsafe { d.hash }
	if isnil(hash) {
		return
	}
	hash.refs--
	if hash.refs == 0 {
		// -autofree frees the fields of owned when the function ends.
		owned := unsafe { *hash }
		unsafe { free(hash) }
		_ = owned
	}
}

// free_saved frees the data that the snapshot owns before vsql replaces the
// snapshot, because -autofree does not free a struct field that the code
// replaces. Its transaction_snapshot has its own copy of the list of active
// transactions, because begin_statement copies the list.
@[manualfree]
fn (mut s StatementSnapshot) free_saved() {
	unsafe {
		s.header.reserved.free()
		s.transaction_snapshot.active.free()
		s.added_pages.free()
		// Each key is a copy (see add_transaction_pages), and free() also
		// frees the keys.
		s.added_keys.free()
		if s.undo_kept {
			free_undo_entries(mut s.undo_entries)
		}
		if s.schema_saved {
			// The tables, views, schemas and indexes are copies (see
			// save_schema). drop_map also frees each value, which free()
			// does not.
			drop_map(mut s.tables)
			drop_map(mut s.schemas)
			drop_map(mut s.collations)
		} else {
			free_map(&s.tables)
			free_map(&s.schemas)
		}
		free_lazy_schema(s.lazy, s.schema_saved)
		s.lazy = nil
		free_map(&s.collations)
		free_map(&s.transaction_pages)
		free_map(&s.transaction_keys)
	}
}

// free_map frees a map before the code replaces the map. Use it instead of
// map.free(). The map that map.free() leaves can be read but not changed. Do
// not change the map again until the code replaces it.
@[unsafe]
fn free_map(m voidptr) {
	C.map__free(m)
}

// free_unfreed_string frees a local string that -autofree does not free,
// for example because the local was an argument of a call.
@[unsafe]
fn free_unfreed_string(s string) {
	unsafe { s.free() }
}

// drop_map frees the keys and the values of a map of definitions (such as the
// tables). Use it before vsql replaces the map, and do not use the map again
// until then. An assignment to a field through a reference, and free_map, do
// not free the values. An assignment through the dereferenced pointer frees
// them. free_map then frees the new empty map.
fn drop_map[T](mut m map[string]T) {
	unsafe {
		*m = map[string]T{}
		free_map(m)
	}
}

fn free_sequence_values(mut values map[string]PageObject) {
	for _, mut obj in values {
		unsafe {
			obj.key.free()
			obj.value.free()
		}
	}
	unsafe { free_map(&values) }
}

// free_file_pager frees the file pager (with -autofree), if there is one.
fn (mut f Storage) free_file_pager() {
	if f.file_pager != unsafe { nil } {
		f.file_pager.free_all()
		f.file_pager = unsafe { nil }
	}
}

// free frees the operation, but not its map of subplans, which it shares with
// its plan (see subplans). The plan frees the map.
fn (mut o TableOperation) free() {
	unsafe {
		drop_identifier(&o.table_name)
		free_table_fields(&o.table)
		o.needed.free()
	}
}

// free_vacuum_targets frees the targets that VacuumStatement.targets made.
// -autofree does not free what a pointer in an array points to.
fn free_vacuum_targets(targets []&VacuumTarget) {
	for target in targets {
		free_vacuum_target(target)
	}
}

// drop_statistics is drop_map for the statistics.
fn drop_statistics(mut m map[u64]TableStatistics) {
	unsafe {
		*m = map[u64]TableStatistics{}
		free_map(m)
	}
}

// free frees what v has on the heap. With -autofree, a Value owns its string or
// the value that its pointer points to. -autofree does not free a field of a
// union, so free does it. A copy of a Value that -autofree makes is a clone, so
// the copy has its own.
@[unsafe]
fn (mut v Value) free() {
	unsafe {
		v.free_heap()
		v.free_type()
	}
}

// free_unless_shared frees v, unless r has the same heap memory. This occurs
// when r is the result of a CAST of v to its own type. The pointer of each heap
// value (and of the text of a string) is the first field of the union.
fn (mut v Value) free_unless_shared(r Value) {
	h := v.heap()
	if h != .nothing && h == r.heap()
		&& unsafe { voidptr(v.v.time_value) == voidptr(r.v.time_value) } {
		return
	}
	unsafe {
		v.free_heap()
		if v.typ.character_set.str != r.typ.character_set.str {
			v.free_type()
		}
	}
}

// free_wal_prepared frees prepared, but not its pages, which the pager has (see
// share_page).
fn free_wal_prepared(prepared &WalPrepared) {
	unsafe {
		free_map(&prepared.pages)
		prepared.header_bytes.free()
		prepared.log_path.free()
		free(prepared)
	}
}

// free_eof frees err if it is the os.Eof of a read of an empty file, because
// V never frees an error (https://github.com/vlang/v/issues/33843). os.Eof has
// no fields to free.
fn free_eof(err IError) {
	// The object is read before "is", because "is" makes err an
	// os.Eof in the if.
	object := unsafe { (&C.IError(&err))._object }
	if err is os.Eof {
		if !isnil(object) {
			unsafe { free(object) }
		}
	}
}

// free_warnings frees the warnings of the agent, because -autofree does not
// free a field that vsql replaces.
fn (mut a Agent) free_warnings() {
	for i in 0 .. a.warnings.len {
		unsafe { free_error(a.warnings[i]) }
	}
	unsafe { C.array__free(&a.warnings) }
}

// free frees what the B-tree owns: its maps, its undo log and a MemoryPager.
// Storage owns a FilePager (see Storage.file_pager), so free does not free it.
// Each catalog has one Btree (in Storage). A PageIterator borrows it, and does
// not copy it, because a change must go to the same maps and undo log.
@[unsafe]
fn (mut p Btree) free() {
	unsafe { p.free_owned() }
}

// drop frees a B-tree that new_btree allocated (not the B-tree of a Storage).
@[unsafe]
fn (mut p Btree) drop() {
	unsafe {
		p.free_owned()
		free(p)
	}
}

// drop_bound_expr frees an expression that nothing else has (see
// compile_operator).
@[unsafe]
fn drop_bound_expr(e &BoundExpr) {
	owned := BoundExprBox{unsafe { *e }}
	_ = owned
}

// drop_bound_exprs frees exprs and each expression, before the code replaces
// the array.
@[unsafe]
fn drop_bound_exprs(exprs &[]BoundExpr) {
	owned := BoundExprsBox{unsafe { *exprs }}
	_ = owned
}

// free frees the slot when no other LetData shares it. A LetData that is only
// an argument of bound_expr is not counted, because bound_expr clones it and
// -autofree does not free it.
@[unsafe]
fn (mut d LetData) free() {
	mut slot := unsafe { d.slot }
	slot.refs--
	if slot.refs == 0 {
		unsafe {
			slot.value.free()
			free(slot)
		}
	}
}

// free_funcs frees the functions, which the connection owns (see
// Func.free_heap). The closures that borrow them were released before.
fn (mut conn Connection) free_funcs() {
	for i in 0 .. conn.funcs.len {
		mut f := conn.funcs[i]
		unsafe {
			f.free_heap()
			free(f)
		}
	}
}

// Then the warnings own their conditions, and vsql calls it before it drops
// them.
fn (mut conn Connection) free_warnings(start int, end int) {
	for i in start .. end {
		unsafe { free_error(conn.warnings[i]) }
	}
}

// free_catalogs frees each catalog, and then everything else that the connection
// owns (with -autofree). When a function owns a copy of a struct, V frees what
// the struct owns when the copy goes out of scope (see drop_catalog). Thus,
// vsql frees here only what V does not. This is the memory of each struct that
// a pointer has, and the structs that a pointer of the catalog has.
fn (mut c Connection) free_catalogs() {
	for _, mut catalog in c.catalogs {
		// The undo log is a pointer, so drop_catalog does not free it.
		// The storage can have its own undo log, when the B-tree has a
		// different one.
		if catalog.storage.undo != unsafe { nil } && catalog.storage.undo != catalog.storage.btree.undo {
			free_undo_entries(mut catalog.storage.undo.entries)
			unsafe { free(catalog.storage.undo) }
		}
		if catalog.storage.btree.undo != unsafe { nil } {
			free_undo_entries(mut catalog.storage.btree.undo.entries)
			unsafe { free(catalog.storage.btree.undo) }
			catalog.storage.btree.undo = unsafe { nil }
		}
		catalog.storage.undo = unsafe { nil }
		// The MemoryPager of a :memory: catalog (free_pages also frees
		// the pager). Then the pager is cleared, so that drop_catalog does
		// not use it. Not an assignment, because -autofree then frees the
		// old pager only sometimes (when V boxed it).
		mut memory_pager := false
		if mut catalog.storage.btree.pager is MemoryPager {
			catalog.storage.btree.pager.free_pages()
			memory_pager = true
		}
		if memory_pager {
			unsafe { vmemset(&catalog.storage.btree.pager, 0, int(sizeof(Pager))) }
		}
		catalog.storage.free_file_pager()
		// The snapshot of the last statement has copies that drop_catalog
		// does not free (see StatementSnapshot.free_saved).
		catalog.storage.snapshot.free_saved()
		// No lazy schema, because the default is a new one that nothing
		// would free.
		catalog.storage.snapshot = StatementSnapshot{
			lazy: unsafe { nil }
		}
		drop_catalog(catalog)
		unsafe { free(catalog) }
	}
	// The warnings own their conditions (see free_warnings).
	c.clear_warnings()
	drop_connection(c)
}

// free_decorrelated_exists frees d, which has no other owner (see
// Plan.decorrelated_exists). It does not free the plan that d borrows.
fn free_decorrelated_exists(d &DecorrelatedExists) {
	mut m := unsafe { d }
	drop_map(mut m.keys)
	m.keys = map[string][][]Value{}
	owned := unsafe { *d }
	_ = owned
	unsafe { free(d) }
}

// free_explain_error frees the error of a statement that failed (see
// PreparedStmt.query), but not the plan, which has a different owner (see
// explain_plans). It is manualfree, so that -autofree does not free the plan of
// the copy.
@[manualfree]
fn free_explain_error(e ?LastExplain) {
	if last := e {
		unsafe {
			last.error_code.free()
			last.error_message.free()
		}
	}
}

// free_explain_plans frees the plans of set_last_explain when the outermost
// statement ends. A plan can run until then. The plan of last_explain stays,
// because the next statement shows it. drop_connection frees the list.
@[manualfree]
fn (mut conn Connection) free_explain_plans() {
	mut keep := unsafe { &Plan(nil) }
	if conn.last_explain != none && conn.explain_plans.len > 0 {
		keep = conn.explain_plans.last()
	}
	for plan in conn.explain_plans {
		// Compare the pointers. "plan != keep" compares the plans.
		if !isnil(plan) && voidptr(plan) != voidptr(keep) {
			free_plan(plan)
		}
	}
	conn.explain_plans.clear()
	if !isnil(keep) {
		conn.explain_plans << keep
	}
}

// free_join_memory frees the memory of join, but not its fields, which a copy of
// the join has (see use_join_drive).
fn free_join_memory(join &JoinOperation) {
	unsafe { free(join) }
}

// free_lazy_schema frees l and its maps. If owned is true, the views,
// indexes and statistics are copies that l owns (see LazySchema.clone), so it
// also frees them.
// It does nothing if l is nil.
@[unsafe]
fn free_lazy_schema(l &LazySchema, owned bool) {
	if isnil(l) {
		return
	}
	mut lazy := unsafe { l }
	if owned {
		drop_map(mut lazy.views)
		drop_map(mut lazy.indexes)
		drop_statistics(mut lazy.statistics)
	} else {
		unsafe {
			free_map(&lazy.statistics)
			free_map(&lazy.views)
			free_map(&lazy.indexes)
		}
	}
	unsafe {
		free_map(&lazy.view_ids)
		free_map(&lazy.index_tables)
		free_map(&lazy.statistics_tables)
		free(l)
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

// reclaim_frames releases the frames of the plans that the cache does not keep.
// It returns false if the frames stay.
fn (mut c PlanCache) reclaim_frames() bool {
	c.lifetime.reclaim(plan_cache_size) or { return false }
	return true
}

// free_replaced_plan frees a plan that the cache removed. The cache is the only
// owner of the plan when its frame is released, except when last_explain
// borrows it (see set_borrowed_last_explain). That plan then moves to
// explain_plans, which frees it after a different plan replaces it (as in
// cached_plan).
fn (mut c Connection) free_replaced_plan(old &CachedPlan) {
	free_cached_subquery_plans(old)
	if c.shows_cached_plan(old) {
		if plan := old.plan {
			c.plan_cache.explain_operations = unsafe { nil }
			c.explain_plans << plan
		}
		mut owner := unsafe { old }
		owner.plan = none
	}
	free_cached_plan(old)
}

// dispose_plan_cache releases the frames of the plan cache, and frees the
// plans. If it cannot release the frames, the plans stay.
fn (mut conn Connection) dispose_plan_cache() {
	conn.plan_cache.lifetime.dispose() or { return }
	for cached in conn.plan_cache.plans {
		free_cached_subquery_plans(cached)
		free_cached_plan(cached)
	}
}

// drop_map_value frees the map at key of m, but does not delete the key.
fn drop_map_value[T](mut m map[string]map[string]T, key string) {
	if key in m {
		unsafe { drop_map(mut m[key]) }
	}
}

// own_page is page.clone() for a page that is a value. A method with a
// pointer receiver makes V copy a value argument to the heap, and -autofree
// does not free that copy.
fn own_page(page Page) Page {
	return Page{
		kind: page.kind
		used: page.used
		data: page.data.clone()
	}
}
