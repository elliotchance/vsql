module vsql

// ISO/IEC 9075-2:2023, 10.8, <constraint name definition> and <constraint
// characteristics>
//
// This file contains the CONSTRAINT name of a constraint, and its
// characteristics (DEFERRABLE and INITIALLY DEFERRED).
//
// ISO/IEC 9075-1:2023, 4.8.5.4, Table constraints

// ConstraintCharacteristics are the <constraint characteristic>s of a
// constraint (DEFERRABLE, NOT DEFERRABLE, INITIALLY DEFERRED or INITIALLY
// IMMEDIATE), in the order of the SQL. The file has them in the same order (see
// str).
struct ConstraintCharacteristics {
	clauses []string
}

// add returns the characteristics with one more characteristic. It returns an
// error for:
//
// - A second DEFERRABLE or NOT DEFERRABLE.
// - A second INITIALLY.
// - INITIALLY DEFERRED and NOT DEFERRABLE together.
//
// ISO/IEC 9075-2:2023, 10.8, <constraint name definition> and <constraint characteristics>, Syntax Rules, 2.a.i
fn (c ConstraintCharacteristics) add(clause string) !ConstraintCharacteristics {
	mut clauses := c.clauses.clone()
	clauses << clause
	// A loop, because -autofree does not free the result of filter()
	// (https://github.com/vlang/v/issues/33831).
	mut deferrable := 0
	for i in 0 .. clauses.len {
		if clauses[i].ends_with('DEFERRABLE') {
			deferrable++
		}
	}
	if deferrable > 1 || clauses.len - deferrable > 1
		|| ('INITIALLY DEFERRED' in clauses && clauses.contains('NOT DEFERRABLE')) {
		return sqlstate_42601(prefixed_join('invalid constraint characteristics: ',
			clauses, ' '))
	}

	return ConstraintCharacteristics{clauses}
}

// is_deferrable is true unless the constraint is NOT DEFERRABLE. DEFERRABLE is
// implicit for INITIALLY DEFERRED, otherwise NOT DEFERRABLE is implicit when
// neither DEFERRABLE nor NOT DEFERRABLE is given, which includes a constraint
// without any <constraint characteristics>.
//
// ISO/IEC 9075-2:2023, 10.8, <constraint name definition> and <constraint characteristics>, Syntax Rules, 2.a.ii and 2.b
// ISO/IEC 9075-2:2023, 11.6, <table constraint definition>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 10.8, <constraint name definition> and <constraint characteristics>, General Rules, 2
fn (c ConstraintCharacteristics) is_deferrable() bool {
	return 'DEFERRABLE' in c.clauses || 'INITIALLY DEFERRED' in c.clauses
}

// is_initially_deferred is true when the constraint mode of the constraint is
// deferred at the start of each transaction. Otherwise, the constraint mode is
// immediate, which is the same as an implicit INITIALLY IMMEDIATE.
//
// ISO/IEC 9075-2:2023, 10.8, <constraint name definition> and <constraint characteristics>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 10.8, <constraint name definition> and <constraint characteristics>, General Rules, 3
fn (c ConstraintCharacteristics) is_initially_deferred() bool {
	return 'INITIALLY DEFERRED' in c.clauses
}

// str returns the characteristics, each after a space. The file has this text
// after the constraint (see Table.bytes).
fn (c ConstraintCharacteristics) str() string {
	if c.clauses.len == 0 {
		return ''
	}

	// A join, not a map(), because -autofree does not free the array of a
	// map() that is a receiver. A local, because -autofree does not free a
	// call result that is an operand.
	joined := c.clauses.join(' ')
	return ' ' + joined
}

// with_constraint_characteristic adds a <constraint characteristic> to the last
// element. A column constraint is an element after its column (see
// add_column_constraint). The last element must be a constraint, not a column
// or a LIKE clause.
//
// It changes elements, and does not return a new list, because -autofree does
// not free the old value of a variable that gets a new value
// (https://github.com/vlang/v/issues/33541).
fn with_constraint_characteristic(mut elements []TableElement, clause string) ! {
	// The new element comes before the change, because the match can return an
	// error. Each characteristics is a local, because -autofree frees a local
	// when the error returns, but not a struct update that the error stops.
	element := elements.last()
	updated := match element {
		Column, LikeClause {
			return sqlstate_42601('${clause} must follow a constraint')
		}
		CheckConstraintDefinition {
			characteristics := element.characteristics.add(clause)!
			TableElement(CheckConstraintDefinition{
				...element
				characteristics: characteristics
			})
		}
		NotNullConstraint {
			characteristics := element.characteristics.add(clause)!
			TableElement(NotNullConstraint{
				...element
				characteristics: characteristics
			})
		}
		UniqueConstraintDefinition {
			characteristics := element.characteristics.add(clause)!
			TableElement(UniqueConstraintDefinition{
				...element
				characteristics: characteristics
			})
		}
		ReferentialConstraintDefinition {
			characteristics := element.characteristics.add(clause)!
			TableElement(ReferentialConstraintDefinition{
				...element
				characteristics: characteristics
			})
		}
	}
	elements[elements.len - 1] = updated
}

