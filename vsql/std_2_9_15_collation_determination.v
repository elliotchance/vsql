module vsql

import strings
import sync

// ISO/IEC 9075-2:2023, 9.15, Collation determination
//
// This file has the collations, and the rules that find the collation of a
// comparison. vsql has three collations (see builtin_collations), and each one
// is a collation of every character set (see character_set_names). CREATE
// COLLATION makes a copy of one of them.

// A Collation is the collation of a character string type, and its collation
// derivation. Each bit of collation_flags is a property of the collation. The
// other bits are a number for the name of the collation (see collation_names).
// The number 0 is no collation: the default collation of the character set,
// which is the same as UCS_BASIC.
type Collation = u32

// collation_no_pad is the NO PAD characteristic. Without it, the collation has
// PAD SPACE.
const collation_no_pad = Collation(1)
// collation_case_insensitive compares characters after the simple case folding
// of Unicode (see fold_case).
const collation_case_insensitive = Collation(2)
// collation_explicit is the explicit collation derivation of a COLLATE clause.
// Without it, the derivation is implicit.
const collation_explicit = Collation(4)
// collation_unresolved is a name that vsql has not found in the catalog yet
// (see resolve_collation). Its other flags are not known.
const collation_unresolved = Collation(8)
const collation_flags = Collation(15)
const collation_behavior = collation_no_pad | collation_case_insensitive

// collation_indeterminate is the collation of a value with two different
// implicit collations, such as a CASE with columns of different collations.
// It cannot be compared.
const collation_indeterminate = Collation(0xfffffff << 4)

// The names of the collations that every catalog has in INFORMATION_SCHEMA.
// They have the same number in each process.
const builtin_collations = [
	BuiltinCollation{'UCS_BASIC', Collation(1 << 4)},
	BuiltinCollation{'UCS_BASIC_NO_PAD', Collation(2 << 4) | collation_no_pad},
	BuiltinCollation{'UCS_BASIC_CI', Collation(3 << 4) | collation_case_insensitive},
]

struct BuiltinCollation {
	name      string
	collation Collation
}

// CollationNames has the name of each Collation number. The numbers are only
// for this process: a file has the names (see Type.str).
struct CollationNames {
mut:
	mutex   &sync.Mutex = sync.new_mutex()
	names   []string    = ['', 'INFORMATION_SCHEMA.UCS_BASIC', 'INFORMATION_SCHEMA.UCS_BASIC_NO_PAD',
		'INFORMATION_SCHEMA.UCS_BASIC_CI']
	numbers map[string]u32 = {
		'INFORMATION_SCHEMA.UCS_BASIC':        u32(1)
		'INFORMATION_SCHEMA.UCS_BASIC_NO_PAD': 2
		'INFORMATION_SCHEMA.UCS_BASIC_CI':     3
	}
}

const collation_names = &CollationNames{}

// collation_number is the number for the name of a collation (its storage_id),
// which is the same each time.
fn collation_number(name string) u32 {
	mut names := unsafe { &CollationNames(collation_names) }
	names.mutex.lock()
	defer {
		names.mutex.unlock()
	}
	if number := names.numbers[name] {
		return number
	}
	number := u32(names.names.len)
	names.names << name
	names.numbers[name] = number

	return number
}

// new_collation is a Collation with the name and the flags.
fn new_collation(name Identifier, flags Collation) Collation {
	return Collation(collation_number(name.storage_id()) << 4) | flags
}

// number is the number of the name of the collation.
fn (c Collation) number() u32 {
	return u32(c >> 4)
}

// is_default is true when a character string type has no collation, which is
// the default collation (UCS_BASIC).
fn (c Collation) is_default() bool {
	return c.number() == 0
}

// is_explicit is true for the explicit collation derivation.
fn (c Collation) is_explicit() bool {
	return c & collation_explicit != 0
}

// same_collation is true when a and b are the same collation, with any
// derivation. The default collation is UCS_BASIC.
fn (a Collation) same_collation(b Collation) bool {
	return a.number() == b.number() || (a.number() < 2 && b.number() < 2)
}

// implicit is the collation with the implicit collation derivation, such as
// for a column of a query.
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 18
fn (c Collation) implicit() Collation {
	return c & ~collation_explicit
}

