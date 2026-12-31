module vsql

// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>
//
// This file contains FOREIGN KEY constraints.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.25.3.3, Referential constraints

// A FOREIGN KEY, or a REFERENCES on a column. The referenced_columns are empty
// when the SQL does not have them, which means the PRIMARY KEY of the
// referenced table. The match_type, update_rule and delete_rule are empty when
// there is no MATCH, ON UPDATE or ON DELETE.
//
// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 1 and 4.b
struct ReferentialConstraintDefinition {
	name               Identifier
	columns            []Identifier
	referenced_table   Identifier
	referenced_columns []Identifier
	match_type         string // SIMPLE, PARTIAL or FULL
	update_rule        string // CASCADE, SET NULL, SET DEFAULT, RESTRICT or NO ACTION
	delete_rule        string // CASCADE, SET NULL, SET DEFAULT, RESTRICT or NO ACTION
	characteristics    ConstraintCharacteristics
}

fn new_referential_constraint_definition(columns []Identifier, references ReferentialConstraintDefinition) ReferentialConstraintDefinition {
	return ReferentialConstraintDefinition{
		...references
		columns: columns
	}
}

// A ForeignKey is a referential constraint of a table. After CREATE TABLE, the
// referenced_table is fully qualified, and the referenced_columns are always
// set (see resolve_foreign_keys), in the order of their referencing columns.
// The match_type is empty for MATCH SIMPLE. The update_rule and delete_rule are
// empty for NO ACTION.
struct ForeignKey {
	name               string
	columns            []string
	referenced_table   Identifier
	referenced_columns []string
	match_type         string // PARTIAL or FULL
	update_rule        string // CASCADE, SET NULL, SET DEFAULT or RESTRICT
	delete_rule        string // CASCADE, SET NULL, SET DEFAULT or RESTRICT
	characteristics    ConstraintCharacteristics
}

// str returns the constraint as the file has it in the CREATE TABLE (see
// Table.bytes).
fn (k ForeignKey) str() string {
	mut s := 'FOREIGN KEY (${k.columns.map(delimit_identifier(it)).join(', ')}) REFERENCES ${k.referenced_table.storage_sql()} (${k.referenced_columns.map(delimit_identifier(it)).join(', ')})'
	if k.match_type != '' {
		s += ' MATCH ${k.match_type}'
	}
	if k.update_rule != '' {
		s += ' ON UPDATE ${k.update_rule}'
	}
	if k.delete_rule != '' {
		s += ' ON DELETE ${k.delete_rule}'
	}

	return s + k.characteristics.str()
}

// update_action is the referential action of the ON UPDATE.
fn (k ForeignKey) update_action() string {
	return if k.update_rule == '' { 'NO ACTION' } else { k.update_rule }
}

// delete_action is the referential action of the ON DELETE.
fn (k ForeignKey) delete_action() string {
	return if k.delete_rule == '' { 'NO ACTION' } else { k.delete_rule }
}

// is_referencing is true if a row must reference a row of the referenced
// table:
//
// - With MATCH SIMPLE, a row with a NULL in one of the columns does not have to
//   reference a row.
// - With MATCH PARTIAL or FULL, a row with a NULL in all of the columns does
//   not have to reference a row.
//
// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 18.b
fn (k ForeignKey) is_referencing(row Row) bool {
	nulls := k.columns.filter(row.data.value(it).is_null).len

	return if k.match_type == '' { nulls == 0 } else { nulls < k.columns.len }
}

// has_null is true if any column of the FOREIGN KEY is NULL in row.
fn (k ForeignKey) has_null(row Row) bool {
	return k.columns.any(row.data.value(it).is_null)
}

// is_partial_match is true if each column of row (a row of the referencing
// table) that is not NULL has the same value as its referenced column in
// referenced (a row of the referenced table). MATCH PARTIAL uses this to find
// the rows that a row references. The comparison uses the key types of the
// values (see key_value).
//
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 6.b.i
fn (k ForeignKey) is_partial_match(row Row, referenced Row, types []Type, time_zone i16) bool {
	for i, column in k.columns {
		if !row.data.value(column).is_null && key_value(row, [column], [types[i]], time_zone) != key_value(referenced,
			[k.referenced_columns[i]], [types[i]], time_zone) {
			return false
		}
	}

	return true
}

// violation returns the error for a row of t (the referencing table) that does
// not reference a row of the referenced table.
fn (k ForeignKey) violation(t Table) IError {
	return sqlstate_23503('FOREIGN KEY (${k.columns.map(requote_identifier(it)).join(', ')}) REFERENCES ${k.referenced_table} (${k.referenced_columns.map(requote_identifier(it)).join(', ')}) on ${t.name}',
		t.constraint_identifier(k.name), t.name)
}