// constraint_key identifies a constraint in a catalog, because its name is
// unique in its schema.
fn constraint_key(t Table, name string) string {
	return '${t.name.schema_name}.${name}'
}

// set_constraint_mode sets the constraint mode of a constraint of t, which
// must be deferrable.
//
// ISO/IEC 9075-2:2023, 17.4, <set constraints mode statement>, Syntax Rules, 2
fn (mut f Storage) set_constraint_mode(t Table, name string, characteristics ConstraintCharacteristics, is_deferred bool) ! {
	if !characteristics.is_deferrable() {
		return sqlstate_42601('constraint ${name} is not DEFERRABLE')
	}

	// The values that this changes live longer than the statement (see
	// arena_pause). vsql makes the key in the arena of the statement, and the
	// map keeps a copy.
	key := constraint_key(t, name)
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	f.constraint_modes[key] = is_deferred
}

// set_all_constraint_modes sets the constraint mode of every deferrable
// constraint, for ALL.
//
// ISO/IEC 9075-2:2023, 17.4, <set constraints mode statement>, General Rules, 2.a and 3.a
fn (mut f Storage) set_all_constraint_modes(is_deferred bool) {
	for _, t in f.tables {
		for column_name, characteristics in t.deferrable_not_nulls {
			f.set_constraint_mode(t, t.not_null_names[column_name], characteristics, is_deferred) or {
				// A constraint that is not DEFERRABLE keeps its mode.
				unsafe { free_error(err) }
			}
		}
		// A local, because -autofree does not free a call result that is a
		// loop container.
		unique_constraints := t.unique_constraints_to_check()
		for constraint in unique_constraints {
			f.set_constraint_mode(t, constraint.name, constraint.characteristics, is_deferred) or {
				// A constraint that is not DEFERRABLE keeps its mode.
				unsafe { free_error(err) }
			}
		}
		for key in t.foreign_keys {
			f.set_constraint_mode(t, key.name, key.characteristics, is_deferred) or {
				// A constraint that is not DEFERRABLE keeps its mode.
				unsafe { free_error(err) }
			}
		}
		for constraint in t.check_constraints {
			f.set_constraint_mode(t, constraint.name.entity_name, constraint.characteristics,
				is_deferred) or {
				// A constraint that is not DEFERRABLE keeps its mode.
				unsafe { free_error(err) }
			}
		}
	}
}

// end_constraint_modes forgets the constraint modes and deferred checks at the
// end of a transaction, so that the next one starts with the initial
// constraint modes. A new SQL-session also starts with them, rather than with
// every constraint immediate.
//
// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 10.b.ii
// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 2.h.ii.2
// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 13.n
// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 6.b.ii.2.C.II
fn (mut f Storage) end_constraint_modes() {
	// The values that this changes live longer than the statement (see
	// arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	f.constraint_modes.clear()
	f.deferred_checks.clear()
	arena_free_handle(f.checks_arena)
	f.checks_arena = unsafe { nil }
}

// is_deferred is true if the constraint mode of a constraint of t is deferred.
// Outside of a transaction, the constraint mode is always immediate, because a
// statement on its own is in a transaction that ends with the statement.
fn (f Storage) is_deferred(t Table, name string, characteristics ConstraintCharacteristics) bool {
	if f.transaction_state != .active || !characteristics.is_deferrable() {
		return false
	}

	return f.constraint_modes[constraint_key(t, name)] or {
		characteristics.is_initially_deferred()
	}
}

// defer_check is true if a constraint of t is deferred, so the statement must
// not check it. defer_check records the constraint, so that
// check_deferred_constraints checks it when it becomes immediate.
fn (mut f Storage) defer_check(t Table, name string, characteristics ConstraintCharacteristics) bool {
	if !f.is_deferred(t, name, characteristics) {
		return false
	}

	// A constraint is always of the same table.
	key := constraint_key(t, name)
	if key in f.deferred_checks {
		return true
	}

	f.add_deferred_check(key, t.name.storage_id())
	return true
}

