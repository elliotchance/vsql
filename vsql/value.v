// value.v contains Value, which holds an SQL value of each type, in memory and
// for storage. vsql uses Value everywhere, and a Result also returns its values
// as Values.

module vsql

import math
import math.bits as math_bits
import strings

// ISO/IEC 9075-1:2023, 4.6.2, Null value

// Boolean is the value of a BOOLEAN (see Value.bool_value).
pub enum Boolean {
	// These values must not be negative, because the file has them as a u8.
	// In the file, 0 is NULL, but 0 is not a valid value in memory.
	is_false = 1
	is_true  = 2
}

// str returns ``TRUE``, ``FALSE`` or ``UNKNOWN``.
pub fn (b Boolean) str() string {
	return match b {
		.is_false { 'FALSE' }
		.is_true { 'TRUE' }
	}
}

// A Value is a single SQL value (which may be NULL), with its Type in ``typ``.
pub struct Value {
	// is_large is true for a string that is outside of its row (see
	// LargeValue).
	is_large bool
pub:
	// typ is the type of the value.
	typ Type
	// is_null is true for NULL, for every type (also BOOLEAN, where NULL is
	// UNKNOWN).
	is_null bool
	// v is the value. Use one of the methods to read it, such as int_value() or
	// string_value().
	v InternalValue
}

fn (e Value) compile(mut _ Compiler) !BoundExpr {
	// vsql does not load a large value (see LargeValue) only to make its op.
	op := if e.is_large { '' } else { 'VALUE ${e.literal()}' }

	return BoundExpr{
		eval_fn:      eval_value
		op:           op
		data:         e
		typ:          e.typ
		contains_agg: false
		constant:     true
	}
}

fn eval_value(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return e.data as Value
}

union InternalValue {
mut:
	// BOOLEAN, a Boolean. It is a u8, not a Boolean, so a NULL (which does not
	// set a field of the union) has 0, which is not TRUE or FALSE. V sets an
	// enum field of a union to its first value (FALSE) when the field is not
	// set.
	bool_value u8
	// DOUBLE PRECISION and REAL
	f64_value f64
	// BIGINT, INTEGER and SMALLINT
	// INTERVAL: a number of months (year-month) or microseconds (day-time)
	int_value i64
	// CHARACTER VARYING(n), CHARACTER(n) and CHARACTER LARGE OBJECT(n)
	// BINARY(n), BINARY VARYING(n) and BINARY LARGE OBJECT(n) (each byte of the
	// string is an octet)
	string_value string
	// DATE
	// TIME(n) WITH TIME ZONE and TIME(n) WITHOUT TIME ZONE
	// TIMESTAMP(n) WITH TIME ZONE and TIMESTAMP(n) WITHOUT TIME ZONE
	//
	// Time and Numeric are much larger than the other values, so they are kept
	// behind a pointer (see box_time and box_numeric) to keep every Value small.
	time_value voidptr
	// DECIMAL(n,m)
	// NUMERIC(n,m)
	numeric_value voidptr
	// DECFLOAT(p), see box_decfloat.
	decfloat_value voidptr
	// A string that is outside of its row (when Value.is_large). See
	// LargeValue.
	large_value voidptr
}

// box_time is t on the heap, for InternalValue.time_value.
fn box_time(t Time) voidptr {
	return voidptr(&Time{
		...t
	})
}

// box_numeric is n on the heap, for InternalValue.numeric_value.
fn box_numeric(n Numeric) voidptr {
	return voidptr(&Numeric{
		...n
	})
}

// new_null_value creates a NULL value of a specific type. In SQL, all NULL
// values need to have a type.
pub fn new_null_value(typ SQLType) Value {
	return Value{
		typ:     Type{ typ: typ }
		is_null: true
	}
}

// with_type returns the value with a different declared type, such as the type
// of the expression that made it. It does not convert the value.
fn (v Value) with_type(typ Type) Value {
	return Value{
		...v
		typ: typ
	}
}

// new_boolean_value creates a ``TRUE`` or ``FALSE`` value. For ``UNKNOWN`` (the
// ``BOOLEAN`` equivalent of NULL) use new_unknown_value().
// It is also the value of a <boolean literal>, which is a BOOLEAN.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 47
pub fn new_boolean_value(b bool) Value {
	return Value{
		typ: Type{ typ: .is_boolean }
		v:   InternalValue{
			bool_value: u8(if b { Boolean.is_true } else { Boolean.is_false })
		}
	}
}