// resolve_foreign_keys finds the table and columns that each FOREIGN KEY of a
// new definition of table references, and checks them. The referenced table
// can be the table itself, and must be a base table. It must be in the same
// catalog, because each catalog is a separate file. A temporary table can only
// reference a temporary table, and a permanent table cannot reference it.
//
// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 5, 6 and 15
fn resolve_foreign_keys(mut conn Connection, mut table Table) ! {
	for i, key in table.foreign_keys {
		mut name := conn.resolve_identifier(key.referenced_table)
		if permanent_catalog_name(name.catalog_name) != permanent_catalog_name(table.name.catalog_name) {
			return sqlstate_0a000('FOREIGN KEY cannot reference a table in another catalog: ${name}')
		}

		referenced := if name.storage_id() == table.name.storage_id() {
			table
		} else {
			name = conn.resolve_table_identifier(name.as_permanent(), false)!
			if name.is_temporary() != table.name.is_temporary() {
				return sqlstate_0a000('FOREIGN KEY cannot be between a temporary table and a permanent table: ${name}')
			}
			conn.catalog_for(name).storage.table(name.storage_id())
		}

		// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 4.b
		mut referenced_columns := key.referenced_columns.clone()
		if referenced_columns.len == 0 {
			if referenced.primary_key.len == 0 {
				return sqlstate_42830('${name} has no PRIMARY KEY')
			}
			referenced_columns = referenced.primary_key.clone()
		}

		// This is also the assertion of ISO/IEC 9075-11:2006, 6.2,
		// EQUAL_KEY_DEGREES assertion.
		//
		// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 11
		if referenced_columns.len != key.columns.len {
			return sqlstate_42830('FOREIGN KEY has ${key.columns.len} ${pluralize(key.columns.len, 'column')} but REFERENCES ${name} has ${referenced_columns.len}')
		}

		// A referential action must not change a generated column. ON UPDATE
		// (other than RESTRICT or NO ACTION) changes the column, and so do ON
		// DELETE SET NULL and ON DELETE SET DEFAULT. ON DELETE CASCADE deletes
		// the row, and does not change the column.
		//
		// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 14
		for column in key.columns {
			changed := table.column(column)!
			if changed.generated == none {
				continue
			}
			action := if key.update_rule !in ['', 'RESTRICT'] {
				'ON UPDATE ${key.update_rule}'
			} else if key.delete_rule in ['SET NULL', 'SET DEFAULT'] {
				'ON DELETE ${key.delete_rule}'
			} else {
				continue
			}
			return sqlstate_42601('FOREIGN KEY on generated column ${column} cannot use ${action}')
		}

		// The referenced columns must be the columns of a unique constraint,
		// in any order. vsql can group all types.
		//
		// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 4.a and 9
		for j, column in referenced_columns {
			typ := referenced.column(column)!.typ
			referencing_typ := table.column(key.columns[j])!.typ
			if !is_comparable_key_type(typ, referencing_typ) {
				return sqlstate_42804('in FOREIGN KEY', typ.str(), referencing_typ.str())
			}

			// A referencing column has the collation of its referenced
			// column, so that both find the same key.
			//
			// ISO/IEC 9075-2:2023, 9.15, Collation determination, Syntax Rules, 4.a
			if typ.typ.is_string() && !typ.collation.same_collation(referencing_typ.collation) {
				return sqlstate_42601('FOREIGN KEY column ${key.columns[j]} has the collation ${referencing_typ.collation.str()} but ${column} has ${typ.collation.str()}')
			}
		}

		mut sorted := referenced_columns.clone()
		sorted.sort()
		mut found := false
		mut primary_key := referenced.primary_key.clone()
		primary_key.sort()
		if primary_key.len > 0 && primary_key == sorted {
			// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 5
			if referenced.primary_key_characteristics.is_deferrable() {
				return sqlstate_42830('FOREIGN KEY cannot reference a DEFERRABLE constraint: ${referenced.primary_key_name}')
			}
			found = true
		}
		for constraint in referenced.unique_constraints {
			mut sorted_unique := constraint.columns.clone()
			sorted_unique.sort()
			if sorted_unique == sorted {
				// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 5
				if constraint.characteristics.is_deferrable() {
					return sqlstate_42830('FOREIGN KEY cannot reference a DEFERRABLE constraint: ${constraint.name}')
				}
				found = true
			}
		}

		if !found {
			return sqlstate_42830('there is no PRIMARY KEY or UNIQUE (${referenced_columns.map(requote_identifier(it)).join(', ')}) on ${name}')
		}

		table.foreign_keys[i] = ForeignKey{
			...key
			referenced_table:   name
			referenced_columns: referenced_columns
		}
	}
}

// key_type returns the same type for all of the types that a key can compare.
// For these types, a value of one type has the same key (see write_key_value)
// as the same value of the other type.
fn key_type(typ SQLType) SQLType {
	return match typ {
		.is_smallint, .is_integer, .is_bigint { .is_bigint }
		.is_real, .is_double_precision { .is_double_precision }
		.is_numeric, .is_decimal { .is_numeric }
		.is_character, .is_varchar, .is_clob { .is_varchar }
		.is_binary, .is_varbinary, .is_blob { .is_varbinary }
		else { typ }
	}
}

// is_comparable_key_type is true if a referencing column of type a can
// reference a column of type b. The types must be comparable. Thus, all pairs
// of numeric types are possible, and also datetimes with the same datetime
// fields (Feature T201). Both datetimes must have a time zone, or both must not
// have one.
//
// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 11
fn is_comparable_key_type(a Type, b Type) bool {
	return key_type(a.typ) == key_type(b.typ) || (a.typ.is_number() && b.typ.is_number())
}

// foreign_key_type returns the type that compares the values of a referencing
// column of type a and its referenced column of type b. Like all comparisons,
// the comparison of an exact numeric and an approximate numeric uses DOUBLE
// PRECISION. The comparison of a datetime without a time zone and a datetime
// with a time zone uses UTC.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 2 and 6
fn foreign_key_type(a SQLType, b SQLType) SQLType {
	ka, kb := key_type(a), key_type(b)
	if ka == kb {
		return ka
	}

	if a.is_datetime() {
		return if datetime_fields(a) == 'TIME' {
			SQLType.is_time_with_time_zone
		} else {
			SQLType.is_timestamp_with_time_zone
		}
	}

	if ka == .is_double_precision || kb == .is_double_precision {
		return .is_double_precision
	}

	return .is_numeric
}

// check_foreign_keys returns an error if a row in rows does not reference a row
// of the referenced table of each FOREIGN KEY of t. It also returns an error if
// the referenced row can be missing when another transaction ends:
//
// - Only some rows must reference a row (see is_referencing).
// - With MATCH FULL, a row with some (but not all) NULLs never references a
//   row.
// - With MATCH PARTIAL, vsql reads all of the rows of the referenced table to
//   find the row that a row with a NULL references (see is_partial_match). It
//   is an error if another transaction writes one of these rows (see
//   read_existing_rows).
//
// Like check_unique_constraints, the statement must write the rows before it
// calls check_foreign_keys. Thus, a row can reference a row of the same table
// that the same statement wrote. A deferred constraint is not checked (see
// defer_check).
//
// vsql finds the referenced row by its PRIMARY KEY, or by the index of its
// UNIQUE constraint (see referenced_range). Thus, it reads only the rows (or
// entries) with the same key.
//
// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 18
fn (mut f Storage) check_foreign_keys(mut conn Connection, t Table, rows []Row) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// This is the time zone of the statement. conn.now() also has the time
	// zone, but it reads the clock again.
	time_zone := conn.statement_time_zone
	for key in t.foreign_keys {
		f.check_foreign_key(mut conn, t, key, rows, time_zone)!
	}
}

