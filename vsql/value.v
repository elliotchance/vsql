// value.v contains Value, which holds an SQL value of each type, in memory and
// for storage. vsql uses Value everywhere, and a Result also returns its values
// as Values.

module vsql

import math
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
	// A local, not an if expression, because -autofree does not free a call
	// result in an interpolation, or the string of an if expression.
	mut op := ''
	if !e.is_large {
		literal := e.literal()
		op = 'VALUE ${literal}'
	}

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

// own_string is a copy of s with -autofree, and s without it. Use it for a
// variable that gets a new value, because -autofree frees the original
// (https://github.com/vlang/v/issues/32944). The garbage collector does not
// need the copy.
fn own_string(s string) string {
	$if autofree {
		return s.clone()
	}
	return s
}

// builder_string is sb.str(). Use it for "return sb.str()", because -autofree
// then thinks that the result is a part of sb. It moves sb to the heap and
// leaks it, and a caller copies the result and leaks the original
// (https://github.com/vlang/v/issues/33769).
fn builder_string(mut sb strings.Builder) string {
	return sb.str()
}

// write_hex4 writes c in upper case hexadecimal with zeros on the left to at
// least 4 digits, the same as '${c:04X}'. -autofree does not free that string
// (https://github.com/vlang/v/issues/34234), and it does not free hex because
// upper is from it (https://github.com/vlang/v/issues/34397).
fn write_hex4(mut sb strings.Builder, c u32) {
	hex := c.hex()
	upper := hex.to_upper()
	unsafe { free_unfreed_string(hex) }
	for _ in upper.len .. 4 {
		sb.write_u8(`0`)
	}
	sb.write_string(upper)
}

// write_zpad writes n with zeros on the left to width digits, the same as
// '${n:0W}'. Use it instead of sb.write_string('${n:02}'), because -autofree
// does not free that string (https://github.com/vlang/v/issues/34234).
fn write_zpad(mut sb strings.Builder, n i64, width int) {
	mut digits := 1
	mut rest := if n < 0 { -n } else { n }
	for rest >= 10 {
		rest /= 10
		digits++
	}
	if n < 0 {
		sb.write_u8(`-`)
		digits++
	}
	for _ in digits .. width {
		sb.write_u8(`0`)
	}
	sb.write_decimal(if n < 0 { -n } else { n })
}

// runes_string is ra.string(). Use it instead, because ra.string() returns
// sb.str() of a local builder, thus -autofree moves the builder to the heap
// and leaks it (https://github.com/vlang/v/issues/33769).
fn runes_string(ra []rune) string {
	mut sb := strings.new_builder(ra.len)
	sb.write_runes(ra)
	return builder_string(mut sb)
}

// map_value is the value of key in m (a copy), or none. Use it instead of
// "m[key] or { ... }". -autofree does not copy that value, thus the caller
// frees the value that is still in m (https://github.com/vlang/v/issues/32937).
fn map_value[K, V](m map[K]V, key K) ?V {
	// The "or" form, because -autofree makes a zero value for "m[key]" and
	// never frees it.
	v := m[key] or { return none }
	$if autofree {
		// own_value for a struct, because own_copy(&v) copies v to the heap
		// and leaks it. $else, because the address of v, even after the
		// return, also copies v to the heap.
		$if V is $struct || V is $sumtype || V is $interface {
			return own_value(v)
		} $else {
			return own_copy(&v)
		}
	}
	return v
}

// own_array is a copy of a with -autofree, and a without it, like own_string.
fn own_array[T](a []T) []T {
	$if autofree {
		return a.clone()
	}
	return a
}

// own_strings is a copy of a that has its own strings with -autofree, and a
// without it. own_array shares the strings, and -autofree thinks that a generic
// function can return its argument, so the caller would not free a.
fn own_strings(a []string) []string {
	$if autofree {
		return a.map(it.clone())
	}
	return a
}

// copy_strings is a copy of a that has its own strings. The clone of an array
// shares the strings.
fn copy_strings(a []string) []string {
	return a.map(it.clone())
}