// add_deferred_check records the storage ID of the table of a deferred
// constraint (see defer_check). The map lives longer than the statement (see
// arena_pause), and it keeps a copy of the key. The function copies the storage
// ID into checks_arena, because the copies of the map (for example, the copy of
// a savepoint) share it. All of these copies end with the transaction.
fn (mut f Storage) add_deferred_check(key string, storage_id string) {
	mut paused := unsafe { nil }
	if isnil(f.checks_arena) {
		h, p := kept_arena_begin()
		f.checks_arena = h
		paused = p
	} else {
		paused = kept_arena_push(f.checks_arena)
	}
	id := storage_id.clone()
	kept_arena_pop(f.checks_arena, paused)
	arena_h := arena_pause()
	f.deferred_checks[key] = id
	arena_resume(arena_h)
}

// check_deferred_constraints checks each constraint that a statement did not
// check (see defer_check), and that is now immediate, against all of the rows
// of its table:
//
// - If the constraint is still deferred, defer_check records it again.
// - If a statement dropped the constraint or its table, vsql does not check it.
fn (mut conn Connection) check_deferred_constraints() ! {
	for _, mut catalog in conn.catalogs {
		mut keys := catalog.storage.deferred_checks.keys()
		keys.sort()
		for key in keys {
			storage_id := catalog.storage.deferred_checks[key]
			catalog.storage.deferred_checks.delete(key)
			table := catalog.storage.find_table(storage_id) or { continue }

			mut deferrable_not_nulls := map[string]ConstraintCharacteristics{}
			for column_name, characteristics in table.deferrable_not_nulls {
				if constraint_key(table, table.not_null_names[column_name]) == key {
					deferrable_not_nulls[column_name] = characteristics
				}
			}
			// Loops and locals, because -autofree does not free the result of
			// filter() (https://github.com/vlang/v/issues/33831), or a call
			// result that is the receiver or an argument of a call with "!".
			mut foreign_keys := []ForeignKey{}
			for i in 0 .. table.foreign_keys.len {
				if constraint_key(table, table.foreign_keys[i].name) == key {
					foreign_keys << table.foreign_keys[i]
				}
			}
			mut checks := []CheckConstraintDefinition{}
			for i in 0 .. table.check_constraints.len {
				if constraint_key(table, table.check_constraints[i].name.entity_name) == key {
					checks << table.check_constraints[i]
				}
			}
			// A struct update ("Table{...table.clone(), ...}") does not free
			// the fields of the clone that it replaces, and neither does an
			// assignment. Thus they are freed first.
			mut constraint := table.clone()
			$if autofree {
				$if !vsql_arena ? {
					unsafe {
						constraint.foreign_keys.free()
						constraint.check_constraints.free()
					}
					drop_map(mut constraint.deferrable_not_nulls)
				}
			}
			constraint.deferrable_not_nulls = deferrable_not_nulls
			constraint.foreign_keys = foreign_keys
			constraint.check_constraints = checks
			table_rows := catalog.storage.read_rows(table.name)!
			// A loop, and not map(), because -autofree does not free the
			// result of a map().
			mut rows := []Row{cap: table_rows.len}
			for table_row in table_rows {
				rows << table_row.for_storage()
			}
			check_constraints := new_check_constraints(mut conn, constraint)!
			for i in 0 .. rows.len {
				check_constraints.verify(mut conn, rows[i])!
			}
			to_check := table.unique_constraints_to_check()
			mut unique_constraints := []UniqueConstraint{}
			for i in 0 .. to_check.len {
				if constraint_key(table, to_check[i].name) == key {
					unique_constraints << to_check[i]
				}
			}
			catalog.storage.check_unique_list(table, unique_constraints, rows)!
			catalog.storage.check_foreign_keys(mut conn, constraint, rows)!
		}
	}
}

// at_constraint_characteristic reports whether a <constraint characteristics>
// is next (NOT DEFERRABLE rather than NOT NULL).
fn (mut p Parser) at_constraint_characteristic() bool {
	return p.peek() in [token_deferrable, token_initially]
		|| (p.peek() == token_not && p.peek_at(1) == token_deferrable)
}

// constraint_characteristic is one of the <constraint characteristics>, which
// is flagged with F721.
fn (mut p Parser) constraint_characteristic() !string {
	p.flag('F721')
	if p.accept(token_deferrable) {
		return 'DEFERRABLE'
	}
	if p.accept(token_not) {
		p.expect(token_deferrable)!
		return 'NOT DEFERRABLE'
	}
	p.expect(token_initially)!
	if p.accept(token_deferred) {
		return 'INITIALLY DEFERRED'
	}
	p.expect(token_immediate)!

	return 'INITIALLY IMMEDIATE'
}