// new_unknown_value returns an ``UNKNOWN`` value. This is the ``NULL``
// representation of ``BOOLEAN``.
pub fn new_unknown_value() Value {
	return Value{
		typ:     Type{ typ: .is_boolean }
		is_null: true
	}
}

// new_double_precision_value creates a ``DOUBLE PRECISION`` value.
pub fn new_double_precision_value(x f64) Value {
	return Value{
		typ: Type{ typ: .is_double_precision }
		v:   InternalValue{
			f64_value: x
		}
	}
}

// new_integer_value creates an ``INTEGER`` value.
pub fn new_integer_value(x int) Value {
	return Value{
		typ: Type{ typ: .is_integer }
		v:   InternalValue{
			int_value: x
		}
	}
}

// new_bigint_value creates a ``BIGINT`` value.
pub fn new_bigint_value(x i64) Value {
	return Value{
		typ: Type{ typ: .is_bigint }
		v:   InternalValue{
			int_value: x
		}
	}
}

// approximate_value is a DOUBLE PRECISION or REAL from the result of a
// calculation. Infinity is not an SQL value, so a result that is too large for
// the type is a 22003 error (numeric value out of range). A REAL that is too
// small becomes zero when vsql converts it from x. This is also a 22003 error.
// The caller must find a DOUBLE PRECISION that is too small, because x is
// already zero (see approximate_nonzero_value).
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 6
fn approximate_value(x f64, typ SQLType) !Value {
	finite_f64(x)!
	if typ == .is_real {
		if math.is_inf(f32(x), 0) || (x != 0 && f32(x) == 0) {
			return sqlstate_22003()
		}

		return new_real_value(f32(x))
	}

	return new_double_precision_value(x)
}

// finite_f64 is x, if it is not infinity or NaN. These are not SQL values, so
// they are out of range (22003), the same as a calculation that overflows.
fn finite_f64(x f64) !f64 {
	if math.is_nan(x) || math.is_inf(x, 0) {
		return sqlstate_22003()
	}

	return x
}

// check_finite is a 22003 error (numeric value out of range) for a REAL or
// DOUBLE PRECISION that is infinity or NaN. SQL cannot make these values, but
// they can come from outside vsql. Examples are a value from
// new_double_precision_value for a parameter, or the result of a custom
// function.
fn check_finite(v Value) ! {
	if !v.is_null && v.typ.typ in approximate_types {
		finite_f64(v.f64_value())!
	}
}

// approximate_nonzero_value is approximate_value for a calculation where the
// exact result is not zero. Thus x is zero only if the result is too small for
// the type. A denormal is still in the range.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 6
fn approximate_nonzero_value(x f64, typ SQLType) !Value {
	if x == 0 {
		return sqlstate_22003()
	}

	return approximate_value(x, typ)
}

// new_real_value creates a ``REAL`` value.
pub fn new_real_value(x f32) Value {
	return Value{
		typ: Type{ typ: .is_real }
		v:   InternalValue{
			f64_value: x
		}
	}
}

// new_smallint_value creates a ``SMALLINT`` value.
pub fn new_smallint_value(x i16) Value {
	return Value{
		typ: Type{ typ: .is_smallint }
		v:   InternalValue{
			int_value: x
		}
	}
}

// char_count is the number of characters of the UTF-8 string s, the same as
// s.len_utf8(). It counts the octets that do not continue a character (80 to
// BF), 8 octets at a time, because a string (such as a large value) can have
// millions of octets.
@[direct_array_access]
fn char_count(s string) int {
	mut continuing := 0
	mut i := 0
	for i + 8 <= s.len {
		mut word := u64(0)
		unsafe { vmemcpy(&word, s.str + i, 8) }
		// An octet that continues a character has bit 7 on and bit 6 off.
		continuing += math_bits.ones_count_64(word & ~(word << 1) & 0x8080808080808080)
		i += 8
	}
	for i < s.len {
		if s[i] & 0xc0 == 0x80 {
			continuing++
		}
		i++
	}

	return s.len - continuing
}