// check_foreign_key is check_foreign_keys for one key of t.
fn (mut f Storage) check_foreign_key(mut conn Connection, t Table, key ForeignKey, rows []Row, time_zone i16) ! {
	referencing_rows := rows.filter(key.is_referencing(it))
	if referencing_rows.len == 0 || f.defer_check(t, key.name, key.characteristics) {
		return
	}

	// A row that another transaction writes is important only if no
	// different row has the same key. Thus, the result does not depend on
	// the order of the rows.
	referenced := f.table(key.referenced_table.storage_id())
	types := foreign_key_types(t, key.columns, referenced, key.referenced_columns)!
	has_nulls := referencing_rows.any(key.has_null(it))
	partial_rows := if has_nulls && key.match_type == 'PARTIAL' {
		f.read_existing_rows(referenced)!
	} else {
		[]Row{}
	}
	mut is_missing := false
	mut is_concurrent := false
	for row in referencing_rows {
		// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 18.b.ii and 18.b.iii
		if key.has_null(row) {
			is_missing = is_missing || key.match_type == 'FULL'
				|| !partial_rows.any(key.is_partial_match(row, it, types, time_zone))
			continue
		}

		// A row cannot reference a value that the referenced column cannot
		// hold.
		search := search_row(mut conn, row, key.columns, referenced, key.referenced_columns) or {
			is_missing = true
			continue
		}
		start, end := f.referenced_range(key, referenced, search)!
		found, concurrent := f.find_objects(start, end)!
		if !found {
			is_missing = true
			is_concurrent = is_concurrent || concurrent
		}
	}

	if is_concurrent {
		return sqlstate_40001('avoiding concurrent write on individual row')
	}

	if is_missing {
		return key.violation(t)
	}
}

// search_row returns a row of to_table with the values of the from_columns of
// row (of the same or a different table) in its to_columns. vsql uses it to
// find the rows of to_table that have the same key. The result is none when a
// column of to_table cannot hold a value exactly (see exact_cast). Then no row
// of to_table can have the same key. The values must not be NULL.
fn search_row(mut conn Connection, row Row, from_columns []string, to_table Table, to_columns []string) ?Row {
	mut data := RowData{}
	for i, column in to_columns {
		typ := (to_table.column(column) or { return none }).typ
		value := row.data.value(from_columns[i])
		stored := exact_cast(mut conn, value, typ) or { return none }
		data.set(column, stored)
	}

	return Row{
		data: data
	}
}

// referenced_range returns a range of keys (inclusive). The range finds the
// rows of referenced with the values of search in the referenced columns of the
// FOREIGN KEY. If the referenced columns are the PRIMARY KEY, these are keys of
// rows. If not, these are keys of the entries of the index of the UNIQUE
// constraint that has those columns (see resolve_foreign_keys and
// constraint_index).
fn (mut f Storage) referenced_range(key ForeignKey, referenced Table, search Row) !([]u8, []u8) {
	if is_same_columns(referenced.primary_key, key.referenced_columns) {
		mut r := search
		row_key := r.object_key(referenced)!
		return row_key, row_key.clone()
	}

	constraint := referenced.unique_constraints.filter(is_same_columns(it.columns, key.referenced_columns))[0]
	index := f.constraint_index(referenced, constraint)!
	values := index.entry_values(referenced, search)!

	return values, next_key(values)
}

// is_same_columns is true when a and b have the same columns, in any order.
fn is_same_columns(a []string, b []string) bool {
	mut sorted_a := a.clone()
	sorted_a.sort()
	mut sorted_b := b.clone()
	sorted_b.sort()

	return sorted_a == sorted_b
}

// find_objects reads the objects (rows or index entries) from start to end
// (inclusive). It returns two values:
//
// - found is true if one of the objects exists. (This transaction or a
//   committed transaction did not delete it.)
// - concurrent is true if a different active transaction created or deleted
//   one of the objects. Thus, the object can exist or not when that
//   transaction ends.
//
// Call it only inside an isolation block.
fn (mut f Storage) find_objects(start []u8, end []u8) !(bool, bool) {
	mut found := false
	mut concurrent := false
	mut iter := f.btree.new_range_iterator(start, end)
	for {
		object := iter.next() or { break }
		if f.is_concurrent_write(object) {
			concurrent = true
		} else if object.xid == 0 {
			found = true
		}
	}
	if err := iter.err {
		return err
	}

	return found, concurrent
}

// read_existing_rows returns the rows of t that exist (see
// read_existing_objects). It is an error if another transaction writes one of
// them. read_existing_rows reads all of the rows, so vsql uses it only for
// MATCH PARTIAL, which cannot find a row with a NULL by its key.
fn (mut f Storage) read_existing_rows(t Table) ![]Row {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	return f.read_existing_objects(row_key_prefix(t.id), row_key_prefix(t.id + 1))!.map(new_row_from_bytes(t,
		it.value, it.tid).for_storage())
}

// referencing_prefix returns the start of the keys of the index entries of a
// FOREIGN KEY of referencing (see foreign_key_index). These entries are for the
// rows that reference row (a row of the referenced table). The result is empty
// when no row of referencing can reference row, because the referencing columns
// cannot hold the key exactly (see search_row). The values of the key must not
// be NULL.
fn (mut f Storage) referencing_prefix(mut conn Connection, key ForeignKey, referencing Table, index Index, row Row) ![]u8 {
	search := search_row(mut conn, row, key.referenced_columns, referencing, key.columns) or {
		return []u8{}
	}

	return index.entry_prefix(referencing, search, key.columns.len)!
}

// scan_referencing_rows reads all of the rows of referencing to find the rows
// that reference one of the keys (see key_value) by the FOREIGN KEY. vsql uses
// it when the FOREIGN KEY does not have an index (see foreign_key_index). keys
// has a row of the referenced table for each key. The rows are in the order of
// the rows of the table.
//
// The second result (concurrent) is true if another active transaction
// writes or deletes a row that references one of the keys (in one of the two
// versions). Thus, the row can reference the key or not when that transaction
// ends. Call it only inside an isolation block.
fn (mut f Storage) scan_referencing_rows(key ForeignKey, referencing Table, types []Type, keys map[string]Row, time_zone i16) !([]Row, bool) {
	// vsql reads all of the objects before it puts a row together again (see
	// resolve_row), because resolve_row also reads the B-tree.
	mut objects := []PageObject{}
	mut iter := f.btree.new_range_iterator(row_key_prefix(referencing.id), row_key_prefix(referencing.id +
		1))
	for {
		objects << iter.next() or { break }
	}
	if err := iter.err {
		return err
	}

	mut rows := []Row{}
	mut concurrent := false
	for object in objects {
		is_concurrent := f.is_concurrent_write(object)
		if !is_concurrent && object.xid != 0 {
			continue
		}

		mut decoded := new_row_from_bytes(referencing, object.value, object.tid)
		row := f.resolve_row(mut decoded)!.for_storage()
		if key_value(row, key.columns, types, time_zone).bytestr() !in keys {
			continue
		}

		if is_concurrent {
			concurrent = true
		} else {
			rows << row
		}
	}

	return rows, concurrent
}

