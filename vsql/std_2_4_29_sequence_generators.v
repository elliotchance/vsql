module vsql

// ISO/IEC 9075-2:2023, 4.29, Sequence generators
//
// ISO/IEC 9075-1:2023, 4.8.10, Sequence generators

// A SEQUENCE definition, which is the sequence generator descriptor. The current
// base value is current_value plus increment_by when the sequence is unused,
// otherwise the next value after current_value.
//
// ISO/IEC 9075-2:2023, 9.36, Creation of a sequence generator, General Rules, 2
pub struct Sequence {
mut:
	// The tid is the transaction ID that created this table.
	tid u64
	// exhausted is true when current_value is the last value that NEXT VALUE
	// FOR can return, because current_value plus increment_by goes past the
	// range of a BIGINT. See next.
	exhausted bool
	// unused is true when NEXT VALUE FOR did not return current_value plus
	// increment_by (the current base value) yet. This is a new sequence, or a
	// sequence after a RESTART. Otherwise, current_value is the last value
	// that NEXT VALUE FOR returned. ALTER SEQUENCE must know which of the two
	// it is (see AlterSequenceGeneratorStatement).
	unused bool
pub mut:
	// name contains the other parts such as the schema.
	name Identifier
	// typ is the data type of the values, which is an exact numeric type with a
	// scale of 0 (zero). It is BIGINT unless the sequence was created with
	// "AS <data type>". Values are always kept as an i64, so a NUMERIC or
	// DECIMAL with a larger precision is still limited to the range of a BIGINT.
	typ Type
	// start_value is the START WITH value. If START WITH is not given, it is
	// the minimum value (or the maximum value for a descending sequence), which
	// is 1 (or -1) without a MINVALUE (or MAXVALUE). "ALTER SEQUENCE ...
	// RESTART" uses it.
	start_value i64
	// current_value is the current value, before "NEXT VALUE FOR" increments
	// it.
	current_value i64
	// increment_by is added for each next value and defaults to 1.
	increment_by i64
	// cycle lets the sequence repeat after it reaches MAXVALUE. It is off by
	// default.
	cycle bool
	// has_min_value is true when a MINVALUE is set. Otherwise, the minimum
	// value is implicit, see ``min``.
	has_min_value bool
	// min_value is the smallest permitted value of the sequence (inclusive).
	// The MINVALUE is optional.
	min_value i64
	// has_max_value is true when a MAXVALUE is set. Otherwise, the maximum
	// value is implicit, see ``max``.
	has_max_value bool
	// max_value is the largest permitted value of the sequence (inclusive). The
	// MAXVALUE is optional.
	max_value i64
}

// str returns the CREATE SEQUENCE definition (with the semicolon at the end)
// like::
//
//   CREATE SEQUENCE "PUBLIC"."foo" START WITH 12 MINVALUE 10;
pub fn (s Sequence) str() string {
	// A local, because -autofree does not free a call result in an
	// interpolation.
	name := s.name.storage_sql()
	// The capacity, because -autofree does not free the buffer that an array
	// outgrows.
	mut parts := []string{cap: 7}
	parts << 'CREATE SEQUENCE ${name}'

	if !s.is_bigint() {
		parts << 'AS ${s.typ}'
	}

	parts << 'START WITH ${s.start_value}'

	if s.increment_by != 1 {
		parts << 'INCREMENT BY ${s.increment_by}'
	}

	if s.has_min_value {
		parts << 'MINVALUE ${s.min_value}'
	}

	if s.has_max_value {
		parts << 'MAXVALUE ${s.max_value}'
	}

	if s.cycle {
		parts << 'CYCLE'
	}

	// A local, because -autofree does not free a call result that is an
	// operand.
	joined := parts.join(' ')
	return joined + ';'
}

fn (s Sequence) copy() Sequence {
	return Sequence{
		...s
	}
}

// is_bigint is true if the data type is BIGINT. This is the default, so the
// definition does not have it.
fn (s Sequence) is_bigint() bool {
	return s.typ.typ == .is_bigint
}

// type_range returns the smallest and largest values of the data type. A
// NUMERIC or DECIMAL without a precision (or with a precision that is too
// large) has the range of a BIGINT.
fn (s Sequence) type_range() (i64, i64) {
	if s.typ.typ in [.is_decimal, .is_numeric] && s.typ.size == 0 {
		return min_i64, max_i64
	}

	return exact_numeric_range(s.typ)
}

// min returns the minimum value of the sequence. Without a MINVALUE, the
// standard lets each implementation decide it. Like PostgreSQL (and identity
// columns, see identity_range), it is 1 for an ascending sequence, and the
// smallest value of the data type for a descending sequence.
//
// ISO/IEC 9075-2:2023, 9.36, Creation of a sequence generator, Syntax Rules, 8
// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, Syntax Rules, 7.a.i
fn (s Sequence) min() i64 {
	if s.has_min_value {
		return s.min_value
	}

	if s.increment_by > 0 {
		return 1
	}

	min, _ := s.type_range()

	return min
}

