module vsql

// LazySchema has the views, indexes and statistics that a connection read from
// the file. The first statement of a connection reads all of the tables and
// schemas (see load_schema), but it does not read the views, indexes and
// statistics. Each one is read when a statement first needs it. Thus a
// statement that uses one table does not read the definitions of all of the
// views and indexes. These are in different parts of the B-tree. On a cold
// cache, each part is a random read.
//
// A LazySchema is on the heap, so that a function that cannot change Storage
// (such as table_indexes) can read a view or index and keep it.
@[heap]
struct LazySchema {
mut:
	// views has the views that vsql read. A key of view_ids is the storage_id
	// of each name that vsql looked for, with or without a view.
	views    map[string]View
	view_ids map[string]bool
	// all_views is true when views has all of the views.
	all_views bool
	// indexes has the indexes that vsql read. Their keys are the storage_id of
	// their name. index_tables has the ID of each table that has all of its
	// indexes in indexes.
	indexes      map[string]Index
	index_tables map[u64]bool
	// all_indexes is true when indexes has all of the indexes.
	all_indexes bool
	// statistics has the statistics that vsql read, by the table ID (see
	// TableStatistics). A key of statistics_tables is the ID of each table that
	// vsql looked for, with or without statistics.
	statistics        map[u64]TableStatistics
	statistics_tables map[u64]bool
}

// clone copies the LazySchema, so vsql can put it back if a statement fails
// (see save_schema).
fn (l &LazySchema) clone() &LazySchema {
	return &LazySchema{
		views:             l.views.clone()
		view_ids:          l.view_ids.clone()
		all_views:         l.all_views
		indexes:           l.indexes.clone()
		index_tables:      l.index_tables.clone()
		all_indexes:       l.all_indexes
		statistics:        l.statistics.clone()
		statistics_tables: l.statistics_tables.clone()
	}
}

// find_view returns a copy of the view with the storage_id (and true), or false
// if there is no such view. It reads the view from the file if necessary. It is
// a copy, because -autofree frees the result, and the schema keeps the view.
fn (f &Storage) find_view(storage_id string) !(View, bool) {
	f.load_view(storage_id)!
	if view := f.lazy.views[storage_id] {
		return view.copy(), true
	}

	return View{}, false
}

// load_view reads the view with the storage_id from the file, if necessary
// (see find_view).
fn (f &Storage) load_view(storage_id string) ! {
	mut lazy := f.lazy
	if !lazy.all_views && storage_id !in lazy.view_ids {
		// Locals, because -autofree does not free the receiver of a call that
		// is an interpolation, or a map key that is a call result.
		key_text := 'W${storage_id}'
		key := key_text.bytes()
		objects := f.read_visible_objects(key, key)!
		for object in objects {
			view := new_view_from_bytes(object.value, object.tid)!
			view_id := view.name.storage_id()
			lazy.views[view_id] = view
		}
		lazy.view_ids[storage_id] = true
	}
}

// is_view is true if there is a view with the storage_id. It does not copy the
// view (see find_view).
fn (f &Storage) is_view(storage_id string) !bool {
	f.load_view(storage_id)!
	return storage_id in f.lazy.views
}

// all_views returns all of the views. It reads them from the file if
// necessary.
fn (f &Storage) all_views() !map[string]View {
	mut lazy := f.lazy
	if !lazy.all_views {
		lazy.views = map[string]View{}
		for object in f.read_visible_objects('W'.bytes(), 'X'.bytes())! {
			view := new_view_from_bytes(object.value, object.tid)!
			lazy.views[view.name.storage_id()] = view
		}
		lazy.all_views = true
	}

	return lazy.views
}

// table_indexes are the indexes of a table, sorted by name. It reads them from
// the file if necessary.
fn (f &Storage) table_indexes(table_id u64) ![]Index {
	mut lazy := f.lazy
	if !lazy.all_indexes && table_id !in lazy.index_tables {
		f.read_indexes(index_object_key(table_id, 0), index_object_key(table_id + 1, 0))!
		lazy.index_tables[table_id] = true
	}

	mut indexes := []Index{}
	for _, index in lazy.indexes {
		if index.table_id == table_id {
			indexes << index
		}
	}
	indexes.sort(a.name.entity_name < b.name.entity_name)

	return indexes
}

// all_indexes returns all of the indexes. The keys are the storage_id of their
// names. It reads them from the file if necessary.
fn (f &Storage) all_indexes() !map[string]Index {
	f.load_all_indexes()!
	return f.lazy.indexes
}

// has_index is true when the index with the storage_id exists. It does not
// copy the indexes (as all_indexes does).
fn (f &Storage) has_index(storage_id string) !bool {
	f.load_all_indexes()!
	return storage_id in f.lazy.indexes
}

// load_all_indexes reads all of the indexes from the file, if necessary.
fn (f &Storage) load_all_indexes() ! {
	mut lazy := f.lazy
	if !lazy.all_indexes {
		lazy.indexes = map[string]Index{}
		f.read_indexes('N'.bytes(), 'O'.bytes())!
		lazy.all_indexes = true
	}
}

// read_indexes reads the indexes in the range of keys from start to end, which
// the current transaction can see. An index of a table that does not exist is
// ignored.
fn (f &Storage) read_indexes(start []u8, end []u8) ! {
	mut tables := map[u64]Table{}
	for _, table in f.tables {
		tables[table.id] = table
	}

	mut lazy := f.lazy
	for object in f.read_visible_objects(start, end)! {
		mut buf := new_bytes(object.key[1..])
		table := tables[buf.read_u64()] or { continue }
		index := new_index_from_bytes(object.key, object.value, object.tid, table)!
		lazy.indexes[index.name.storage_id()] = index
	}
}

// read_visible_objects is read_objects for a function that cannot change
// Storage. The range iterator has its own copy of the B-tree.
fn (f &Storage) read_visible_objects(start []u8, end []u8) ![]PageObject {
	fault_point('lazy_schema')!

	mut objs := []PageObject{}
	mut iter := f.btree.new_range_iterator(start, end)
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			objs << object
		}
	}
	if err := iter.err {
		return err
	}

	return objs
}
