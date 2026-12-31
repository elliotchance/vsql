module vsql

#include "@VMODROOT/vsql/ast_boxes.h"

fn C.vsql_ast_box_object(b AstBox) voidptr

fn C.vsql_ast_box_take(b &AstBox)

fn C.vsql_swap(a voidptr, b voidptr, size uint)

// AstBox is a node of a parsed statement that the parser put on the heap (see
// Parser.box). V frees an AstBox with the free of the type that it has.
interface AstBox {
	is_ast_box() bool
}

// AstHolder is the value of an AstBox. V does not keep the type of a sum type
// in an interface, but it does keep the type of a struct that has one. Only an
// AstHolder is an AstBox. If each type were an AstBox, V would also free an
// AstBox as each other interface that the type is (such as IClone).
struct AstHolder[T] {
	value T
}

fn (h AstHolder[T]) is_ast_box() bool {
	return true
}

// AstBoxes own values on the heap, such as the nodes of a statement, or the
// operations of a plan. They free the values when their own owner goes away.
// All other code borrows the values with a pointer. Without -autofree, the
// garbage collector does this, and boxes stays empty.
struct AstBoxes {
mut:
	boxes []AstBox
	// refs is the number of AstRefs that use the AstBoxes.
	refs i64
}

// AstRef is a counted reference to the nodes of one statement. Each copy of
// the statement shares the nodes, and has its own AstRef. The last AstRef frees
// the nodes. Different threads can have copies (see
// ConnectionOptions.mutex_owner).
struct AstRef {
mut:
	boxes &AstBoxes = unsafe { nil }
}

fn new_ast_ref() AstRef {
	return AstRef{
		boxes: &AstBoxes{
			refs: 1
		}
	}
}

// take moves the value out of from, and leaves an empty value there. A copy of
// the value would be a second value to free.
fn take[T](mut from T) T {
	mut to := T{}
	C.vsql_swap(&to, from, sizeof(T))
	return to
}

// own_value is own_copy for a value. own_copy(&v) of a parameter v would leak,
// because V copies a parameter to the heap when its address is taken.
//
// It has no `return v` for other types. -autofree looks at a generic function
// before $if is resolved, and then the result can be v. Callers would then copy
// it and not free the copy (https://github.com/vlang/v/issues/35609).
fn own_value[T](v T) T {
	$if T !is $struct && T !is $sumtype && T !is $interface {
		$compile_error('own_value needs a struct, sum type or interface')
	}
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