// check_referencing_rows returns an error if a row of a table that references
// t (also t itself) references a key that is in old_rows but not in new_rows.
// It also returns an error if a row can reference such a key when a different
// transaction ends. The old_rows are the rows of t that a statement deleted or
// updated, and new_rows are the rows that it wrote. vsql calls it at the end of
// the statement, after the referential actions (see
// apply_referential_actions).
//
// ISO/IEC 9075-2:2023, 4.25.2, Checking of constraints
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions
// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 15 and 17.a
//
// The referenced columns are a unique constraint (which vsql checked before),
// so a different row of t cannot have the same key. In a comparison with a
// datetime with a time zone, a datetime without a time zone is in the session
// time zone (time_zone, in minutes).
//
// check_referencing_rows reads only the entries of the index of each FOREIGN
// KEY (see foreign_key_index) that have a removed key. If the FOREIGN KEY does
// not have an index, it reads all of the rows of the table (see
// scan_referencing_rows). It does not check a deferred constraint (see
// defer_check). Instead, vsql checks all of the referencing rows of that
// constraint later.
fn (mut f Storage) check_referencing_rows(mut conn Connection, t Table, old_rows []Row, new_rows []Row, time_zone i16) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// vsql sorts the tables, so it always returns the same error.
	mut table_names := f.tables.keys()
	table_names.sort()
	for table_name in table_names {
		if !f.references(table_name, t.name.storage_id()) {
			continue
		}

		referencing := f.table(table_name)
		for key in referencing.foreign_keys {
			if key.referenced_table.storage_id() != t.name.storage_id() {
				continue
			}

			types := foreign_key_types(referencing, key.columns, t, key.referenced_columns)!
			if key.match_type == 'PARTIAL' {
				if old_rows.len > 0 && !f.defer_check(referencing, key.name, key.characteristics) {
					f.check_partial_references(key, referencing, t, types, old_rows, time_zone)!
				}
				continue
			}

			mut removed := map[string]Row{}
			for row in old_rows {
				value := key_value(row, key.referenced_columns, types, time_zone)
				if value.len > 0 {
					removed[value.bytestr()] = row
				}
			}
			for row in new_rows {
				removed.delete(key_value(row, key.referenced_columns, types, time_zone).bytestr())
			}
			if removed.len == 0 || f.defer_check(referencing, key.name, key.characteristics) {
				continue
			}

			// A row that references a removed key is an error, also when a
			// different transaction writes a row that references it.
			index := f.foreign_key_index(referencing, key) or {
				rows, concurrent := f.scan_referencing_rows(key, referencing, types,
					removed, time_zone)!
				if rows.len > 0 {
					return key.violation(referencing)
				}
				if concurrent {
					return sqlstate_40001('avoiding concurrent write on individual row')
				}
				continue
			}
			mut is_concurrent := false
			for _, row in removed {
				prefix := f.referencing_prefix(mut conn, key, referencing, index, row)!
				if prefix.len == 0 {
					continue
				}
				found, concurrent := f.find_objects(prefix, next_key(prefix))!
				if found {
					return key.violation(referencing)
				}
				is_concurrent = is_concurrent || concurrent
			}

			if is_concurrent {
				return sqlstate_40001('avoiding concurrent write on individual row')
			}
		}
	}
}

// check_partial_references is check_referencing_rows for a FOREIGN KEY of
// referencing with MATCH PARTIAL. A row that matched one of the old rows of t
// must still match a row of t (see is_partial_match). Thus, vsql reads all of
// the rows of the two tables.
//
// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 18.b.ii
fn (mut f Storage) check_partial_references(key ForeignKey, referencing Table, t Table, types []Type, old_rows []Row, time_zone i16) ! {
	referenced := f.read_existing_rows(t)!
	for row in f.read_existing_rows(referencing)! {
		if key.is_referencing(row) && old_rows.any(key.is_partial_match(row, it, types, time_zone))
			&& !referenced.any(key.is_partial_match(row, it, types, time_zone)) {
			return key.violation(referencing)
		}
	}
}

// A RowChange is a row of a table that a statement (or a referential action)
// deleted or replaced. vsql uses the new row only when the change is not a
// delete.
struct RowChange {
	old       Row
	new       Row
	is_delete bool
}

// ChangedSites are the sites (columns of rows) that the referential actions of
// a statement updated, and the rows that they deleted. A referential action
// cannot do these changes (a triggered data change violation):
//
// - Update a site to a value that is different from its value after an
//   earlier update.
// - Update a row that an earlier action deleted.
// - Delete a row that an earlier action updated.
//
// The changes of the statement are not included. vsql finds the matching rows
// when it does each action, not before the statement (General Rule 7). Thus,
// a row that the statement deleted cannot be a matching row, and a site that
// the statement updated matches only by its new value.
//
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 12 and 13
struct ChangedSites {
mut:
	// updated has the new value of each updated column, by the table and the
	// object key of the row.
	updated map[string]map[string]Value
	// deleted has the rows that the actions deleted from each table.
	deleted map[string][]Row
}

fn changed_site_key(table Table, row Row) !string {
	mut r := row

	return '${table.name.storage_id()}/${r.object_key(table)!.bytestr()}'
}

// add records the rows that a referential action deleted or replaced, where
// columns are the columns that it updated.
fn (mut s ChangedSites) add(conn &Connection, table Table, changes []RowChange, columns []string) ! {
	// The keys of the rows are from before the changes, because a row can get
	// the PRIMARY KEY of a different row (see UpdateStatementSearched).
	mut updated := map[string]map[string]Value{}
	mut before_keys := []string{}
	for change in changes {
		before := changed_site_key(table, change.old)!
		before_keys << before
		mut sites := map[string]Value{}
		if updated_sites := s.updated[before] {
			sites = updated_sites.clone()
		}
		if change.is_delete {
			if sites.len > 0 {
				return sqlstate_27000('a row of ${table.name} that was updated is deleted')
			}
			unsafe {
				s.deleted[table.name.storage_id()] << change.old
			}
			continue
		}

		for column in columns {
			value := change.new.data.value(column)
			if previous := sites[column] {
				if is_distinct(conn, previous, value)! {
					return sqlstate_27000('column ${column} of a row of ${table.name} is updated to two different values')
				}
			}
			sites[column] = value
		}
		updated[changed_site_key(table, change.new)!] = sites
	}

	for key in before_keys {
		s.updated.delete(key)
	}
	for key, sites in updated {
		s.updated[key] = sites
	}
}

