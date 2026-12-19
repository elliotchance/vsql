module vsql

#include "@VMODROOT/vsql/ast_boxes.h"

fn C.vsql_ast_box_object(b AstBox) voidptr

// AstBox is a node of a parsed statement that the parser put on the heap (see
// Parser.box). V frees an AstBox with the free of the type that it has.
interface AstBox {
	is_ast_box() bool
}

// AstHolder is the value of an AstBox. V does not keep the type of a sum type
// in an interface, but it does keep the type of a struct that has one. Only an
// AstHolder is an AstBox: if each type were an AstBox, V would also free an
// AstBox as other interfaces that each type is (such as IClone).
struct AstHolder[T] {
	value T
}

fn (h AstHolder[T]) is_ast_box() bool {
	return true
}

// AstBoxes are the nodes that the parser put on the heap for one statement.
// With -autofree (and no arena), V does not free a pointer in a struct, and
// each copy of a statement shares the same nodes. Thus, the statement owns
// them here, and each user of the statement has a reference (see
// acquire_ast_boxes and release_ast_boxes).
struct AstBoxes {
mut:
	boxes []AstBox
	refs  int
}

// box returns a copy of v on the heap, for a node of the statement that the
// parser reads. Without -autofree, or with -d vsql_arena, it is new_ref.
fn (mut p Parser) box[T](v T) &T {
	$if autofree {
		$if !vsql_arena ? {
			if !isnil(p.ast_boxes) {
				b := AstBox(AstHolder[T]{own_value(v)})
				p.ast_boxes.boxes << b
				return unsafe { &T(C.vsql_ast_box_object(b)) }
			}
		}
	}
	return new_ref(v)
}

// box_in is Parser.box for boxes that are not of a parser, such as the
// definition boxes of a catalog (see Storage.table_definition_boxes).
fn box_in[T](mut boxes AstBoxes, v T) &T {
	$if autofree {
		$if !vsql_arena ? {
			b := AstBox(AstHolder[T]{own_value(v)})
			boxes.boxes << b
			return unsafe { &T(C.vsql_ast_box_object(b)) }
		}
	}
	return new_ref(v)
}

// box_result is Parser.box for a value that nothing else frees: a call result,
// or a local that is only the argument (-autofree frees neither). The node
// takes the value, and does not copy it. Do not use it for any other value,
// because the value would be freed twice.
fn (mut p Parser) box_result[T](v T) &T {
	$if autofree {
		$if !vsql_arena ? {
			if !isnil(p.ast_boxes) {
				b := AstBox(AstHolder[T]{v})
				p.ast_boxes.boxes << b
				return unsafe { &T(C.vsql_ast_box_object(b)) }
			}
		}
	}
	return new_ref(v)
}

// plan_ref is Parser.box for a node that the planner makes, such as the
// select list item of a column of "t.*". The plan that vsql makes now owns it
// (see take_plan_tables). Without -autofree, or with -d vsql_arena, it is
// new_ref.
fn (mut conn Connection) plan_ref[T](v T) &T {
	$if autofree {
		$if !vsql_arena ? {
			b := AstBox(AstHolder[T]{own_value(v)})
			conn.plan_boxes << b
			return unsafe { &T(C.vsql_ast_box_object(b)) }
		}
	}
	return new_ref(v)
}

// new_ast_boxes returns the nodes of a statement that the parser starts to
// read. It is nil without -autofree, or with -d vsql_arena. It is @[unsafe], because it can return nil.
@[unsafe]
fn new_ast_boxes() &AstBoxes {
	$if autofree {
		$if !vsql_arena ? {
			mut boxes := &AstBoxes{}
			return boxes
		}
	}
	return unsafe { nil }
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
	$if autofree {
		$if !vsql_arena ? {
			if isnil(boxes) {
				return
			}
			owned := unsafe { *boxes }
			_ = owned
			unsafe { free(boxes) }
		}
	}
}

// own_value is own_copy for a value. own_copy(&v) of a parameter v would leak,
// because V copies a parameter to the heap when its address is taken.
fn own_value[T](v T) T {
	$if T is $struct || T is $sumtype || T is $interface {
		one := [v]
		copies := one.clone()
		defer {
			unsafe {
				C.array__free(&one)
				C.array__free(&copies)
			}
		}
		return copies[0]
	}
	return v
}
