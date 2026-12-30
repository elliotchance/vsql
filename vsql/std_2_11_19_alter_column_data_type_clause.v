module vsql

// ISO/IEC 9075-2:2023, 11.19, <alter column data type clause>
//
// This file contains SET DATA TYPE, which changes the declared type of a
// column.

struct AlterColumnDataTypeClause {
	data_type Type
}

// execute returns the column with the new type. The new type must be able to
// hold all of the values of the old type. Thus, it is the same kind of type,
// and it is the same size or larger (see Type.can_widen_to). vsql casts the
// values to the new type when it writes the rows again (see
// replace_table_definition).
//
// These objects must not use the column:
//
// - A CHECK constraint that also uses other columns.
// - The generation expression of a generated column.
// - A view (see dependent_views).
//
// A FOREIGN KEY, a PRIMARY KEY, a UNIQUE and an index can use it.
//
// The type of the column and the new type must be predefined types, not distinct
// types. A character string keeps its character set
// if the new type does not have one, and its collation.
//
// ISO/IEC 9075-2:2023, 11.19, <alter column data type clause>, Syntax Rules, 6, 9, 10, 12.a, 13 and 14
// ISO/IEC 9075-2:2023, 11.19, <alter column data type clause>, General Rules, 1
fn (c AlterColumnDataTypeClause) execute(mut conn Connection, table Table, column Column) !Column {
	name := column.name.sub_entity_name
	if column.typ.is_distinct() {
		return sqlstate_42601('cannot change the data type of column ${requote_identifier(name)}, it is the distinct type ${column.typ}')
	}
	for constraint in table.check_constraints {
		columns := constraint.columns(mut conn, table)!
		if name in columns && columns.len > 1 {
			return sqlstate_42601('cannot change the data type of column ${requote_identifier(name)}, it is used by constraint ${requote_identifier(constraint.name.entity_name)}')
		}
	}
	for generated_column in table.columns {
		generated := generated_column.generated or { continue }
		if name in generated.columns(mut conn, table, generated_column)! {
			return sqlstate_42601('cannot change the data type of column ${requote_identifier(name)}, it is used by generated column ${requote_identifier(generated_column.name.sub_entity_name)}')
		}
	}

	column_id := Identifier{
		schema_name:     table.name.schema_name
		entity_name:     table.name.entity_name
		sub_entity_name: name
	}.storage_id()
	views, procedures := conn.dependent_views(conn.catalog_for(table.name), [], [column_id])!
	if views.len > 0 {
		return sqlstate_42601('cannot change the data type of column ${requote_identifier(name)}, it is used by view ${Identifier{
			...views[0].name
			catalog_name: table.name.catalog_name
		}}')
	}
	if procedures.len > 0 {
		return sqlstate_42601('cannot change the data type of column ${requote_identifier(name)}, it is used by procedure ${Identifier{
			...procedures[0].name
			catalog_name: table.name.catalog_name
		}}')
	}

	// A character string type without a CHARACTER SET keeps the character set
	// of the column (Syntax Rule 12.a.i.2).
	resolved := conn.catalog_for(table.name).storage.resolve_type(c.data_type)!
	mut data_type := if resolved.typ.is_string() && resolved.character_set == '' {
		Type{
			...resolved
			character_set: column.typ.character_set
		}
	} else {
		resolved
	}
	if !column.typ.can_widen_to(data_type) {
		return sqlstate_42601('cannot change the data type of column ${requote_identifier(name)} from ${column.typ} to ${data_type}')
	}

	// A character string keeps its collation. A different collation is an
	// error.
	//
	// ISO/IEC 9075-2:2023, 11.19, <alter column data type clause>, Syntax Rules, 12.a.ii and 15.a.v
	if data_type.collation.is_default() {
		data_type.collation = column.typ.collation
	}
	if !data_type.collation.same_collation(column.typ.collation) {
		return sqlstate_42601('cannot change the collation of column ${requote_identifier(name)} from ${column.typ.collation} to ${data_type.collation}')
	}

	new_column := Column{
		...column
		domain_name: Identifier{}
		typ:         Type{
			...data_type
			not_null: column.typ.not_null
		}
	}
	check_default_clause(mut conn, new_column)!

	return new_column
}