// is_distinct is true if the values are distinct (8.15, <distinct predicate>).
// NULL is not distinct from NULL.
fn is_distinct(conn &Connection, a Value, b Value) !bool {
	if a.is_null || b.is_null {
		return a.is_null != b.is_null
	}

	return compare(conn, a, b)! != .is_equal
}

// ReferentialState owns the rows that a statement and its referential actions
// changed (see apply_referential_actions).
struct ReferentialState {
	time_zone i16
mut:
	sites ChangedSites
	// old has the rows of each table that the statement or an action deleted
	// or replaced.
	old map[string][]Row
	// written has the latest version of each row that the statement or an
	// action wrote (by its object key).
	written map[string]map[string]Row
}

// apply_referential_actions does the referential actions of the FOREIGN KEYs
// that reference t (also t itself), for the rows of t that a DELETE or UPDATE
// changed. Then it checks the constraints of each table that has changed rows.
// A row that a referential action deletes or replaces can have its own
// referencing rows, so this continues until there are no more changes. vsql
// checks a row that a referential action replaces like a row that an UPDATE
// changes.
//
// The statement must write the rows of t before it calls
// apply_referential_actions. apply_referential_actions checks their UNIQUE and
// FOREIGN KEY constraints after the referential actions, because a referential
// action can change a row of t when t references itself.
//
// The referencing tables are in the same catalog as t (see
// resolve_foreign_keys), so f has all of them.
//
// This always ends, also with a cycle of CASCADE keys. A change causes more
// changes only when it gives a referenced key a distinct value, which updates a
// site. An action can update each site to only one value (see ChangedSites),
// and the number of sites is finite. Thus, the number of rounds is also
// finite.
//
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 9, 10 and 17
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 12 and 13
fn apply_referential_actions(mut conn Connection, mut f Storage, t Table, changes []RowChange) ! {
	if changes.len == 0 {
		return
	}

	// If no foreign key references t, there are no actions and no rows that
	// reference the old rows. Thus, vsql checks only the new rows.
	if !f.is_referenced(t.name.storage_id()) {
		f.check_changed_rows(mut conn, t, changes)!
		return
	}

	_, time_zone := conn.session_now()
	mut state := ReferentialState{
		time_zone: time_zone
	}
	for change in changes {
		unsafe {
			state.old[t.name.storage_id()] << change.old
		}
		if !change.is_delete {
			mut row := change.new
			key := row.object_key(t)!.bytestr()
			unsafe {
				state.written[t.name.storage_id()][key] = row
			}
		}
	}

	// vsql sorts the tables, so it always changes the rows in the same order.
	mut table_names := f.tables.keys()
	table_names.sort()

	mut action_changes := map[string][]RowChange{}
	mut pending_tables := [t.name.storage_id()]
	mut pending_changes := [changes]
	for pending_tables.len > 0 {
		table := f.table(pending_tables.pop())
		table_changes := pending_changes.pop()

		for table_name in table_names {
			if !f.references(table_name, table.name.storage_id()) {
				continue
			}

			referencing := f.table(table_name)
			for key in referencing.foreign_keys {
				if key.referenced_table.storage_id() != table.name.storage_id() {
					continue
				}

				new_changes := f.referential_action(mut conn, mut state, key, referencing, table,
					table_changes)!
				if new_changes.len == 0 {
					continue
				}

				unsafe {
					action_changes[table_name] << new_changes
				}
				pending_tables << table_name
				pending_changes << new_changes
			}
		}
	}

	for table_name in table_names {
		// The checks use only the rows that changed. Each row that vsql wrote
		// replaced an old row.
		if table_name !in state.old {
			continue
		}

		table := f.table(table_name)
		mut rows := []Row{}
		if written := state.written[table_name] {
			rows = written.values()
		}
		f.check_new_rows(mut conn, table, rows)!
		f.check_referencing_rows(mut conn, table, state.old[table_name] or { []Row{} }, rows, time_zone)!
	}

	for table_name in table_names {
		table_changes := action_changes[table_name] or { []RowChange{} }
		table := f.table(table_name)
		conn.note_row_changes(table, table_changes.map(it.old), table_changes,
			none)!
	}
}

