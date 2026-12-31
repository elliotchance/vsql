module vsql

// Without -autofree, the garbage collector frees everything, so these
// functions do nothing (see autofree_d_ownership.v).

fn new_ref[T](v T) &T {
	mut p := unsafe { &T(voidptr(vcalloc(int(sizeof(T))))) }
	unsafe {
		*p = v
	}
	return p
}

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

fn own_in[T](mut boxes AstBoxes, v &T) &T {
	return v
}

fn (mut conn Connection) own[T](v &T) &T {
	return v
}

// row_keys is the RowKeys for names.
fn row_keys(names []string) RowKeys {
	return RowKeys{
		names: names
	}
}