// new_varchar_value creates a ``CHARACTER VARYING`` value.
pub fn new_varchar_value(x string) Value {
	return Value{
		typ: Type{ typ: .is_varchar, size: char_count(x) }
		v:   InternalValue{
			string_value: x
		}
	}
}

// new_character_value creates a ``CHARACTER`` value. Its size is the length of
// the string, in characters (not bytes).
pub fn new_character_value(x string) Value {
	return Value{
		typ: Type{ typ: .is_character, size: char_count(x) }
		v:   InternalValue{
			string_value: x
		}
	}
}

// new_clob_value creates a ``CHARACTER LARGE OBJECT`` value.
pub fn new_clob_value(x string) Value {
	return Value{
		typ: Type{ typ: .is_clob, size: char_count(x) }
		v:   InternalValue{
			string_value: x
		}
	}
}

// new_binary_value creates a ``BINARY`` value of the octets of x. The size is
// the number of octets.
pub fn new_binary_value(x []u8) Value {
	return new_binary_string_value(.is_binary, x.bytestr())
}

// new_varbinary_value creates a ``BINARY VARYING`` value of the octets of x. The
// size is the number of octets.
pub fn new_varbinary_value(x []u8) Value {
	return new_binary_string_value(.is_varbinary, x.bytestr())
}

// new_blob_value creates a ``BINARY LARGE OBJECT`` value of the octets of x. The
// size is the number of octets.
pub fn new_blob_value(x []u8) Value {
	return new_binary_string_value(.is_blob, x.bytestr())
}

// new_binary_string_value is a BINARY, BINARY VARYING or BINARY LARGE OBJECT
// of the octets of x.
fn new_binary_string_value(typ SQLType, x string) Value {
	return Value{
		typ: Type{ typ: typ, size: x.len }
		v:   InternalValue{
			string_value: x
		}
	}
}

// new_numeric_value expects a valid value, and gets the size and scale from the
// value as::
//
//   123     -> NUMERIC(3, 0)
//   123.    -> NUMERIC(3, 0)
//   1.23    -> NUMERIC(3, 2)
//   -1.23   -> NUMERIC(3, 2)
//   12.00   -> NUMERIC(4, 2)
//
pub fn new_numeric_value(x string) Value {
	n := new_numeric_from_string(x)
	normalized := n.normalize_denominator(n.typ)

	return Value{
		typ: n.typ
		v:   InternalValue{
			numeric_value: box_numeric(normalized)
		}
	}
}

// new_decimal_value expects a valid value, and gets the size and scale from the
// value as::
//
//   123     -> DECIMAL(3, 0)
//   123.    -> DECIMAL(3, 0)
//   1.23    -> DECIMAL(3, 2)
//   -1.23   -> DECIMAL(3, 2)
//   12.00   -> DECIMAL(4, 2)
//
pub fn new_decimal_value(x string) Value {
	n := new_numeric_from_string(x)
	typ := new_type('DECIMAL', n.typ.size, n.typ.scale)

	return Value{
		typ: typ
		v:   InternalValue{
			numeric_value: box_numeric(n.normalize_denominator(typ))
		}
	}
}

// new_decfloat_value creates a ``DECFLOAT(34)`` value of a number, such as
// "-1.50" or "1.5E+20". It rounds the number to 34 digits. The error is 22018 if x
// is not a number.
pub fn new_decfloat_value(x string) !Value {
	return cast_character_to_decfloat(new_varchar_value(x), new_decfloat_type(max_decfloat_precision)!)!
}

fn new_numeric_value_from_numeric(n Numeric) Value {
	normalized := n.normalize_denominator(n.typ)

	return Value{
		typ: n.typ
		v:   InternalValue{
			numeric_value: box_numeric(normalized)
		}
	}
}

fn new_decimal_value_from_numeric(n Numeric) Value {
	typ := new_type('DECIMAL', n.typ.size, n.typ.scale)
	normalized := n.normalize_denominator(n.typ)

	return Value{
		typ: typ
		v:   InternalValue{
			numeric_value: box_numeric(normalized)
		}
	}
}