// referential_action does the referential action of key, which is a FOREIGN KEY
// of referencing, for the changes of the rows of the referenced table. It
// returns the changes of the rows of referencing (see
// apply_referential_actions).
//
// A referenced row has an action when a statement deletes it, or updates a
// referenced column that is not NULL to a different value (General Rules, 9 and
// 10). The actions are those changes, but not the changes that RESTRICT does
// not permit (restricted). For MATCH SIMPLE or FULL, keys has the old row for
// each deleted or updated key, and changes_by_key has the change of that row.
fn (mut f Storage) referential_action(mut conn Connection, mut state ReferentialState, key ForeignKey, referencing Table, table Table, table_changes []RowChange) ![]RowChange {
	table_name := referencing.name.storage_id()
	types := foreign_key_types(referencing, key.columns, table, key.referenced_columns)!
	mut actions := []RowChange{}
	mut restricted := []RowChange{}
	for change in table_changes {
		rule := if change.is_delete {
			key.delete_rule
		} else if is_updated(key, change, types, state.time_zone) {
			key.update_rule
		} else {
			''
		}
		if rule == 'RESTRICT' {
			restricted << change
		} else if rule != '' {
			actions << change
		}
	}

	if restricted.len > 0 {
		f.check_restrict(mut conn, key, referencing, table, types, restricted,
			state.old[table_name] or { []Row{} }, state.time_zone)!
	}
	if actions.len == 0 {
		return []RowChange{}
	}
	mut keys := map[string]Row{}
	mut changes_by_key := map[string]RowChange{}
	for change in actions {
		value := key_value(change.old, key.referenced_columns, types, state.time_zone)
		if value.len > 0 {
			keys[value.bytestr()] = change.old
			changes_by_key[value.bytestr()] = change
		}
	}

	// An action cannot update a row that an earlier action
	// deleted (General Rule 13). The table does not have that row,
	// so it is not one of the matching rows below.
	referenced_rows := if key.match_type == 'PARTIAL' {
		f.read_existing_rows(table)!
	} else {
		[]Row{}
	}
	for m in key.referential_matches(state.sites.deleted[table_name] or { []Row{} }, referenced_rows,
		actions, changes_by_key, types, state.time_zone) {
		if !m.referenced.is_delete || key.delete_rule != 'CASCADE' {
			return sqlstate_27000('a row of ${referencing.name} that was deleted is updated')
		}
	}

	mut referencing_rows := []Row{}
	if key.match_type == 'PARTIAL' {
		referencing_rows = f.read_existing_rows(referencing)!
	} else {
		referencing_rows = f.matching_rows(mut conn, key, referencing, types, keys,
			state.time_zone)!
	}
	matching := key.referential_matches(referencing_rows, referenced_rows, actions, changes_by_key,
		types, state.time_zone)
	if matching.len == 0 {
		return []RowChange{}
	}

	check_constraints := new_check_constraints(mut conn, referencing)!
	generated_columns := new_generated_columns(mut conn, referencing)!
	mut new_changes := []RowChange{}
	for m in matching {
		row := m.row
		rule := if m.referenced.is_delete { key.delete_rule } else { key.update_rule }
		if rule == 'CASCADE' && m.referenced.is_delete {
			new_changes << RowChange{
				old:       row
				is_delete: true
			}
			continue
		}

		new_changes << RowChange{
			old: row
			new: referential_row(mut conn, key, m, rule, referencing, types, state.time_zone,
				generated_columns, check_constraints)!
		}
	}

	state.sites.add(conn, referencing, new_changes, key.columns)!

	// Like an UPDATE, vsql deletes a row that gets a new PRIMARY
	// KEY, and writes it again only after it deletes all of these
	// rows.
	mut moved := []Row{}
	for change in new_changes {
		mut before := change.old
		unsafe {
			state.old[table_name] << before
		}
		before_key := before.object_key(referencing)!.bytestr()
		unsafe {
			state.written[table_name].delete(before_key)
		}
		if change.is_delete {
			f.delete_row(table_name, mut before)!
			continue
		}

		mut after := change.new
		if before.object_key(referencing)! != after.object_key(referencing)! {
			f.delete_row(table_name, mut before)!
			moved << after
		} else {
			f.update_row(before, mut after, referencing)!
			after_key := after.object_key(referencing)!.bytestr()
			unsafe {
				state.written[table_name][after_key] = after
			}
		}
	}
	for mut row in moved {
		f.write_row(mut row, referencing)!
		row_key := row.object_key(referencing)!.bytestr()
		unsafe {
			state.written[table_name][row_key] = row
		}
	}

	return new_changes
}

// referential_row is the row of the match m after the referential action rule.
fn referential_row(mut conn Connection, key ForeignKey, m ReferentialMatch, rule string, referencing Table, types []Type, time_zone i16, generated_columns GeneratedColumns, check_constraints CheckConstraints) !Row {
	mut after := Row{
		id:   m.row.id
		tid:  m.row.tid
		data: m.row.data.clone()
	}
	for i in key.changed_columns(m, types, time_zone) {
		column_name := key.columns[i]
		column := referencing.column(column_name)!
		new_value := match rule {
			'CASCADE' {
				cascaded_value(mut conn, referencing, column, m.referenced.new.data.value(key.referenced_columns[i]))!
			}
			'SET NULL' {
				insert_value(mut conn, map[string]Value{}, referencing, column, ContextuallyTypedValueSpecification(NullSpecification{}))!
			}
			else {
				insert_value(mut conn, map[string]Value{}, referencing, column, ContextuallyTypedValueSpecification(DefaultSpecification{}))!
			}
		}
		after.data.set(column_name, new_value)
	}
	generated_columns.apply(mut conn, mut after)!
	check_constraints.verify(mut conn, after)!

	return after
}

// check_changed_rows checks the new row of each change that is not a delete
// (see check_new_rows), for a table that no FOREIGN KEY references. A row can
// change more than one time, so only its last version is checked.
fn (mut f Storage) check_changed_rows(mut conn Connection, t Table, changes []RowChange) ! {
	mut rows := []Row{cap: changes.len}
	if changes.len == 1 {
		if !changes[0].is_delete {
			rows << changes[0].new
		}
	} else {
		mut written := map[string]Row{}
		for change in changes {
			if !change.is_delete {
				mut row := change.new
				written[row.object_key(t)!.bytestr()] = row
			}
		}
		rows = written.values()
	}
	stored := f.table(t.name.storage_id())
	f.check_new_rows(mut conn, stored, rows)!
}

// check_new_rows checks the unique indexes, the unique constraints and the
// foreign keys of t for rows.
fn (mut f Storage) check_new_rows(mut conn Connection, t Table, rows []Row) ! {
	f.check_unique_indexes(t, rows)!
	f.check_unique_constraints(t, rows)!
	f.check_foreign_keys(mut conn, t, rows)!
}

// check_restrict returns an error (23001) if a row of the referencing table
// references the old row of one of the restricted changes. These are the
// changes of referenced rows that RESTRICT does not permit. Unlike NO ACTION,
// vsql checks RESTRICT when it finds the change, and not at the end of the
// statement. It also checks RESTRICT when the FOREIGN KEY is deferred.
//
// The matching rows are the rows from before the statement (General Rule 7).
// Thus, a row of the referencing table that this statement (or one of its
// referential actions) deleted or replaced is also a matching row. These rows
// are the old rows of the referencing table (old). For example, a DELETE of all
// of the rows of a table that references itself is an error.
//
// With MATCH PARTIAL, only a unique matching row is an error (see
// is_restricted_partial).
//
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 9.a.iv, 9.b.iv, 10.a.iv and 10.b.iv
fn (mut f Storage) check_restrict(mut conn Connection, key ForeignKey, referencing Table, referenced Table, types []Type, restricted []RowChange, old []Row, time_zone i16) ! {
	mut is_matched := false
	if key.match_type == 'PARTIAL' {
		mut rows := old.clone()
		rows << f.read_existing_rows(referencing)!
		is_matched = key.is_restricted_partial(rows, referenced, f.read_existing_rows(referenced)!,
			restricted, types, time_zone)!
	} else {
		mut keys := map[string]Row{}
		for change in restricted {
			value := key_value(change.old, key.referenced_columns, types, time_zone)
			if value.len > 0 {
				keys[value.bytestr()] = change.old
			}
		}
		is_matched = keys.len > 0
			&& (old.any(key_value(it, key.columns, types, time_zone).bytestr() in keys)
				|| f.matching_rows(mut conn, key, referencing, types, keys, time_zone)!.len > 0)
	}

	if is_matched {
		return sqlstate_23001('FOREIGN KEY (${key.columns.map(requote_identifier(it)).join(', ')}) REFERENCES ${key.referenced_table} (${key.referenced_columns.map(requote_identifier(it)).join(', ')}) on ${referencing.name}',
			referencing.constraint_identifier(key.name), referencing.name)
	}
}

