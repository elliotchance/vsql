// row_keys.v contains RowKeys, the column ids of rows (see RowData).

module vsql

import sync

// RowKeys is the id of each column of rows (see RowData), in sequence. Rows
// with the same columns share one RowKeys, so a copy of a row does not copy
// its keys.
//
// Each RowKeys is unique: vsql makes it only from empty_row_keys (see with),
// and it never changes. vsql never frees a RowKeys. There is one for each
// sequence of columns that vsql uses, which the schema and the statements
// limit.
@[heap]
struct RowKeys {
	names []string
mut:
	mu &sync.Mutex = sync.new_mutex()
	// children has the RowKeys with each next key that vsql used.
	children map[string]&RowKeys
}

// empty_row_keys has no keys. Each other RowKeys comes from it.
const empty_row_keys = &RowKeys{}

// with is the RowKeys with the keys of k, then key.
//
// The new RowKeys is not in an arena, because it is never freed. It is
// manualfree, because the new names belong to the new RowKeys.
@[manualfree]
fn (k &RowKeys) with(key string) &RowKeys {
	mut m := unsafe { k }
	m.mu.lock()
	defer {
		m.mu.unlock()
	}
	if child := m.children[key] {
		return child
	}

	paused := arena_pause()
	mut names := []string{cap: k.names.len + 1}
	for i in 0 .. k.names.len {
		names << k.names[i].clone()
	}
	names << key.clone()
	child := &RowKeys{
		names: names
	}
	m.children[key.clone()] = child
	arena_resume(paused)

	return child
}

// row_keys is the RowKeys for names.
fn row_keys(names []string) &RowKeys {
	mut k := empty_row_keys
	for i in 0 .. names.len {
		k = k.with(names[i])
	}

	return k
}

// same_keys is true if a and b are the same keys. A RowKeys is unique, so
// this compares only the pointers.
fn same_keys(a &RowKeys, b &RowKeys) bool {
	return voidptr(a) == voidptr(b)
}
