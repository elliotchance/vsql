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
// AstHolder is an AstBox. If each type were an AstBox, V would also free an
// AstBox as each other interface that the type is (such as IClone).
struct AstHolder[T] {
	value T
}

fn (h AstHolder[T]) is_ast_box() bool {
	return true
}

// AstBoxes are the nodes that the parser put on the heap for one statement.
// With -autofree, V does not free a pointer in a struct, and each copy of a
// statement shares the same nodes. Thus, the statement owns them here, and each
// user of the statement has a reference (see acquire_ast_boxes and
// release_ast_boxes).
struct AstBoxes {
mut:
	boxes []AstBox
	refs  int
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