// free_string_list frees the strings of a, and makes a empty. With -autofree,
// free() of a []string also frees its strings.
fn free_string_list(mut a []string) {
	$if autofree {
		$if !vsql_arena ? {
			unsafe { a.free() }
		}
	}
	a = []string{}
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

// A ValueHeap is what a Value has on the heap, in its InternalValue.
enum ValueHeap {
	nothing
	text
	time
	numeric
	decfloat
	large
}

// heap is what v has on the heap. A NULL has nothing on the heap. Its
// InternalValue can still have a pointer that is not nil, because V sets the
// string of a new InternalValue to '', which is also its pointers.
fn (v &Value) heap() ValueHeap {
	if v.is_null {
		return .nothing
	}
	if v.is_large {
		return .large
	}
	return match v.typ.typ {
		.is_character, .is_varchar, .is_clob, .is_binary, .is_varbinary, .is_blob, .is_json {
			.text
		}
		.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			.time
		}
		.is_numeric, .is_decimal {
			.numeric
		}
		.is_decfloat {
			.decfloat
		}
		else {
			.nothing
		}
	}
}

// free frees what v has on the heap. With -autofree, a Value owns its string
// or the value that its pointer points to. -autofree does not free a field of
// a union, so free does it. A copy of a Value that -autofree makes is a clone,
// so the copy has its own. With the statement arena (-d vsql_arena), the arena
// frees the values instead, so free does nothing.
@[unsafe]
fn (mut v Value) free() {
	$if autofree {
		$if !vsql_arena ? {
			unsafe { v.free_heap() }
		}
	}
}

// free_unless_shared frees v, unless r has the same heap memory, such as when
// r is the result of a CAST of v to its own type. The pointer of each heap
// value (and of the text of a string) is the first field of the union.
fn (mut v Value) free_unless_shared(r Value) {
	$if autofree {
		$if !vsql_arena ? {
			h := v.heap()
			if h != .nothing && h == r.heap()
				&& unsafe { voidptr(v.v.time_value) == voidptr(r.v.time_value) } {
				return
			}
			unsafe { v.free_heap() }
		}
	}
}

@[unsafe]
fn (mut v Value) free_heap() {
	match v.heap() {
		.nothing {}
		.text {
			unsafe { v.v.string_value.free() }
		}
		.time {
			p := unsafe { v.v.time_value }
			if !isnil(p) {
				unsafe { free(p) }
			}
		}
		// -autofree frees the fields of n when the function ends (big.Integer
		// has no public free).
		.numeric {
			p := unsafe { v.v.numeric_value }
			if !isnil(p) {
				n := unsafe { *(&Numeric(p)) }
				unsafe { free(p) }
				_ = n
			}
		}
		.decfloat {
			p := unsafe { v.v.decfloat_value }
			if !isnil(p) {
				d := unsafe { *(&DecFloat(p)) }
				unsafe { free(p) }
				_ = d
			}
		}
		.large {
			p := unsafe { v.v.large_value }
			if !isnil(p) {
				lv := unsafe { *(&LargeValue(p)) }
				unsafe { free(p) }
				_ = lv
			}
		}
	}
	unsafe {
		v.v = InternalValue{}
	}
}

// clone is a copy of v that has its own string or value (see free).
fn (v Value) clone() Value {
	$if autofree {
		mut iv := InternalValue{}
		match v.heap() {
			.nothing {
				iv = v.v
			}
			.text {
				iv.string_value = unsafe { v.v.string_value }.clone()
			}
			.time {
				p := unsafe { v.v.time_value }
				if !isnil(p) {
					iv.time_value = box_time(unsafe { *(&Time(p)) })
				}
			}
			.numeric {
				if !isnil(unsafe { v.v.numeric_value }) {
					iv.numeric_value = box_numeric(v.numeric_value())
				}
			}
			.decfloat {
				if !isnil(unsafe { v.v.decfloat_value }) {
					iv.decfloat_value = box_decfloat(v.decfloat_value())
				}
			}
			.large {
				p := unsafe { v.v.large_value }
				if !isnil(p) {
					lv := unsafe { &LargeValue(p) }
					iv.large_value = voidptr(&LargeValue{
						table_id:   lv.table_id
						value_id:   lv.value_id
						octets:     lv.octets
						characters: lv.characters
						chunk_size: lv.chunk_size
						storage:    lv.storage
						loaded:     lv.loaded
						data:       lv.data.clone()
					})
				}
			}
		}
		return Value{
			is_large: v.is_large
			typ:      v.typ
			is_null:  v.is_null
			v:        iv
		}
	}
	return v
}

// new_null_value creates a NULL value of a specific type. In SQL, all NULL
// values need to have a type.
pub fn new_null_value(typ SQLType) Value {
	return Value{
		typ:     Type{typ, 0, 0, false, false}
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
		typ: Type{.is_boolean, 0, 0, false, false}
		v:   InternalValue{
			bool_value: u8(if b { Boolean.is_true } else { Boolean.is_false })
		}
	}
}