// max returns the maximum value of the sequence. Without a MAXVALUE, the
// standard lets each implementation decide it. It is the largest value of the
// data type for an ascending sequence, and -1 for a descending sequence (see
// min).
//
// ISO/IEC 9075-2:2023, 9.36, Creation of a sequence generator, Syntax Rules, 7
// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, Syntax Rules, 6.a.i
fn (s Sequence) max() i64 {
	if s.has_max_value {
		return s.max_value
	}

	if s.increment_by > 0 {
		_, max := s.type_range()

		return max
	}

	return -1
}

// reset is the first value of a new cycle: the minimum value of an ascending
// sequence, or the maximum value of a descending one.
//
// ISO/IEC 9075-2:2023, 9.35, Generation of the next value of a sequence generator, General Rules, 3.b
fn (s Sequence) reset() i64 {
	if s.increment_by > 0 {
		return s.min()
	}

	return s.max()
}

// check returns an error if the options of the sequence are not valid. CREATE
// SEQUENCE and ALTER SEQUENCE use it.
//
// ISO/IEC 9075-2:2023, 9.36, Creation of a sequence generator, Syntax Rules, 5 and 11
// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, Syntax Rules, 5.a.ii and 11
fn (s Sequence) check() ! {
	if s.increment_by == 0 {
		return sqlstate_42601('INCREMENT BY must not be 0')
	}

	if s.min() >= s.max() {
		return sqlstate_42601('MAXVALUE (${s.max()}) must be greater than MINVALUE (${s.min()})')
	}
}

// check_data_type is the same as check, and also that the INCREMENT BY,
// MINVALUE and MAXVALUE are values of the data type. The START WITH and RESTART
// WITH are between the MINVALUE and MAXVALUE (see check_in_range), so they are
// too.
//
// ISO/IEC 9075-2:2023, 9.36, Creation of a sequence generator, Syntax Rules, 10
// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, Syntax Rules, 10
fn (s Sequence) check_data_type() ! {
	min, max := s.type_range()
	for name, value in {
		'INCREMENT BY': s.increment_by
		'MINVALUE':     s.min()
		'MAXVALUE':     s.max()
	} {
		if value < min || value > max {
			return sqlstate_42601('${name} (${value}) is out of range for ${s.typ}')
		}
	}

	s.check()!
}

// check_in_range is used for the START WITH and RESTART WITH values.
//
// ISO/IEC 9075-2:2023, 9.36, Creation of a sequence generator, Syntax Rules, 12
// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, Syntax Rules, 12
fn (s Sequence) check_in_range(name string, value i64) ! {
	if value < s.min() {
		return sqlstate_42601('${name} (${value}) must not be less than MINVALUE (${s.min()})')
	}

	if value > s.max() {
		return sqlstate_42601('${name} (${value}) must not be greater than MAXVALUE (${s.max()})')
	}
}

// next_value returns the value that "NEXT VALUE FOR" will return next, or none
// if the sequence went past its limit. Then "NEXT VALUE FOR" either starts
// again (CYCLE) or raises an error.
//
// ISO/IEC 9075-2:2023, 9.35, Generation of the next value of a sequence generator, General Rules, 3
pub fn (s Sequence) next_value() ?i64 {
	// The current_value of a new sequence is START WITH minus INCREMENT BY,
	// which can wrap around (for example, START WITH -9223372036854775808).
	// Thus, current_value plus increment_by can go past the range of a BIGINT.
	// This is the limit of the sequence only if the previous value was the last
	// value (exhausted). If not, the wrapped value is the START
	// WITH.
	next_value, overflow := add_i64(s.current_value, s.increment_by)
	if (overflow && s.exhausted) || next_value > s.max() || next_value < s.min() {
		return none
	}

	return next_value
}

// next returns the sequence after NEXT VALUE FOR, with the new value in
// current_value. Without CYCLE, it returns 2200H (sequence generator limit
// exceeded) when there are no more values.
//
// ISO/IEC 9075-2:2023, 9.35, Generation of the next value of a sequence generator, General Rules, 1-4
fn (s Sequence) next() !Sequence {
	next_value := s.next_value() or {
		if !s.cycle {
			return sqlstate_2200h(s.name.str())
		}

		s.reset()
	}

	_, exhausted := add_i64(next_value, s.increment_by)

	return Sequence{
		...s
		current_value: next_value
		exhausted:     exhausted
		unused:        false
	}
}

