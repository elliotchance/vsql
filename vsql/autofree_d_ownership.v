module vsql

import sync.stdatomic

// The functions in this file are only in a build with -autofree (V adds
// -d ownership to it). -autofree frees each value with its owner. These
// functions make the owners of the values on the heap (see AstBoxes). They also
// free the two things that -autofree cannot free: the last AstRef of a
// statement, and the union of a Value.

// clone is a new reference to the same nodes.
fn (r &AstRef) clone() AstRef {
	if !isnil(r.boxes) {
		unsafe {
			mut boxes := r.boxes
			stdatomic.add_i64(&boxes.refs, 1)
		}
	}
	return AstRef{r.boxes}
}

// free removes the reference. The last reference frees the nodes.
@[unsafe]
fn (mut r AstRef) free() {
	if isnil(r.boxes) {
		return
	}
	if stdatomic.sub_i64(&r.boxes.refs, 1) == 0 {
		unsafe {
			r.boxes.boxes.free()
			free(r.boxes)
		}
	}
	r.boxes = unsafe { nil }
}

// own_in makes boxes the owner of v, a new value on the heap, such as
// "&Table{}". The box has v itself, and not a copy.
fn own_in[T](mut boxes AstBoxes, v &T) &T {
	// v is the only field of an AstHolder, so they have the same address.
	mut box := AstBox(unsafe { &AstHolder[T](voidptr(v)) })
	C.vsql_ast_box_take(&box)
	boxes.boxes << box
	return v
}

// own makes the statement that runs now the owner of v (see own_in).
fn (mut conn Connection) own[T](v &T) &T {
	return own_in(mut conn.memory.boxes, v)
}

// A ValueHeap is what a Value has on the heap, in its InternalValue.
enum ValueHeap {
	nothing
	text
	time
	numeric
	decfloat
	large
}

// clone is a copy of v that has its own string or value (see free).
fn (v Value) clone() Value {
	mut iv := InternalValue{}
	match v.heap() {
		.nothing {
			iv = v.v
		}
		.text {
			iv.string_value = unsafe { v.v.string_value }.clone()
		}
		.time {
			iv.time_value = box_time(v.time_value())
		}
		.numeric {
			iv.numeric_value = box_numeric(v.numeric_value())
		}
		.decfloat {
			iv.decfloat_value = box_decfloat(v.decfloat_value())
		}
		.large {
			iv.large_value = voidptr(new_ref(unsafe { *(&LargeValue(v.v.large_value)) }))
		}
	}
	return Value{
		is_large: v.is_large
		typ:      v.typ
		is_null:  v.is_null
		v:        iv
	}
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

// new_ref copies v to the heap. Put a new_ref of a sum type in a local variable
// before you give it to a function. If you give it directly to a parameter that
// is a reference, V gives the address of the reference instead
// (https://github.com/vlang/v/issues/33103).
//
// With -autofree it is a deep copy (see own_copy). The cause is that v is
// frequently part of a different value that frees it, for example the name of
// a column.
// It is not copied with "*p = v", because -autofree then frees what the
// parameter has (no small repro yet).
fn new_ref[T](v T) &T {
	mut p := unsafe { &T(voidptr(vcalloc(int(sizeof(T))))) }
	unsafe {
		*p = own_value(v)
	}
	return p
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

// box_in is Parser.box for boxes that are not of a parser, such as the
// nodes of the definitions of a catalog (see Definitions.nodes).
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

// plan_ref is Parser.box for a node that the planner makes, such as the select
// list item of a column of "t.*". The plan that vsql makes now owns it (see
// PlanMemory).
fn (mut conn Connection) plan_ref[T](v T) &T {
	b := AstBox(AstHolder[T]{own_value(v)})
	conn.memory.boxes.boxes << b
	return unsafe { &T(C.vsql_ast_box_object(b)) }
}

// row_keys is the RowKeys for names.
fn row_keys(names []string) RowKeys {
	mut refs := unsafe { &int(voidptr(malloc(int(sizeof(int))))) }
	unsafe {
		*refs = 1
	}
	return RowKeys{names, refs}
}

// clone is a copy that shares the names of k.
fn (k &RowKeys) clone() RowKeys {
	mut c := RowKeys{}
	unsafe {
		if !isnil(k.refs) {
			(*k.refs)++
		}
		vmemcpy(&c, k, int(sizeof(RowKeys)))
	}
	return c
}

// free removes the copy k. The last copy frees the names.
@[unsafe]
fn (k &RowKeys) free() {
	if isnil(k.refs) {
		return
	}
	unsafe {
		(*k.refs)--
		if *k.refs == 0 {
			k.names.free()
			free(k.refs)
		}
	}
}