// new_unknown_value returns an ``UNKNOWN`` value. This is the ``NULL``
// representation of ``BOOLEAN``.
pub fn new_unknown_value() Value {
	return Value{
		typ:     Type{.is_boolean, 0, 0, false, false}
		is_null: true
	}
}

// new_double_precision_value creates a ``DOUBLE PRECISION`` value.
pub fn new_double_precision_value(x f64) Value {
	return Value{
		typ: Type{.is_double_precision, 0, 0, false, false}
		v:   InternalValue{
			f64_value: x
		}
	}
}

// new_integer_value creates an ``INTEGER`` value.
pub fn new_integer_value(x int) Value {
	return Value{
		typ: Type{.is_integer, 0, 0, false, false}
		v:   InternalValue{
			int_value: x
		}
	}
}

// new_bigint_value creates a ``BIGINT`` value.
pub fn new_bigint_value(x i64) Value {
	return Value{
		typ: Type{.is_bigint, 0, 0, false, false}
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
		typ: Type{.is_real, 0, 0, false, false}
		v:   InternalValue{
			f64_value: x
		}
	}
}

// new_smallint_value creates a ``SMALLINT`` value.
pub fn new_smallint_value(x i16) Value {
	return Value{
		typ: Type{.is_smallint, 0, 0, false, false}
		v:   InternalValue{
			int_value: x
		}
	}
}

// new_varchar_value creates a ``CHARACTER VARYING`` value.
pub fn new_varchar_value(x string) Value {
	return Value{
		typ: Type{.is_varchar, x.len_utf8(), 0, false, false}
		v:   InternalValue{
			string_value: own_string(x)
		}
	}
}

// new_character_value creates a ``CHARACTER`` value. Its size is the length of
// the string, in characters (not bytes).
pub fn new_character_value(x string) Value {
	return Value{
		typ: Type{.is_character, x.len_utf8(), 0, false, false}
		v:   InternalValue{
			string_value: own_string(x)
		}
	}
}

// new_typed_string_value is a character or binary string value with the type
// typ. It is new_varchar_value(x).with_type(typ), without the copy that
// with_type makes, which -autofree does not free when the value is a call
// result.
fn new_typed_string_value(typ Type, x string) Value {
	return Value{
		typ: typ
		v:   InternalValue{
			string_value: own_string(x)
		}
	}
}

// new_clob_value creates a ``CHARACTER LARGE OBJECT`` value.
pub fn new_clob_value(x string) Value {
	return Value{
		typ: Type{.is_clob, x.len_utf8(), 0, false, false}
		v:   InternalValue{
			string_value: own_string(x)
		}
	}
}

// new_binary_value creates a ``BINARY`` value of the octets of x. The size is
// the number of octets.
pub fn new_binary_value(x []u8) Value {
	return new_binary_string_value(.is_binary, x.bytestr())
}