// is_restricted_partial is true if one of rows (of the referencing table) is a
// unique matching row of the old row of one of the restricted changes, for
// MATCH PARTIAL. A unique matching row matches the old row (see
// is_partial_match), and does not match a different row of the referenced table
// (referenced_rows, which exist now).
//
// The association with each other row that the statement deleted or updated is
// dropped (General Rule 7), so referenced_rows does not have these rows. The
// new row of an update is the same row. Thus, a row that still matches it
// (because the updated columns are NULL in the row) is still a unique matching
// row.
//
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 7, 9.b.iv and 10.b.iv
fn (k ForeignKey) is_restricted_partial(rows []Row, referenced Table, referenced_rows []Row, restricted []RowChange, types []Type, time_zone i16) !bool {
	for change in restricted {
		mut same := []u8{}
		if !change.is_delete {
			mut after := change.new
			same = after.object_key(referenced)!
		}
		mut others := []Row{}
		for row in referenced_rows {
			mut other := row
			if same.len == 0 || other.object_key(referenced)! != same {
				others << row
			}
		}

		for row in rows {
			if k.is_referencing(row) && k.is_partial_match(row, change.old, types, time_zone)
				&& !others.any(k.is_partial_match(row, it, types, time_zone)) {
				return true
			}
		}
	}

	return false
}

// A ReferentialMatch is a matching row of a referential action. This is a row
// of the referencing table that references a deleted or updated row of the
// referenced table.
struct ReferentialMatch {
	row        Row
	referenced RowChange
}

// is_updated is true if change updates a referenced column of the FOREIGN KEY
// (see is_updated_column).
fn is_updated(key ForeignKey, change RowChange, types []Type, time_zone i16) bool {
	for i, column in key.referenced_columns {
		if is_updated_column(change, column, types[i], time_zone) {
			return true
		}
	}

	return false
}

// is_updated_column is true if change updates a referenced column that is not
// NULL to a different value (also NULL).
//
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 10
fn is_updated_column(change RowChange, column string, typ Type, time_zone i16) bool {
	old := key_value(change.old, [column], [typ], time_zone)

	return old.len > 0 && old != key_value(change.new, [column], [typ], time_zone)
}

// referential_matches returns the rows (of the referencing table) that are
// matching rows of one of the actions. The actions are the changes of the
// referenced rows that have a referential action:
//
// - With MATCH SIMPLE or FULL, a row matches the action that has the same key
//   (in changes_by_key).
// - With MATCH PARTIAL, only a unique matching row has an action. A unique
//   matching row matches the old row of an action, and does not match a row of
//   the referenced table (referenced) now.
//
// A row can match more than one deleted or updated row. But then it was a
// unique matching row of only one of them. When the statement deleted or
// updated each other row, it dropped the association with that row (General
// Rule 7). A row that matches only the new row of an update is not a matching
// row. But its columns do not change in any case (see changed_columns).
//
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 6 and 7
fn (k ForeignKey) referential_matches(rows []Row, referenced []Row, actions []RowChange, changes_by_key map[string]RowChange, types []Type, time_zone i16) []ReferentialMatch {
	mut matches := []ReferentialMatch{}
	for row in rows {
		if k.match_type != 'PARTIAL' {
			if change := changes_by_key[key_value(row, k.columns, types, time_zone).bytestr()] {
				matches << ReferentialMatch{row, change}
			}
			continue
		}

		if !k.is_referencing(row) || referenced.any(k.is_partial_match(row, it, types, time_zone)) {
			continue
		}
		for change in actions {
			if k.is_partial_match(row, change.old, types, time_zone) {
				matches << ReferentialMatch{row, change}
				break
			}
		}
	}

	return matches
}

// changed_columns returns the indexes of the columns of the FOREIGN KEY that
// the referential action of m changes:
//
// - A delete changes all of the columns.
// - An update changes only the columns of an updated referenced column (see
//   is_updated_column). But SET NULL with MATCH FULL changes all of the
//   columns.
// - Otherwise, an update does not change a column that is NULL in the row
//   (only a row of a MATCH PARTIAL can have a NULL).
//
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 9.a.ii.1, 9.a.iii.1, 9.b.ii.1 and 9.b.iii.1
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 10.a.i.1, 10.a.ii.1.A, 10.a.ii.2.A and 10.a.iii.1
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 10.b.i.1, 10.b.ii.1 and 10.b.iii.1
fn (k ForeignKey) changed_columns(m ReferentialMatch, types []Type, time_zone i16) []int {
	is_every_column := m.referenced.is_delete
		|| (k.match_type == 'FULL' && k.update_rule == 'SET NULL')
	mut columns := []int{}
	for i, column in k.columns {
		if is_every_column || (is_updated_column(m.referenced, k.referenced_columns[i], types[i],
			time_zone) && !m.row.data.value(column).is_null) {
			columns << i
		}
	}

	return columns
}

// matching_rows returns the rows of the referencing table that reference one of
// the keys (see key_value) of the referenced table by the FOREIGN KEY. keys has
// a row of the referenced table for each key. vsql finds the rows with the
// index of the FOREIGN KEY (see referencing_prefix). If there is no index, it
// reads all of the rows (see scan_referencing_rows). The result is in the order
// of the rows of the table. The referential action changes the matching rows,
// so it is an error if a different transaction writes one of them.
//
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 6
fn (mut f Storage) matching_rows(mut conn Connection, key ForeignKey, referencing Table, types []Type, keys map[string]Row, time_zone i16) ![]Row {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	index := f.foreign_key_index(referencing, key) or {
		return f.scan_matching_rows(key, referencing, types, keys, time_zone)
	}
	mut matching := map[string]Row{}
	for _, referenced_row in keys {
		prefix := f.referencing_prefix(mut conn, key, referencing, index, referenced_row)!
		if prefix.len == 0 {
			continue
		}
		for entry in f.read_existing_objects(prefix, next_key(prefix))! {
			mut row_key := row_key_prefix(referencing.id)
			row_key << index.entry_row_id(referencing, entry.key)!
			for object in f.read_existing_objects(row_key, row_key)! {
				mut decoded := new_row_from_bytes(referencing, object.value, object.tid)
				row := f.resolve_row(mut decoded)!.for_storage()
				if key_value(row, key.columns, types, time_zone).bytestr() in keys {
					matching[row_key.bytestr()] = row
				}
			}
		}
	}

	mut row_keys := matching.keys()
	row_keys.sort()

	return row_keys.map(matching[it] or { Row{} })
}