// new_timestamp_value creates a ``TIMESTAMP`` value.
pub fn new_timestamp_value(ts string) !Value {
	t := new_timestamp_from_string(ts)!

	return Value{
		typ: t.typ
		v:   InternalValue{
			time_value: box_time(t)
		}
	}
}

// new_time_value creates a ``TIME`` value.
pub fn new_time_value(ts string) !Value {
	t := new_time_from_string(ts)!

	return Value{
		typ: t.typ
		v:   InternalValue{
			time_value: box_time(t)
		}
	}
}

// new_date_value creates a ``DATE`` value.
pub fn new_date_value(ts string) !Value {
	t := new_date_from_string(ts)!

	return Value{
		typ: t.typ
		v:   InternalValue{
			time_value: box_time(t)
		}
	}
}

// new_interval_value creates an ``INTERVAL`` value of an interval literal, such as
// "INTERVAL '1-2' YEAR TO MONTH". The error is 22006 if x is not an interval
// literal.
pub fn new_interval_value(x string) !Value {
	return interval_from_literal(x.trim(' '))!
}

// new_json_value creates a ``JSON`` value of a JSON text, such as '{"a": 1}'. The
// error is 22032 if x is not a JSON text.
pub fn new_json_value(x string) !Value {
	return new_json_value_from_encoding(parse_json_text(x)!)
}

fn f64_string(x f64, bits i16) string {
	mut s := if bits == 32 { '${x:.6}' } else { '${x:.12}' }

	if s.contains('e') {
		if s.contains('.') {
			parts := s.split('e')
			s = parts[0].trim_right('0') + 'e' + parts[1]
		}
	} else {
		if s.contains('.') {
			s = s.trim_right('0')
		}
		s += 'e0'
	}

	return s
}

// as_int() is not safe to use if the value is not numeric. It is used in cases
// where a placeholder might be anything but needs to be an int (such as for an
// OFFSET).
fn (v Value) as_int() i64 {
	if v.typ.typ == .is_numeric || v.typ.typ == .is_decimal {
		return i64(v.numeric_value().f64())
	}

	if v.typ.uses_int() {
		return v.int_value()
	}

	return i64(v.f64_value())
}

fn (v Value) as_f64() !f64 {
	if v.typ.typ == .is_boolean {
		// See the notes below about sqlstate_22003().
		return sqlstate_22003()
	}

	// A NUMERIC or DECFLOAT may be too large for a DOUBLE PRECISION.
	if v.typ.typ == .is_numeric || v.typ.typ == .is_decimal {
		return finite_f64(v.numeric_value().f64())
	}

	if v.typ.typ == .is_decfloat {
		return finite_f64(v.decfloat_value().str().f64())
	}

	if v.typ.uses_int() {
		return f64(v.int_value())
	}

	return v.f64_value()
}

fn (v Value) as_numeric() !Numeric {
	if v.typ.typ == .is_boolean {
		return sqlstate_22003()
	}

	if v.typ.typ == .is_numeric || v.typ.typ == .is_decimal {
		return v.numeric_value()
	}

	if v.typ.typ == .is_decfloat {
		return new_numeric_from_string(v.decfloat_value().exact_str())
	}

	s := v.str()
	if s.contains('e') {
		// This covers the approximate to exact number conversion.
		return new_numeric_from_f64(v.as_f64()!)
	}

	return new_numeric_from_string(s)
}

fn (v Value) pstr(_ map[string]Value) string {
	// A datetime is shown as a literal, such as DATE '2022-06-30', rather than a
	// character string.
	if v.typ.typ.is_datetime() && !v.is_null {
		return v.time_value().str_literal()
	}

	if v.typ.typ.is_binary_string() || v.typ.typ.is_interval()
		|| v.typ.typ in [.is_decfloat, .is_json] {
		return v.literal()
	}

	if v.typ.typ != .is_numeric && (v.typ.uses_string() || v.typ.uses_time()) {
		return sql_string_literal(v.str())
	}

	return v.str()
}

