module vsql

// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>
//
// This file contains UNIQUE and PRIMARY KEY constraints.
//
// The grammar needs at least one column for a UNIQUE, PRIMARY KEY or FOREIGN
// KEY, which is the assertion of ISO/IEC 9075-11:2006, 6.3,
// KEY_DEGREE_GREATER_THAN_OR_EQUAL_TO_1 assertion.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.25.3.2, Unique constraints

// The name is empty when the constraint does not have a <constraint name
// definition> (see Table.name_constraints).
struct UniqueConstraintDefinition {
	name            Identifier
	columns         []Identifier
	is_primary_key  bool
	characteristics ConstraintCharacteristics
	// nulls_not_distinct is NULLS NOT DISTINCT (F292). Without a <unique null
	// treatment>, the constraint is NULLS DISTINCT.
	nulls_not_distinct bool
}

// A UniqueConstraint is a UNIQUE (not the PRIMARY KEY) of a table, with the
// names of its columns.
//
// Without a <unique null treatment>, the null treatment is
// implementation-defined. In vsql, it is NULLS DISTINCT, so the file has only
// NULLS NOT DISTINCT (see str).
//
// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, Syntax Rules, 5
// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, General Rules, 2.d
struct UniqueConstraint {
	name            string
	columns         []string
	characteristics ConstraintCharacteristics
	// nulls_not_distinct is UNIQUE NULLS NOT DISTINCT, where NULLs are the same
	// as each other (see check_unique_constraints).
	nulls_not_distinct bool
	// is_primary_key is true only for a DEFERRABLE PRIMARY KEY. It is not in
	// Table.unique_constraints (see unique_constraints_to_check).
	is_primary_key bool
}

// str returns the constraint as the file has it in the CREATE TABLE (see
// Table.bytes).
fn (c UniqueConstraint) str() string {
	null_treatment := if c.nulls_not_distinct { ' NULLS NOT DISTINCT' } else { '' }
	return 'UNIQUE${null_treatment} (${c.columns.map(delimit_identifier(it)).join(', ')})${c.characteristics}'
}

// check_primary_key returns an error if a row with the same PRIMARY KEY as r
// is in t, or can be in t when another transaction ends. Call it only inside
// an isolation block. A PRIMARY KEY column cannot be NULL (see
// Column.not_null).
//
// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, Syntax Rules, 6.e.i
// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, General Rules, 3
fn (mut f Storage) check_primary_key(mut r Row, t Table) ! {
	if t.key_columns().len == 0 {
		return
	}

	// The check only examines the objects, and it does not change the B-tree.
	key := r.object_key(t)!
	mut iter := f.btree.new_peek_iterator(key, key)
	for {
		object := iter.next() or { break }
		if f.is_concurrent_write(object) {
			return sqlstate_40001('avoiding concurrent write on individual row')
		}

		// Otherwise, the row exists unless it was deleted (by this or a
		// committed transaction).
		if object.xid == 0 {
			return sqlstate_23505('PRIMARY KEY on ${t.name}', t.constraint_identifier(t.primary_key_name),
				t.name)
		}
	}
	if err := iter.err {
		return err
	}
}

// check_unique_constraints returns an error if a row in rows and a different
// row in t have equal values for a UNIQUE constraint. It also
// returns an error if a different row can have the same values when another
// transaction ends. A row with a NULL in one of the columns never conflicts.
//
// The statement must write all of its rows before it calls
// check_unique_constraints, so that UPDATE t SET u = u + 1 works. A deferred
// constraint is not checked (see defer_check).
//
// check_unique_constraints reads only the entries of the index of the
// constraint (see constraint_index) that have the same values.
//
// ISO/IEC 9075-2:2023, 4.25.2, Checking of constraints
// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, Syntax Rules, 6.d.ii
// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, General Rules, 3
//
// With NULLS NOT DISTINCT, a NULL is the same as a different NULL. Thus, a row
// with a NULL conflicts with a different row that has the same values, with
// NULLs in the same columns. This is also true when all of the values are NULL
// (the standard lets each implementation decide this).
//
// ISO/IEC 9075-2:2023, 4.25.3.2, Unique constraints
// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, General Rules, 2.d
fn (mut f Storage) check_unique_constraints(t Table, rows []Row) ! {
	f.check_unique_list(t, t.unique_constraints_to_check(), rows)!
}