// add_i64 returns a + b, and true if the result went past the range of an i64
// (in which case the result wraps around).
fn add_i64(a i64, b i64) (i64, bool) {
	overflow := (b > 0 && a > max_i64 - b) || (b < 0 && a < min_i64 - b)

	return i64(u64(a) + u64(b)), overflow
}

// definition_bytes is how the sequence is stored in the file: its CREATE
// SEQUENCE statement, with each option on its own line, like:
//
//   CREATE SEQUENCE "PUBLIC"."SEQ1"
//     AS SMALLINT
//     START WITH 10
//     INCREMENT BY 5
//     MINVALUE 10
//
// The definition has the data type only when it is not BIGINT. Thus, a sequence
// in the file is the same as before vsql supported AS. The current value is in
// a different object (see value_bytes).
fn (s Sequence) definition_bytes() []u8 {
	// The array has space for all of the parts, because -autofree does not
	// free the old memory of an array that grows
	// (https://github.com/vlang/v/issues/32977).
	mut parts := []string{cap: 7}
	parts << 'CREATE SEQUENCE ${s.name.storage_sql()}'
	if !s.is_bigint() {
		parts << 'AS ${s.typ}'
	}
	parts << 'START WITH ${s.start_value}'
	parts << 'INCREMENT BY ${s.increment_by}'

	if s.has_min_value {
		parts << 'MINVALUE ${s.min_value}'
	}

	if s.has_max_value {
		parts << 'MAXVALUE ${s.max_value}'
	}

	if s.cycle {
		parts << 'CYCLE'
	}

	// A local, because -autofree does not free a call result that is a
	// receiver.
	definition := parts.join('\n  ')
	return definition.bytes()
}

fn (s Sequence) value_bytes() []u8 {
	mut b := new_empty_bytes()

	b.write_i64(s.current_value)

	// vsql writes these values only when it must. Thus, a used sequence that
	// is not at its limit is the same in the file as before these values. Only
	// unused is new, so a version of vsql from before unused reads an unused
	// sequence as a used sequence. This is different only for ALTER
	// SEQUENCE.
	if s.exhausted || s.unused {
		b.write_bool(s.exhausted)
	}
	if s.unused {
		b.write_bool(true)
	}

	return b.bytes()
}

fn new_sequence_from_bytes(definition_data []u8, value_data []u8, tid u64) !Sequence {
	stmt := parse_definition(definition_data)!
	if stmt is SequenceGeneratorDefinition {
		mut sequence := stmt.sequence(Identifier{
			schema_name: stmt.name.schema_name
			entity_name: stmt.name.entity_name
		})
		sequence.tid = tid

		// A local, because -autofree does not free a call result that is a
		// receiver.
		current := sequence.with_value(value_data)
		return current.with_old_implicit_limits()
	}

	return sqlstate_xx001('not a sequence definition: ${definition_data.bytestr()}')
}

// with_value returns the sequence with the current value from the file (see
// value_bytes).
fn (s Sequence) with_value(value_data []u8) Sequence {
	mut b := new_bytes(value_data)
	mut sequence := Sequence{
		...s
		current_value: b.read_i64()
		exhausted:     false
		unused:        false
	}
	if b.has_more() {
		sequence.exhausted = b.read_bool()
	}
	if b.has_more() {
		sequence.unused = b.read_bool()
	}

	return sequence
}

// with_old_implicit_limits makes sure that a sequence from an older version of
// vsql continues to operate correctly. In older versions, the implicit MINVALUE
// and MAXVALUE were the range of a BIGINT, and the definition does not have
// them. Thus, when the START WITH or the current value is outside of the
// implicit limit (see min and max), the sequence keeps the BIGINT limit.
fn (s Sequence) with_old_implicit_limits() Sequence {
	mut sequence := s.copy()
	mut values := [s.start_value]
	if !s.unused {
		values << s.current_value
	}
	for value in values {
		if !sequence.has_min_value && value < s.min() {
			sequence.has_min_value = true
			sequence.min_value = min_i64
		}
		if !sequence.has_max_value && value > s.max() {
			sequence.has_max_value = true
			sequence.max_value = max_i64
		}
	}

	return sequence
}

// identity_options are the options that define the sequence of an identity
// column (see IdentityColumn.str).
fn (s Sequence) identity_options() []SequenceGeneratorOption {
	mut options := [
		SequenceGeneratorOption(SequenceGeneratorStartWithOption{new_bigint_value(s.start_value)}),
		SequenceGeneratorIncrementByOption{new_bigint_value(s.increment_by)},
		SequenceGeneratorMinvalueOption{new_bigint_value(s.min_value)},
		SequenceGeneratorMaxvalueOption{new_bigint_value(s.max_value)},
	]
	if s.cycle {
		options << SequenceGeneratorCycleOption{true}
	}

	return options
}
