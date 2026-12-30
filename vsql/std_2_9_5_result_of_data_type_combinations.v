module vsql

import math

// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations
//
// This file finds the declared type of the result of values of compatible
// types. Examples are the rows of a VALUES, and the arguments of COALESCE.

const approximate_types = [SQLType.is_real, .is_double_precision]
const fractional_types = [SQLType.is_numeric, .is_decimal]
const exact_numeric_types = [SQLType.is_smallint, .is_integer, .is_bigint, .is_numeric, .is_decimal]
const time_types = [SQLType.is_time_without_time_zone, .is_time_with_time_zone]
const timestamp_types = [SQLType.is_timestamp_without_time_zone, .is_timestamp_with_time_zone]

// combined_string_length is the larger length of two character or binary
// strings, or 0 if one of them has no maximum length. A fixed-length string has
// a length of 0 only for a zero-length literal ('' or X''), so that 0 is a
// real length.
fn combined_string_length(t1 Type, t2 Type) int {
	if (t1.size == 0 && t1.typ !in [.is_character, .is_binary])
		|| (t2.size == 0 && t2.typ !in [.is_character, .is_binary]) {
		return 0
	}

	return math.max(t1.size, t2.size)
}

// combine_types returns the type that vsql can convert both types to, or none
// if they are not compatible. For more types, vsql combines them one at a time,
// because the result is the same in all orders.
//
// A dynamic parameter has the type of its value, so no type is undefined.
//
// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 2 and 3
fn combine_types(t1 Type, t2 Type) ?Type {
	// A distinct type combines only with itself (S011). Its values are not
	// values of the source type.
	if t1.distinct != 0 || t2.distinct != 0 {
		if t1.distinct == t2.distinct {
			return Type{
				typ:      t1.typ
				size:     t1.size
				scale:    t1.scale
				distinct: t1.distinct
			}
		}

		return none
	}

	match true {
		// The longest character string, which is fixed-length only if all of
		// them are fixed-length. A size of 0 means there is no maximum length,
		// but for a fixed-length string, it is the zero-length literal ''.
		// There is only one character set (UTF8). Two different explicit
		// collations cannot be compared, like two different implicit
		// collations (see combine_collations).
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.a
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.a.iii
		t1.typ.is_string() && t2.typ.is_string() {
			size := combined_string_length(t1, t2)
			collation := combine_collations(t1.collation, t2.collation) or {
				collation_indeterminate
			}
			if t1.typ == .is_clob || t2.typ == .is_clob {
				return Type{ typ: .is_clob, size: size, collation: collation }
			}
			if t1.typ == .is_character && t2.typ == .is_character {
				return Type{ typ: .is_character, size: size, collation: collation }
			}

			return Type{ typ: .is_varchar, size: size, collation: collation }
		}
		// The longest binary string, which is a BINARY LARGE OBJECT if any of them
		// are, and otherwise only fixed-length if all of them are.
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.b
		t1.typ.is_binary_string() && t2.typ.is_binary_string() {
			size := combined_string_length(t1, t2)
			if t1.typ == .is_blob || t2.typ == .is_blob {
				return Type{ typ: .is_blob, size: size }
			}
			if t1.typ == .is_binary && t2.typ == .is_binary {
				return Type{ typ: .is_binary, size: size }
			}

			return Type{ typ: .is_varbinary, size: size }
		}
		// DECFLOAT if any of them are, with the largest precision.
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.c.ii.1
		t1.typ.is_number() && t2.typ.is_number()
			&& (t1.typ == .is_decfloat || t2.typ == .is_decfloat) {
			return decfloat_supertype(t1, t2) or { return none }
		}
		// Approximate numeric if one of them is approximate numeric. It is REAL
		// if all of them are REAL. If not, it is DOUBLE PRECISION.
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.c.ii.2
		t1.typ.is_number() && t2.typ.is_number() && (t1.typ in approximate_types
			|| t2.typ in approximate_types) {
			if t1.typ == .is_real && t2.typ == .is_real {
				return Type{ typ: .is_real }
			}

			return Type{ typ: .is_double_precision }
		}
		// Exact numeric with the largest scale. The precision is
		// implementation-defined, so it is sufficient for the largest integer
		// part and scale, to a maximum of the maximum precision. For integers, it
		// is the largest integer type.
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.c.i and 3.c.ii.3
		t1.typ.is_number() && t2.typ.is_number() {
			if t1.typ !in fractional_types && t2.typ !in fractional_types {
				return most_specific_type(t1, t2) or { return none }
			}

			typ := if t1.typ == .is_decimal || t2.typ == .is_decimal {
				SQLType.is_decimal
			} else {
				SQLType.is_numeric
			}

			// A NUMERIC or DECIMAL without a size (such as the result of a function)
			// has no limit.
			if (t1.typ in fractional_types && t1.size == 0) || (t2.typ in fractional_types && t2.size == 0) {
				return Type{ typ: typ }
			}

			scale := math.max(t1.scale, t2.scale)
			digits := math.max(t1.integer_digits(), t2.integer_digits())

			return Type{ typ: typ, size: math.min(digits + scale, max_numeric_precision), scale: scale }
		}
		// All BOOLEAN.
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.f
		t1.typ == .is_boolean && t2.typ == .is_boolean {
			return Type{ typ: .is_boolean }
		}
		// The same datetime type (DATE, TIME or TIMESTAMP), with the largest
		// fractional seconds precision. It has a time zone if any of them do.
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.d
		t1.typ == .is_date && t2.typ == .is_date {
			return Type{ typ: .is_date }
		}
		t1.typ in time_types && t2.typ in time_types {
			typ := if t1.has_time_zone() || t2.has_time_zone() {
				SQLType.is_time_with_time_zone
			} else {
				SQLType.is_time_without_time_zone
			}

			return Type{ typ: typ, size: math.max(t1.size, t2.size) }
		}
		t1.typ in timestamp_types && t2.typ in timestamp_types {
			typ := if t1.has_time_zone() || t2.has_time_zone() {
				SQLType.is_timestamp_with_time_zone
			} else {
				SQLType.is_timestamp_without_time_zone
			}

			return Type{ typ: typ, size: math.max(t1.size, t2.size) }
		}
		// Intervals of the same class, with every field of any of them.
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.e
		t1.typ.is_interval() && t1.typ == t2.typ {
			q1 := t1.interval_qualifier()
			q2 := t2.interval_qualifier()
			return combine_interval_types(t1, t2, math.max(q1.leading_precision, q2.leading_precision))
		}
		// All JSON.
		//
		// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.k
		t1.typ == .is_json && t2.typ == .is_json {
			return Type{ typ: .is_json }
		}
		else {
			return none
		}
	}
}

// convert_to_combined_type converts a value to the type from combine_types. A
// NUMERIC or DECIMAL without a precision has no limit. Thus a value keeps its
// own precision and scale, and vsql does not round it to a scale of 0.
fn convert_to_combined_type(mut conn Connection, context string, v Value, typ Type) !Value {
	mut to := Type{ typ: typ.typ, size: typ.size, scale: typ.scale, collation: typ.collation, distinct: typ.distinct }
	if typ.typ in fractional_types && typ.size == 0 && v.typ.typ in fractional_types {
		to = Type{ typ: typ.typ, size: v.typ.size, scale: v.typ.scale, distinct: typ.distinct }
	}

	if v.typ.typ == to.typ && v.typ.size == to.size && v.typ.scale == to.scale {
		if v.typ.collation != to.collation {
			return Value{
				...v
				typ: Type{
					...v.typ
					collation: to.collation
				}
			}
		}
		return v
	}

	return cast(mut conn, context, v, to)!.with_type(to)
}

// integer_digits is the number of digits before the decimal point that an exact
// numeric type can hold.
fn (t Type) integer_digits() int {
	return match t.typ {
		.is_smallint { 5 }
		.is_integer { 10 }
		.is_bigint { 19 }
		else { t.size - t.scale }
	}
}