// check_unique_list is check_unique_constraints for some of the UNIQUE
// constraints of t (see Table.unique_constraints_to_check).
fn (mut f Storage) check_unique_list(t Table, constraints []UniqueConstraint, rows []Row) ! {
	if rows.len == 0 {
		return
	}

	for constraint in constraints {
		if f.defer_check(t, constraint.name, constraint.characteristics) {
			continue
		}

		index := f.constraint_index(t, constraint)!
		kind := if constraint.is_primary_key { 'PRIMARY KEY' } else { 'UNIQUE' }
		for row in rows {
			if f.has_duplicate_entry(index, t, row, !constraint.nulls_not_distinct)! {
				return sqlstate_23505('${kind} (${constraint.columns.map(requote_identifier(it)).join(', ')}) on ${t.name}',
					t.constraint_identifier(constraint.name), t.name)
			}
		}
	}
}

// key_value returns the values of the columns in a row, encoded as the types
// (which are in the same order as the columns). The result is empty if one of
// the values is NULL.
fn key_value(row Row, columns []string, types []Type, time_zone i16) []u8 {
	mut key := new_empty_bytes()
	for i, column in columns {
		value := row.data.value(column)
		if value.is_null {
			return []u8{}
		}
		write_key_value(mut key, key_type_value(value, types[i].typ, time_zone), types[i])
	}

	return key.bytes()
}

// key_type_value changes an exact numeric value, or a datetime without a time
// zone, to the type that a key uses to compare it (see foreign_key_type). A
// datetime without a time zone is in the session time zone (time_zone, in
// minutes). Other values already have that type.
fn key_type_value(value Value, typ SQLType, time_zone i16) Value {
	match value.typ.typ {
		.is_time_without_time_zone, .is_timestamp_without_time_zone {
			if typ == .is_time_with_time_zone || typ == .is_timestamp_with_time_zone {
				mut t := value.time_value()
				t.time_zone = time_zone
				return Value{
					typ: value.typ
					v:   InternalValue{
						time_value: box_time(t)
					}
				}
			}
		}
		.is_smallint, .is_integer, .is_bigint {
			if typ == .is_double_precision {
				return new_double_precision_value(f64(value.int_value()))
			}
			if typ == .is_numeric {
				return new_numeric_value(value.int_value().str())
			}
		}
		.is_numeric, .is_decimal {
			if typ == .is_double_precision {
				return new_double_precision_value(value.numeric_value().f64())
			}
		}
		else {}
	}

	return value
}

// is_concurrent_write is true if a different active transaction created or
// deleted the object. Thus, the object can be in the table or not when that
// transaction ends. Call it only inside an isolation block.
//
// For a REPEATABLE READ transaction, it is also true when a different
// transaction created or deleted the object after the snapshot (first
// committer wins). If not, the transaction can change a row without the
// latest change to it (or a row that a different transaction deleted), and
// that latest change is lost. Also, a constraint check can use rows that are
// not the latest. No isolation level permits this (ISO/IEC 9075-2:2023, 4.43.4,
// Isolation levels of SQL-transactions).
fn (mut f Storage) is_concurrent_write(object PageObject) bool {
	if f.snapshot_isolation {
		return (object.tid != f.transaction_id
			&& !f.transaction_snapshot.is_committed(object.tid))
			|| (object.xid != 0 && object.xid != f.transaction_id
				&& !f.transaction_snapshot.is_committed(object.xid))
	}

	return (object.tid != f.transaction_id && f.header.active_transaction_ids.exists(object.tid))
		|| (object.xid != 0 && object.xid != f.transaction_id
			&& f.header.active_transaction_ids.exists(object.xid))
}

// unique_constraint_definition is a <unique constraint definition>. A <unique
// null treatment> is flagged with F292.
fn (mut p Parser) unique_constraint_definition() !UniqueConstraintDefinition {
	is_primary_key := p.unique_specification()!
	mut nulls_not_distinct := false
	if !is_primary_key && p.accept(token_nulls) {
		nulls_not_distinct = p.accept(token_not)
		p.expect(token_distinct)!
		p.flag('F292')
	}
	p.expect(token_operator_left_paren)!
	columns := p.column_name_list()!
	p.expect(token_operator_right_paren)!

	return UniqueConstraintDefinition{
		columns:            columns
		is_primary_key:     is_primary_key
		nulls_not_distinct: nulls_not_distinct
	}
}

// unique_specification is a <unique specification>: true for PRIMARY KEY, false
// for UNIQUE.
fn (mut p Parser) unique_specification() !bool {
	if p.accept(token_unique) {
		return false
	}
	p.expect(token_primary)!
	p.expect(token_key)!

	return true
}