// literal returns the value as an SQL literal that gives the same value in a
// statement, such as ``'it''s'`` or ``DATE '2022-06-30'``.
pub fn (v Value) literal() string {
	if v.typ.is_distinct() {
		literal := v.source_expression(v.source_value().literal())

		return 'CAST(${literal} AS ${v.typ.distinct_name().storage_sql()})'
	}
	if v.is_null {
		return 'NULL'
	}

	return match v.typ.typ {
		// The shortest representation that converts back to the same value. It must
		// contain an exponent to be an approximate numeric literal.
		.is_double_precision {
			approximate_numeric_literal(v.f64_value().str())
		}
		.is_real {
			approximate_numeric_literal(f32(v.f64_value()).str())
		}
		.is_varchar, .is_character {
			"'${v.string_value().replace("'", "''")}'"
		}
		.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			v.time_value().str_literal()
		}
		.is_boolean, .is_bigint, .is_integer, .is_smallint, .is_decimal, .is_numeric {
			v.str()
		}
		// A <character string literal> and a <binary string literal> are a
		// CHARACTER and a BINARY, but vsql can assign them to all character or
		// binary string types.
		.is_clob {
			"'${v.string_value().replace("'", "''")}'"
		}
		.is_binary, .is_varbinary, .is_blob {
			"X'${v.str()}'"
		}
		// There is no DECFLOAT literal, so the literal is a character string
		// cast to a DECFLOAT. This keeps all of the digits and the exponent.
		.is_decfloat {
			"CAST('${v.str()}' AS DECFLOAT(${v.typ.size}))"
		}
		.is_interval_year_month, .is_interval_day_time {
			"INTERVAL '${v.str()}' ${v.typ.interval_qualifier()}"
		}
		// There is no JSON literal, so the literal parses the JSON text.
		.is_json {
			"JSON('${v.str().replace("'", "''")}')"
		}
	}
}

// source_value is the value of a distinct type as a value of its source type.
fn (v Value) source_value() Value {
	return Value{
		...v
		typ: v.typ.source_type()
	}
}

// source_expression is an expression for source_value that vsql can cast to the
// distinct type. The expression is a literal or the result of
// exact_string_expression. Its type is not always in a type precedence list that
// permits the cast (see check_distinct_cast). For example, 1 is not a SMALLINT.
// Then source_expression also casts it to the source type.
fn (v Value) source_expression(expression string) string {
	is_castable := v.is_null || match v.typ.typ {
		.is_smallint, .is_real { false }
		// The digits of the minimum value are too large for the type.
		.is_integer { v.int_value() != min_i32 }
		.is_bigint { v.int_value() != min_i64 }
		.is_character { !expression.starts_with('REPLACE(') }
		else { true }
	}

	return if is_castable { expression } else { 'CAST(${expression} AS ${v.typ.source_type()})' }
}

// definition_literal is the same as literal, but a string with a control
// character (such as a newline) is a Unicode string (see sql_string_literal).
// A definition (such as a DEFAULT) uses it, but a value (such as in QUOTE or
// in the INSERTs of a dump) does not.
fn (v Value) definition_literal() string {
	if !v.is_null && v.typ.typ in [.is_varchar, .is_character, .is_clob] {
		return sql_string_literal(v.string_value())
	}

	return v.literal()
}

// sql_string_literal is s as a <character string literal>, such as 'it''s'. A
// control character (such as a newline or a tab) and a line or paragraph
// separator are not visible in the SQL. If s has one, the literal is a
// <Unicode character string literal> instead, and each one of these characters
// is a Unicode escape. A backslash is then two backslashes. For example, a
// newline between "a" and "b" is U&'a\000Ab'.
fn sql_string_literal(s string) string {
	if !s.runes().any(is_escaped_literal_character(it)) {
		return "'${s.replace("'", "''")}'"
	}

	mut sb := strings.new_builder(s.len + 10)
	sb.write_string("U&'")
	for c in s.runes() {
		if is_escaped_literal_character(c) {
			sb.write_string('\\${u32(c):04X}')
		} else if c == `\\` {
			sb.write_string('\\\\')
		} else if c == `'` {
			sb.write_string("''")
		} else {
			sb.write_rune(c)
		}
	}
	sb.write_u8(`'`)

	return sb.str()
}

// is_escaped_literal_character is true for a character that sql_string_literal
// writes as a Unicode escape: a control character (U+0000 to U+001F and U+007F
// to U+009F), or a line or paragraph separator (U+2028 and U+2029).
fn is_escaped_literal_character(c rune) bool {
	return c < 0x20 || (c >= 0x7F && c <= 0x9F) || c == 0x2028 || c == 0x2029
}