// new_binary_string_value is a BINARY, BINARY VARYING or BINARY LARGE OBJECT
// of the octets of x.
fn new_binary_string_value(typ SQLType, x string) Value {
	return Value{
		typ: Type{typ, x.len, 0, false, false}
		v:   InternalValue{
			string_value: own_string(x)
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

	return Value{
		typ: n.typ
		v:   InternalValue{
			numeric_value: box_numeric(n.normalize_denominator(n.typ))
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

fn new_numeric_value_from_numeric(n Numeric) Value {
	return Value{
		typ: n.typ
		v:   InternalValue{
			numeric_value: box_numeric(n.normalize_denominator(n.typ))
		}
	}
}

fn new_decimal_value_from_numeric(n Numeric) Value {
	typ := new_type('DECIMAL', n.typ.size, n.typ.scale)

	return Value{
		typ: typ
		v:   InternalValue{
			numeric_value: box_numeric(n.normalize_denominator(n.typ))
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

fn f64_string(x f64, bits i16) string {
	// Locals and returns, and not "s = ..." or "s +=", because -autofree does
	// not free the old string (https://github.com/vlang/v/issues/33541), or the
	// result of an if expression.
	s := f64_digits(x, bits)

	if s.contains('e') {
		if !s.contains('.') {
			return s
		}
		parts := s.split('e')
		mantissa := parts[0].trim_right('0')
		return '${mantissa}e${parts[1]}'
	}

	if !s.contains('.') {
		return '${s}e0'
	}
	trimmed := s.trim_right('0')
	return '${trimmed}e0'
}

// f64_digits is x with the number of digits of a REAL (bits is 32) or a
// DOUBLE PRECISION.
fn f64_digits(x f64, bits i16) string {
	if bits == 32 {
		return '${x:.6}'
	}

	return '${x:.12}'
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
		// A local, because -autofree does not free a call result that is an
		// argument.
		text := v.str()
		return sql_string_literal(text)
	}

	return v.str()
}

// literal returns the value as an SQL literal that gives the same value in a
// statement, such as ``'it''s'`` or ``DATE '2022-06-30'``.
pub fn (v Value) literal() string {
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
			// Locals, because -autofree does not free a call result that is
			// the receiver of a call, or a call result in an interpolation.
			s := v.string_value()
			escaped := s.replace("'", "''")
			"'${escaped}'"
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
	// A loop and locals, because -autofree does not free a call result that
	// is a receiver or a part of an interpolation.
	mut escaped := false
	mut j := 0
	for j < s.len {
		c, n := decode_rune_at(s, j)
		j += n
		if is_escaped_literal_character(c) {
			escaped = true
			break
		}
	}
	if !escaped {
		quoted := s.replace("'", "''")
		literal := "'${quoted}'"
		return literal
	}

	mut sb := strings.new_builder(s.len + 10)
	sb.write_string("U&'")
	// An index, and a local for each escape, because -autofree does not free
	// the result of runes() in a for-in loop, or an interpolation that is an
	// argument.
	mut i := 0
	for i < s.len {
		c, n := decode_rune_at(s, i)
		i += n
		if is_escaped_literal_character(c) {
			sb.write_u8(`\\`)
			write_hex4(mut sb, u32(c))
		} else if c == `\\` {
			sb.write_string('\\\\')
		} else if c == `'` {
			sb.write_string("''")
		} else {
			sb.write_rune(c)
		}
	}
	sb.write_u8(`'`)

	return builder_string(mut sb)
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
			binary_value_str(v)
		}
		.is_decfloat {
			decfloat_value_str(v)
		}
		.is_interval_year_month, .is_interval_day_time {
			interval_string(v.typ, v.int_value())
		}
		// A JSON is shown as JSON text.
		.is_json {
			json_value_str(v)
		}
	}
}

// binary_value_str is Value.str of a binary string. The functions for the
// types of Value.str use locals, because -autofree does not free a call result
// that is a receiver or an argument.
//
// It is manualfree, because -autofree does not free a local when the function
// returns a result of a method of it
// (https://github.com/vlang/v/issues/33890).
@[manualfree]
fn binary_value_str(v Value) string {
	text := v.string_value()
	octets := text.bytes()
	digits := octets.hex()
	upper := digits.to_upper()
	$if autofree {
		$if !vsql_arena ? {
			unsafe {
				text.free()
				octets.free()
				digits.free()
			}
		}
	}
	return upper
}

// decfloat_value_str is Value.str of a DECFLOAT (see binary_value_str).
fn decfloat_value_str(v Value) string {
	d := v.decfloat_value()
	return d.str()
}

// json_value_str is Value.str of a JSON (see binary_value_str).
fn json_value_str(v Value) string {
	text := v.string_value()
	return serialize_json(text)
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
	// With -autofree, the caller owns the string that it gets (see free).
	if v.is_large {
		mut lv := v.large_value()
		// load returns a copy with -autofree, so the caller owns it. A local,
		// because -autofree does not free the result of an "or" that is an
		// argument.
		s := lv.load() or { return '' }
		return s
	}

	unsafe {
		return own_string(v.v.string_value)
	}
}

// time_value is the value of a DATE, TIME or TIMESTAMP, or the zero Time for
// NULL.
pub fn (v Value) time_value() Time {
	// A NULL has the zero Time.
	p := unsafe { v.v.time_value }
	return if isnil(p) { Time{} } else { unsafe { *(&Time(p)) } }
}

fn (v Value) decfloat_value() DecFloat {
	// A NULL has the zero DecFloat.
	// With -autofree, the caller owns the coefficient (see free).
	p := unsafe { v.v.decfloat_value }
	if isnil(p) {
		return DecFloat{}
	}
	d := unsafe { &DecFloat(p) }
	return DecFloat{
		coefficient: own_integer(d.coefficient)
		exponent:    d.exponent
	}
}

// numeric_value is the value of a NUMERIC or DECIMAL, or zero for NULL.
pub fn (v Value) numeric_value() Numeric {
	// A NULL has the zero Numeric.
	// With -autofree, the caller owns the integers (see free).
	p := unsafe { v.v.numeric_value }
	if isnil(p) {
		return Numeric{}
	}
	n := unsafe { &Numeric(p) }
	return Numeric{
		typ:         n.typ
		numerator:   own_integer(n.numerator)
		denominator: own_integer(n.denominator)
	}
}