// scan_matching_rows is matching_rows for a table without an index of the
// foreign key.
fn (mut f Storage) scan_matching_rows(key ForeignKey, referencing Table, types []Type, keys map[string]Row, time_zone i16) ![]Row {
	rows, concurrent := f.scan_referencing_rows(key, referencing, types, keys, time_zone)!
	if concurrent {
		return sqlstate_40001('avoiding concurrent write on individual row')
	}

	return rows
}

// read_existing_objects returns the objects (index entries or rows) from start
// to end (inclusive) that exist. (This transaction or a committed transaction
// did not delete them.) It is an error if a different active transaction
// created or deleted one of them. Call it only inside an isolation block.
fn (mut f Storage) read_existing_objects(start []u8, end []u8) ![]PageObject {
	mut objects := []PageObject{}
	mut iter := f.btree.new_range_iterator(start, end)
	for {
		object := iter.next() or { break }
		if f.is_concurrent_write(object) {
			return sqlstate_40001('avoiding concurrent write on individual row')
		}
		if object.xid == 0 {
			objects << object
		}
	}
	if err := iter.err {
		return err
	}

	return objects
}

// referencing_tables are the names of the other tables that reference t.
fn (f &Storage) referencing_tables(t Table) []Identifier {
	mut names := []Identifier{}
	for _, table in f.tables {
		if table.name.storage_id() == t.name.storage_id() {
			continue
		}

		for key in table.foreign_keys {
			if key.referenced_table.storage_id() == t.name.storage_id() {
				names << table.name
				break
			}
		}
	}

	return names
}

// drop_foreign_keys_referencing drops the FOREIGN KEYs of the other tables that
// reference one of the tables in table_names (by their storage_id). A DROP
// TABLE or DROP SCHEMA with CASCADE drops the tables in table_names.
//
// ISO/IEC 9075-2:2023, 11.31, <drop table statement>, General Rules, 3
fn (mut f Storage) drop_foreign_keys_referencing(table_names []string) ! {
	// vsql sorts the tables, so it always changes them in the same order.
	mut names := f.tables.keys()
	names.sort()
	for name in names {
		if name in table_names {
			continue
		}

		mut table := f.table(name)
		keys := table.foreign_keys.filter(it.referenced_table.storage_id() !in table_names)
		if keys.len != table.foreign_keys.len {
			table.foreign_keys = keys
			f.update_table(table)!
		}
	}
}

// foreign_key_types returns the types that compare the columns of a FOREIGN KEY
// of referencing and the columns of referenced (see foreign_key_type and
// key_value).
fn foreign_key_types(referencing Table, columns []string, referenced Table, referenced_columns []string) ![]Type {
	mut types := []Type{}
	for i, column in columns {
		referenced_type := referenced.column(referenced_columns[i])!.typ
		types << Type{
			typ:       foreign_key_type(referencing.column(column)!.typ.typ, referenced_type.typ)
			collation: referenced_type.collation
		}
	}

	return types
}

// cascaded_value returns the new value of a referencing column for an ON UPDATE
// CASCADE. This is the new value of the referenced column, cast to the type of
// the referencing column. A NULL in a NOT NULL column is an error.
fn cascaded_value(mut conn Connection, referencing Table, column Column, value Value) !Value {
	v := cast(mut conn, value, column.typ)!
	if column.not_null && v.is_null {
		return sqlstate_23502(referencing, column.name.sub_entity_name)
	}

	return v
}

// referential_constraint_definition is a <referential constraint definition>.
fn (mut p Parser) referential_constraint_definition() !ReferentialConstraintDefinition {
	p.expect(token_foreign)!
	p.expect(token_key)!
	p.expect(token_operator_left_paren)!
	columns := p.column_name_list()!
	p.expect(token_operator_right_paren)!

	return new_referential_constraint_definition(columns, p.references_specification()!)
}

// references_specification is a <references specification>. A MATCH is flagged
// with F741, an ON UPDATE with F701 and an ON DELETE with F191.
fn (mut p Parser) references_specification() !ReferentialConstraintDefinition {
	p.expect(token_references)!
	referenced_table := p.table_name()!
	mut referenced_columns := []Identifier{}
	if p.accept(token_operator_left_paren) {
		referenced_columns = p.column_name_list()!
		p.expect(token_operator_right_paren)!
	}
	mut match_type := ''
	if p.accept(token_match) {
		match_type = p.match_type() or { return unhandled() }
		p.flag('F741')
	}

	mut update_rule := ''
	mut delete_rule := ''
	// An ON UPDATE and an ON DELETE can be in the two orders, but each one
	// only one time.
	for _ in 0 .. 2 {
		if !p.accept(token_on) {
			break
		}
		if update_rule == '' && (delete_rule != '' || p.peek() == token_update) {
			p.expect(token_update)!
			update_rule = p.referential_action()!
		} else {
			p.expect(token_delete)!
			delete_rule = p.referential_action()!
		}
	}
	if update_rule != '' {
		p.flag('F701')
	}
	if delete_rule != '' {
		p.flag('F191')
	}

	return ReferentialConstraintDefinition{
		referenced_table:   referenced_table
		referenced_columns: referenced_columns
		match_type:         match_type
		update_rule:        update_rule
		delete_rule:        delete_rule
	}
}

// referential_action is a <referential action>. RESTRICT is flagged with T191.
fn (mut p Parser) referential_action() !string {
	token := p.peek()
	p.pos++
	match token {
		token_cascade {
			return 'CASCADE'
		}
		token_set {
			if p.accept(token_null) {
				return 'SET NULL'
			}
			p.expect(token_default)!
			return 'SET DEFAULT'
		}
		token_restrict {
			p.flag('T191')
			return 'RESTRICT'
		}
		token_no {
			p.expect(token_action)!
			return 'NO ACTION'
		}
		else {
			return unhandled()
		}
	}
}