// can_widen_to is true when to can hold all of the values of t. It must be the
// same kind of type, with the same or a larger length, precision or scale:
//
// - A character string must have space for the maximum number of characters
//   and the maximum number of octets of t (a length can be in the two units).
// - A BINARY or BINARY VARYING must have space for the maximum number of
//   octets of t. A BINARY LARGE OBJECT (Feature T041) can change only to a
//   BINARY LARGE OBJECT.
// - vsql compares an integer type to a NUMERIC or DECIMAL by the number of
//   decimal digits that it can always hold (see whole_digits).
// - An interval must keep the same fields of the same kind of interval, with
//   the same or a larger leading precision and fractional seconds precision.
//
// ISO/IEC 9075-2:2023, 11.19, <alter column data type clause>, Syntax Rules, 15.a, 15.b, 15.c, 15.d, 15.e, 15.f, 15.g, 15.j and 15.k
// ISO/IEC 9075-2:2023, 11.19, <alter column data type clause>, Syntax Rules, 15.h, 15.h.i, 15.h.ii, 15.h.iii, 15.i, 15.i.i, 15.i.ii, 15.i.iii and 15.i.iv
fn (t Type) can_widen_to(to Type) bool {
	integers := [SQLType.is_smallint, .is_integer, .is_bigint]
	exact := [SQLType.is_smallint, .is_integer, .is_bigint, .is_numeric, .is_decimal]
	characters := [SQLType.is_character, .is_varchar]
	binaries := [SQLType.is_binary, .is_varbinary]
	approximate := [SQLType.is_real, .is_double_precision]
	datetimes := [SQLType.is_time_with_time_zone, .is_time_without_time_zone,
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone]

	// Every character of SQL_CHARACTER is in the other character sets, but not
	// the other way.
	if t.typ in characters && to.typ in characters {
		return to.size >= t.size && to.max_octets() >= t.max_octets()
			&& (to.character_set != sql_character_set_name
				|| t.character_set == sql_character_set_name)
	}
	if t.typ in binaries && to.typ in binaries {
		return to.size >= t.size
	}
	if t.typ in integers && to.typ in integers {
		return integers.index(to.typ) >= integers.index(t.typ)
	}
	if t.typ in exact && to.typ in exact {
		return to.scale >= t.scale && to.whole_digits() - to.scale >= t.digits() - t.scale
	}
	if t.typ in approximate && to.typ in approximate {
		return to.typ == .is_double_precision || t.typ == .is_real
	}
	if t.typ in datetimes && to.typ == t.typ {
		return to.size >= t.size
	}
	if t.typ.is_interval() && to.typ == t.typ {
		from_q := t.interval_qualifier()
		to_q := to.interval_qualifier()
		// The fractional seconds precision is 0 unless the end field is
		// SECOND, so it only matters when both end with SECOND.
		return to_q.start == from_q.start && to_q.end == from_q.end
			&& to_q.leading_precision >= from_q.leading_precision
			&& to_q.fractional_precision >= from_q.fractional_precision
	}

	return to.typ == t.typ
}

// digits is the number of decimal digits that a value of an exact numeric type
// can have. A NUMERIC or DECIMAL without a precision has the maximum precision.
fn (t Type) digits() int {
	return if t.typ in [.is_numeric, .is_decimal] {
		t.numeric_precision()
	} else {
		t.exact_precision()
	}
}

// whole_digits is the number of decimal digits that all values of an exact
// numeric type can have. For an integer type, this is one less than digits.
// The reason is that some values with that number of digits do not fit, such
// as 99999 for a SMALLINT.
fn (t Type) whole_digits() int {
	return if t.typ in [.is_numeric, .is_decimal] {
		t.numeric_precision()
	} else {
		t.exact_precision() - 1
	}
}

// max_octets is the most octets that a value of a character string type can
// have. A character is at most 4 octets in UTF-8.
fn (t Type) max_octets() i64 {
	return if t.octets { i64(t.size) } else { i64(t.size) * 4 }
}