// name is the name of the collation, such as INFORMATION_SCHEMA.UCS_BASIC.
// The default collation has the name of UCS_BASIC.
fn (c Collation) name() Identifier {
	mut names := unsafe { &CollationNames(collation_names) }
	names.mutex.lock()
	defer {
		names.mutex.unlock()
	}
	number := if c.is_default() { u32(1) } else { c.number() }

	return new_table_identifier(names.names[number]) or { panic(err) }
}

// str is the collation as SQL, such as "INFORMATION_SCHEMA"."UCS_BASIC".
fn (c Collation) str() string {
	return c.name().storage_sql()
}

// compare_collated compares two character strings with the collation.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 3
fn compare_collated(x string, y string, c Collation) CompareResult {
	if c & collation_case_insensitive != 0 {
		return compare_padded(fold_case(x), fold_case(y), c)
	}

	return compare_padded(x, y, c)
}

// compare_padded compares the octets of two strings, which is the order of
// the code points for UTF-8. With PAD SPACE, the shorter string has spaces at
// the end until it is as long as the other string. When strings are equal,
// the string that MAX, MIN, DISTINCT, UNION and the other operations keep is
// implementation-dependent.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 3.b to 3.d
fn compare_padded(x string, y string, c Collation) CompareResult {
	mut a := x
	mut b := y
	if c & collation_no_pad == 0 {
		if a.len < b.len {
			a += strings.repeat(` `, b.len - a.len)
		} else if b.len < a.len {
			b += strings.repeat(` `, a.len - b.len)
		}
	}

	if a < b {
		return .is_less
	}
	if a > b {
		return .is_greater
	}

	return .is_equal
}

// fold_case is the simple case folding of each character (see
// simple_case_folding).
fn fold_case(s string) string {
	if s.is_ascii() {
		return s.to_lower_ascii()
	}

	return replace_case_mappings(s, simple_case_folding)
}

// comparison_collation is the collation of a comparison of x and y, or an
// error if the collations do not agree. An explicit collation (COLLATE) is
// first. Then an implicit collation (such as of a column) is before no
// collation (such as of a literal).
//
// ISO/IEC 9075-2:2023, 9.15, Collation determination, Syntax Rules, 4
fn comparison_collation(x Collation, y Collation) !Collation {
	result := combine_collations(x, y)!
	if result.same_collation(collation_indeterminate) {
		// A value from two different implicit collations (such as a CASE)
		// has no collation to name.
		if x.same_collation(collation_indeterminate) || y.same_collation(collation_indeterminate) {
			return sqlstate_42601('cannot compare a value with an indeterminate collation, use COLLATE to choose one')
		}
		return sqlstate_42601('cannot compare values with different collations: ${x.implicit().str()} and ${y.implicit().str()}')
	}

	return result
}

// combine_collations is the collation of a result from values with the
// collations x and y, such as the values of a CASE. A value with two different
// implicit collations cannot be compared (collation_indeterminate). Two
// different explicit collations are an error.
//
// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.a.ii
fn combine_collations(x Collation, y Collation) !Collation {
	if x.is_explicit() && y.is_explicit() {
		if !x.same_collation(y) {
			return sqlstate_42601('conflicting collations: ${x.str()} and ${y.str()}')
		}
		return x
	}
	if x.is_explicit() {
		return x
	}
	if y.is_explicit() || x.is_default() {
		return y
	}
	if !y.is_default() && !x.same_collation(y) {
		return collation_indeterminate
	}

	return x
}

// runtime_collation is the collation that compare uses for two values. The
// compiler has already found the collation of the comparison. If the
// collations of the values were not the same, it changed them (see
// with_collation).
fn runtime_collation(x Collation, y Collation) Collation {
	if x.is_explicit() {
		return x
	}
	if y.is_explicit() || x.is_default() {
		return y
	}

	return x
}

// operand_collation is the collation that e must have: the collation of its
// character string operands, when e is a character string without a
// collation. For example, SUBSTRING and UPPER of a column have the collation
// of the column. Two operands with different collations are combined like the
// values of a CASE (see combine_collations). If e keeps its collation, the
// result is the collation of e.
//
// The caller applies the collation with with_collation, if it is not the
// collation of e. It is not done here, because -autofree does not free the
// result of a function that can return its parameter.
//
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 4.b
fn operand_collation(e BoundExpr) !Collation {
	if !e.typ.typ.is_string() || !e.typ.collation.is_default() {
		return e.typ.collation
	}

	mut collation := Collation(0)
	for arg in e.args {
		if arg.typ.typ.is_string() {
			collation = combine_collations(collation, arg.typ.collation)!
		}
	}

	return collation
}