fn approximate_numeric_literal(s string) string {
	return if s.contains('e') { s } else { s + 'e0' }
}

// str is the string representation of the value. Each type has its own
// format. The null value is NULL (or UNKNOWN for a BOOLEAN),
// which is how "vsql cli" shows it.
pub fn (v Value) str() string {
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>
	if v.is_null {
		return if v.typ.typ == .is_boolean { 'UNKNOWN' } else { 'NULL' }
	}

	return match v.typ.typ {
		.is_boolean {
			v.bool_value().str()
		}
		.is_double_precision {
			f64_string(v.f64_value(), 64)
		}
		.is_real {
			f64_string(v.f64_value(), 32)
		}
		.is_bigint, .is_integer, .is_smallint {
			v.int_value().str()
		}
		.is_varchar, .is_character {
			v.string_value()
		}
		.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			v.time_value().str()
		}
		.is_decimal, .is_numeric {
			// The trailing zeros up to the scale are part of the value, so 12.00
			// does not become 12.
			//
			// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11.a.i
			v.numeric_value().str()
		}
		.is_clob {
			v.string_value()
		}
		// A binary string is shown as the hexadecimal digits of each octet, like
		// a <binary string literal>.
		.is_binary, .is_varbinary, .is_blob {
			v.string_value().bytes().hex().to_upper()
		}
		.is_decfloat {
			v.decfloat_value().str()
		}
		.is_interval_year_month, .is_interval_day_time {
			interval_string(v.typ, v.int_value())
		}
		// A JSON is shown as JSON text.
		.is_json {
			serialize_json(v.string_value())
		}
	}
}

// bool_value is the value of a BOOLEAN. It is not defined for UNKNOWN (a NULL),
// so check is_null first, or use is_true or is_false.
pub fn (v Value) bool_value() Boolean {
	unsafe {
		return Boolean(v.v.bool_value)
	}
}

// is_true is true if v is TRUE, but not if it is FALSE or UNKNOWN. A NULL does
// not set InternalValue, so its bool_value can be any value.
fn (v Value) is_true() bool {
	return !v.is_null && v.bool_value() == .is_true
}

// is_false is true if v is FALSE, but not if it is TRUE or UNKNOWN.
fn (v Value) is_false() bool {
	return !v.is_null && v.bool_value() == .is_false
}

// int_value is the value of a type that is stored as an integer (see
// Type.uses_int), such as an INTEGER.
pub fn (v Value) int_value() i64 {
	unsafe {
		return v.v.int_value
	}
}

// f64_value is the value of a type that is stored as an f64 (see
// Type.uses_f64), such as a DOUBLE PRECISION.
pub fn (v Value) f64_value() f64 {
	unsafe {
		return v.v.f64_value
	}
}

// string_value is the value of a character string or binary string. vsql reads
// a large value (see ``LargeValue``) the first time. The value is empty if vsql
// cannot read it, such as when another transaction changed the row and
// committed before the read. Row.get_string and Row.get_lob return that error
// instead.
pub fn (v Value) string_value() string {
	if v.is_large {
		mut lv := v.large_value()
		return lv.load() or { '' }
	}

	unsafe {
		return v.v.string_value
	}
}

// time_value is the value of a DATE, TIME or TIMESTAMP, or the zero Time for
// NULL.
pub fn (v Value) time_value() Time {
	// A NULL does not set InternalValue, so p can be any address.
	p := unsafe { v.v.time_value }
	return if v.is_null { Time{} } else { unsafe { *(&Time(p)) } }
}

fn (v Value) decfloat_value() DecFloat {
	// A NULL does not set InternalValue, so p can be any address.
	p := unsafe { v.v.decfloat_value }
	return if v.is_null { DecFloat{} } else { unsafe { *(&DecFloat(p)) } }
}

// numeric_value is the value of a NUMERIC or DECIMAL, or zero for NULL.
pub fn (v Value) numeric_value() Numeric {
	// A NULL does not set InternalValue, so p can be any address.
	p := unsafe { v.v.numeric_value }
	return if v.is_null { Numeric{} } else { unsafe { *(&Numeric(p)) } }
}
