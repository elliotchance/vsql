module vsql

// ISO/IEC 9075-2:2023, 9.44, Converting an SQL/JSON sequence to an SQL/JSON item
//
// This file contains the conversion of the result of the SQL/JSON path of
// JSON_QUERY to one JSON value. It also contains the array wrapper and the ON
// EMPTY and ON ERROR behaviors that JSON_QUERY uses.

// json_type is the type of a JSON value.
const json_type = Type{.is_json, 0, 0, false, false}

// JsonWrapper is a <JSON query wrapper behavior>: WITHOUT ARRAY, WITH
// CONDITIONAL ARRAY or WITH UNCONDITIONAL ARRAY.
enum JsonWrapper {
	without
	conditional
	unconditional
}

fn (w JsonWrapper) str() string {
	return match w {
		.without { 'WITHOUT ARRAY' }
		.conditional { 'WITH CONDITIONAL ARRAY' }
		.unconditional { 'WITH UNCONDITIONAL ARRAY' }
	}
}

// JsonQueryBehavior is a <JSON query empty behavior> or a <JSON query error
// behavior>.
enum JsonQueryBehavior {
	is_null
	is_error
	empty_array
	empty_object
}

fn (b JsonQueryBehavior) str() string {
	return match b {
		.is_null { 'NULL' }
		.is_error { 'ERROR' }
		.empty_array { 'EMPTY ARRAY' }
		.empty_object { 'EMPTY OBJECT' }
	}
}

// result is the result of the behavior: the error, NULL, [] or {}.
//
// ISO/IEC 9075-2:2023, 9.44, Converting an SQL/JSON sequence to an SQL/JSON item, General Rules, 4.c.i, 5.a.i and 5.b
fn (b JsonQueryBehavior) result(error IError) !Value {
	if b == .is_error {
		return error
	}
	if b == .is_null {
		return Value{
			typ:     json_type
			is_null: true
		}
	}

	return new_json_value(json_encoding([
		if b == .empty_array { jsonb_empty_array } else { jsonb_empty_object },
	]))
}

// check_no_json_datetime is an error if the sequence has an SQL/JSON datetime.
// The standard permits a datetime in a JSON value. vsql cannot keep one in a
// JSON value yet, so it is an error. The error is 22032 (invalid JSON text),
// which is also the error when a datetime is serialized (see 9.43).
fn check_no_json_datetime(seq [][]u8) ! {
	if seq.any(it[0] == jsonb_datetime) {
		return sqlstate_22032('an SQL/JSON datetime cannot be in JSON')
	}
}

// json_sequence_item is the JSON value of the SQL/JSON sequence. The wrapper
// can put the items in an array. An empty sequence is the result of the ON
// EMPTY behavior, so it is never put in an array. Its error is 22035 (no
// SQL/JSON item). The error for more than one item is 22034 (more than one
// SQL/JSON item).
//
// ISO/IEC 9075-2:2023, 9.44, Converting an SQL/JSON sequence to an SQL/JSON item, General Rules, 3, 4 and 5.a
fn json_sequence_item(seq [][]u8, wrapper JsonWrapper, on_empty JsonQueryBehavior) !Value {
	check_no_json_datetime(seq)!

	// - GR 4.a. WITH CONDITIONAL ARRAY does not put one item in an array, even
	// when it is a scalar.
	wrap := seq.len > 0 && match wrapper {
		.without { false }
		.conditional { seq.len != 1 }
		.unconditional { true }
	}

	// - GR 4.b
	seq2 := if wrap { [jsonb_array_node(seq)] } else { seq }

	// - GR 4.c
	if seq2.len == 0 {
		return on_empty.result(sqlstate_22035())!
	}
	if seq2.len > 1 {
		return sqlstate_22034()
	}

	return new_json_value(json_encoding(seq2[0]))
}
