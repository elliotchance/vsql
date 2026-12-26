module vsql

// ISO/IEC 9075-2:2023, 24.1, SQLSTATE
//
// The standard does not define a code for each error. For an error without a
// code in the standard, vsql uses the code of PostgreSQL:
// https://www.postgresql.org/docs/9.4/errcodes-appendix.html
//
// ISO/IEC 9075-1:2023, 4.10.3.4, Status parameters, and the codes by ISO/IEC 9075-1:2023, 8.1, SQLSTATE (in ISO/IEC 9075-1:2023, 8, Status codes)

// sqlstate_to_int converts the 5 character SQLSTATE code (such as "42P01") into
// an integer. sqlstate_from_int() converts the integer back to the code.
//
// If code is not valid, the result has no meaning.
pub fn sqlstate_to_int(code string) int {
	upper_code := code.to_upper()

	return sqlstate_chr(upper_code[0]) * 1679616 + sqlstate_chr(upper_code[1]) * 46656 +
		sqlstate_chr(upper_code[2]) * 1296 + sqlstate_chr(upper_code[3]) * 36 +
		sqlstate_chr(upper_code[4])
}

fn sqlstate_chr(ch u8) int {
	if ch <= `9` {
		return ch - u8(`0`)
	}

	return ch - u8(`A`) + 10
}

fn sqlstate_ord(ch int) u8 {
	if ch <= 9 {
		return u8(`0`) + u8(ch)
	}

	return u8(`A`) + (u8(ch) - 10)
}

// sqlstate_from_int converts an integer from sqlstate_to_int back to its
// SQLSTATE code.
pub fn sqlstate_from_int(code int) string {
	mut b := []u8{len: 5}

	mut i := 0
	mut left := code
	for m in [1679616, 46656, 1296, 36, 1] {
		x := int(left / m)
		b[i] = sqlstate_ord(x)
		left -= x * m
		i++
	}

	return b.bytestr()
}

// SQLState is a compatible V error. It contains a human-readable message and
// the SQLSTATE code.
pub struct SQLState {
	msg  string
	code int
}

// violated_constraint is the constraint that was violated, for an integrity
// constraint violation (class 23), or a transaction rollback because of one
// (40002). It is none for any other error.
pub fn violated_constraint(err IError) ?Identifier {
	return match err {
		SQLState23001 { err.constraint }
		SQLState23502 { err.constraint }
		SQLState23503 { err.constraint }
		SQLState23505 { err.constraint }
		SQLState23514 { err.constraint }
		SQLState40002 { err.constraint }
		else { none }
	}
}

// condition_table is the table that a condition identifies, for the
// CATALOG_NAME, SCHEMA_NAME and TABLE_NAME of a diagnostics area, with the
// column (for its COLUMN_NAME) as the sub_entity_name. The table is:
//
// - the table that contains the violated constraint, for an integrity
//   constraint violation (class 23) or a transaction rollback because of one
//   (40002).
// - the table that does not exist, for no such table (42P01). It is none if a
//   different object (such as a sequence) does not exist.
// - the table that already exists, for a duplicate table (42P07).
// - the table (if there is one) and the column, for no such column (42703).
// - the table that the statement defines, for a syntax error in a CREATE TABLE
//   or ALTER TABLE (such as a column that is defined more than once).
// - the view, for a with check option violation (44000).
//
// It is none for any other error. Its parts are empty if the condition does not
// know them.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 4.f.ii.1.B, 4.h.i.1.A, 4.h.ii and 4.j
// ISO/IEC 9075-3:2003, 6.33, GetDiagField, General Rules, 12.i.ii.2.A, 12.i.iii.1, 12.i.iii.2 and 12.i.v
pub fn condition_table(err IError) ?Identifier {
	return match err {
		SQLState23001 { err.table }
		SQLState23502 { err.table }
		SQLState23503 { err.table }
		SQLState23505 { err.table }
		SQLState23514 { err.table }
		SQLState40002 { err.table }
		SQLState44000 { err.table }
		SQLState42601 {
			if err.table.entity_name == '' && err.table.sub_entity_name == '' {
				none
			} else {
				err.table
			}
		}
		SQLState42703 { err.table }
		SQLState42P01 {
			if err.table.entity_name == '' { none } else { err.table }
		}
		SQLState42P07 {
			if err.table.entity_name == '' { none } else { err.table }
		}
		else { none }
	}
}

// invalid_cursor is the name of the cursor that is in the invalid state, for an
// invalid cursor state (24000). It is none for any other error.
pub fn invalid_cursor(err IError) ?string {
	return if err is SQLState24000 { err.cursor_name } else { none }
}

// msg returns the human-readable message. With -autofree, it returns a copy,
// because the caller owns (and frees) the result, and vsql often keeps the
// error, for example a warning (see own_string).
fn (err SQLState) msg() string {
	return err.msg
}

// code returns the SQLSTATE as an integer. Use sqlstate_from_int to change it
// to a string.
fn (err SQLState) code() int {
	return err.code
}

// SQLState01001 is SQLSTATE 01001, cursor operation conflict (a warning). A
// statement changes a row that another statement also changed while a cursor
// is open. cursor_name is the cursor that caused it.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 4.e
pub struct SQLState01001 {
	SQLState
	cursor_name string
}

fn sqlstate_01001(cursor_name string) IError {
	return SQLState01001{
		code:        sqlstate_to_int('01001')
		msg:         'cursor operation conflict: ${cursor_name}'
		cursor_name: cursor_name
	}
}

// conflicting_cursor returns the name of the cursor that caused a warning:
// cursor operation conflict (01001), or none for any other condition.
pub fn conflicting_cursor(err IError) ?string {
	if err is SQLState01001 {
		return err.cursor_name
	}

	return none
}

// SQLState01003 is SQLSTATE 01003, null value eliminated in set function
// (a warning).
pub struct SQLState01003 {
	SQLState
}

fn sqlstate_01003() IError {
	return SQLState01003{
		code: sqlstate_to_int('01003')
		msg:  'null value eliminated in set function'
	}
}

// SQLState02000 is SQLSTATE 02000, no data (a completion condition, not an
// error). For example, an UPDATE or DELETE did not identify a row, or a FETCH
// moved after the last row.
pub struct SQLState02000 {
	SQLState
}

fn sqlstate_02000() IError {
	return SQLState02000{
		code: sqlstate_to_int('02000')
		msg:  'no data'
	}
}

// SQLState01004 is SQLSTATE 01004, string data, right truncation (a warning).
// For example, a CAST removed characters that were not spaces.
pub struct SQLState01004 {
	SQLState
}

fn sqlstate_01004() IError {
	return SQLState01004{
		code: sqlstate_to_int('01004')
		msg:  'string data, right truncation'
	}
}

// SQLState21000 is SQLSTATE 21000, cardinality violation. For example, a scalar
// subquery returned more than one row.
pub struct SQLState21000 {
	SQLState
}

fn sqlstate_21000() IError {
	return SQLState21000{
		code: sqlstate_to_int('21000')
		msg:  'cardinality violation: more than one row returned by a subquery used as an expression'
	}
}

// SQLState24000 is SQLSTATE 24000, invalid cursor state: a cursor is not in the
// right state for a statement. An example is a FETCH of a cursor that is not
// open. cursor_name is that cursor.
pub struct SQLState24000 {
	SQLState
	cursor_name string
}

fn sqlstate_24000(cursor_name string, msg string) IError {
	return SQLState24000{
		code:        sqlstate_to_int('24000')
		msg:         'invalid cursor state: ${msg}'
		cursor_name: cursor_name
	}
}

// SQLState34000 is SQLSTATE 34000, invalid cursor name: there is no cursor with
// the name, or a statement cannot use it (such as a positioned DELETE of a
// cursor that is not updatable).
pub struct SQLState34000 {
	SQLState
}

fn sqlstate_34000(msg string) IError {
	return SQLState34000{
		code: sqlstate_to_int('34000')
		msg:  'invalid cursor name: ${msg}'
	}
}

// SQLState0F001 is SQLSTATE 0F001, invalid LOB locator. Either vsql cannot
// read a large value, or a locator is not valid. A large value is not
// available after a different transaction changed its row and committed. Then
// vsql removed the version of the row that had the value.
pub struct SQLState0F001 {
	SQLState
}

fn sqlstate_0f001() IError {
	return SQLState0F001{
		code: sqlstate_to_int('0F001')
		msg:  'invalid LOB locator: the value is no longer available'
	}
}

// sqlstate_0f001_locator is SQLSTATE 0F001 for a locator that is not valid.
// The SQL-transaction that generated it ended, or a rollback to a savepoint
// made it invalid.
fn sqlstate_0f001_locator(locator i64) IError {
	return SQLState0F001{
		code: sqlstate_to_int('0F001')
		msg:  'invalid LOB locator: ${locator}'
	}
}

// SQLState22001 is SQLSTATE 22001, string data right truncation - the character
// value is too long for the destination.
pub struct SQLState22001 {
	SQLState
	to Type
}

fn sqlstate_22001(to Type) IError {
	return SQLState22001{
		code: sqlstate_to_int('22001')
		msg:  'string data right truncation for ${to}'
		to:   to
	}
}

// SQLState22003 is SQLSTATE 22003, numeric value out of range.
pub struct SQLState22003 {
	SQLState
}

fn sqlstate_22003() IError {
	return SQLState22003{
		code: sqlstate_to_int('22003')
		msg:  'numeric value out of range'
	}
}

// SQLState22004 is SQLSTATE 22004: a value that must not be NULL is NULL.
pub struct SQLState22004 {
	SQLState
}

fn sqlstate_22004(msg string) IError {
	return SQLState22004{
		code: sqlstate_to_int('22004')
		msg:  'null value not allowed: ${msg}'
	}
}

// SQLState22007 is SQLSTATE 22007, invalid datetime format.
pub struct SQLState22007 {
	SQLState
}

fn sqlstate_22007() IError {
	return SQLState22007{
		code: sqlstate_to_int('22007')
		msg:  'invalid datetime format'
	}
}

// SQLState22006 is SQLSTATE 22006, invalid interval format. A character string
// cast to an interval is not an interval literal, or an <unquoted interval
// string> of its type.
pub struct SQLState22006 {
	SQLState
}

fn sqlstate_22006() IError {
	return SQLState22006{
		code: sqlstate_to_int('22006')
		msg:  'invalid interval format'
	}
}

// SQLState22008 is SQLSTATE 22008, datetime field overflow. Datetime arithmetic
// gives a date that does not exist (such as 2021-02-31), or a year that is not
// between 1 and 9999.
pub struct SQLState22008 {
	SQLState
}

fn sqlstate_22008() IError {
	return SQLState22008{
		code: sqlstate_to_int('22008')
		msg:  'datetime field overflow'
	}
}

// SQLState2200P is SQLSTATE 2200P, interval value out of range: the SUM or AVG
// of intervals does not fit in an interval.
pub struct SQLState2200P {
	SQLState
}

fn sqlstate_2200p() IError {
	return SQLState2200P{
		code: sqlstate_to_int('2200P')
		msg:  'interval value out of range'
	}
}

// SQLState22015 is SQLSTATE 22015, interval field overflow: an interval has
// more digits in its leading field than the leading field precision of its
// type.
pub struct SQLState22015 {
	SQLState
}

fn sqlstate_22015() IError {
	return SQLState22015{
		code: sqlstate_to_int('22015')
		msg:  'interval field overflow'
	}
}

// SQLState22009 is SQLSTATE 22009, invalid time zone displacement value: a time
// zone is out of range (see min_time_zone_displacement).
pub struct SQLState22009 {
	SQLState
}

fn sqlstate_22009() IError {
	return SQLState22009{
		code: sqlstate_to_int('22009')
		msg:  'invalid time zone displacement value'
	}
}

// SQLState2200B is SQLSTATE 2200B, escape character conflict: the ESCAPE of a
// SIMILAR TO is ":" and the pattern has a character class, such as "[:ALPHA:]".
pub struct SQLState2200B {
	SQLState
}

fn sqlstate_2200b() IError {
	return SQLState2200B{
		code: sqlstate_to_int('2200B')
		msg:  'escape character conflict'
	}
}

// SQLState2200C is SQLSTATE 2200C, invalid use of escape character. The ESCAPE
// of a SIMILAR TO is a special character, and the pattern uses it other than to
// escape a character.
pub struct SQLState2200C {
	SQLState
}

fn sqlstate_2200c() IError {
	return SQLState2200C{
		code: sqlstate_to_int('2200C')
		msg:  'invalid use of escape character'
	}
}

// SQLState2200D is SQLSTATE 2200D, invalid escape octet: the ESCAPE of a LIKE
// of binary strings is not one octet.
pub struct SQLState2200D {
	SQLState
}

fn sqlstate_2200d() IError {
	return SQLState2200D{
		code: sqlstate_to_int('2200D')
		msg:  'invalid escape octet'
	}
}

// SQLState2200H is SQLSTATE 2200H, sequence generator limit exceeded.
pub struct SQLState2200H {
	SQLState
	generator_name string
}

fn sqlstate_2200h(generator_name string) IError {
	return SQLState2200H{
		code: sqlstate_to_int('2200H')
		msg:  'sequence generator limit exceeded: ${generator_name}'
	}
}

// SQLState22011 is SQLSTATE 22011, substring error.
pub struct SQLState22011 {
	SQLState
}

fn sqlstate_22011() IError {
	return SQLState22011{
		code: sqlstate_to_int('22011')
		msg:  'substring error'
	}
}

// SQLState22012 is SQLSTATE 22012, divide by zero.
pub struct SQLState22012 {
	SQLState
}

fn sqlstate_22012() IError {
	return SQLState22012{
		code: sqlstate_to_int('22012')
		msg:  'division by zero'
	}
}

// SQLState2201E is SQLSTATE 2201E, invalid argument for natural logarithm.
pub struct SQLState2201E {
	SQLState
}

fn sqlstate_2201e() IError {
	return SQLState2201E{
		code: sqlstate_to_int('2201E')
		msg:  'invalid argument for natural logarithm'
	}
}

// SQLState2201F is SQLSTATE 2201F, invalid argument for power function.
pub struct SQLState2201F {
	SQLState
}

fn sqlstate_2201f() IError {
	return SQLState2201F{
		code: sqlstate_to_int('2201F')
		msg:  'invalid argument for power function'
	}
}

// SQLState2201G is SQLSTATE 2201G, invalid argument for width bucket function.
pub struct SQLState2201G {
	SQLState
}

fn sqlstate_2201g() IError {
	return SQLState2201G{
		code: sqlstate_to_int('2201G')
		msg:  'invalid argument for width bucket function'
	}
}

// SQLState22018 is SQLSTATE 22018, invalid character value for cast.
pub struct SQLState22018 {
	SQLState
}

fn sqlstate_22018() IError {
	return SQLState22018{
		code: sqlstate_to_int('22018')
		msg:  'invalid character value for cast'
	}
}

// SQLState22021 is SQLSTATE 22021, character not in repertoire: READ_FILE read
// a file that is not UTF-8.
pub struct SQLState22021 {
	SQLState
}

fn sqlstate_22021(msg string) IError {
	return SQLState22021{
		code: sqlstate_to_int('22021')
		msg:  'character not in repertoire: ${msg}'
	}
}

// SQLState22019 is SQLSTATE 22019, invalid escape character: the ESCAPE of a
// LIKE is not exactly one character.
pub struct SQLState22019 {
	SQLState
}

fn sqlstate_22019() IError {
	return SQLState22019{
		code: sqlstate_to_int('22019')
		msg:  'invalid escape character'
	}
}

// SQLState2201B is SQLSTATE 2201B, invalid regular expression.
pub struct SQLState2201B {
	SQLState
}

fn sqlstate_2201b() IError {
	return SQLState2201B{
		code: sqlstate_to_int('2201B')
		msg:  'invalid regular expression'
	}
}

// SQLState2201S is SQLSTATE 2201S, invalid XQuery regular expression: the
// pattern of a regex function (such as OCCURRENCES_REGEX) is not an XQuery
// regular expression.
pub struct SQLState2201S {
	SQLState
}

fn sqlstate_2201s(msg string) IError {
	return SQLState2201S{
		code: sqlstate_to_int('2201S')
		msg:  'invalid XQuery regular expression: ${msg}'
	}
}

// SQLState2201T is SQLSTATE 2201T, invalid XQuery option flag. The FLAG of a
// regex function (such as OCCURRENCES_REGEX) has a character that is not one
// of "s", "m", "i", "x" and "q".
pub struct SQLState2201T {
	SQLState
}

fn sqlstate_2201t(msg string) IError {
	return SQLState2201T{
		code: sqlstate_to_int('2201T')
		msg:  'invalid XQuery option flag: ${msg}'
	}
}

// SQLState2201U is SQLSTATE 2201U. TRANSLATE_REGEX found an empty match to
// replace, or its pattern matches an empty string.
pub struct SQLState2201U {
	SQLState
}

fn sqlstate_2201u() IError {
	return SQLState2201U{
		code: sqlstate_to_int('2201U')
		msg:  'attempt to replace a zero-length string'
	}
}

// SQLState2201V is SQLSTATE 2201V, invalid XQuery replacement string. The
// replacement of TRANSLATE_REGEX has a "\" that is not before "\" or "$", or
// a "$" that is not before a digit.
pub struct SQLState2201V {
	SQLState
}

fn sqlstate_2201v(msg string) IError {
	return SQLState2201V{
		code: sqlstate_to_int('2201V')
		msg:  'invalid XQuery replacement string: ${msg}'
	}
}

// SQLState2201W is SQLSTATE 2201W, invalid row count in fetch first clause.
pub struct SQLState2201W {
	SQLState
}

fn sqlstate_2201w() IError {
	return SQLState2201W{
		code: sqlstate_to_int('2201W')
		msg:  'invalid row count in fetch first clause'
	}
}

// SQLState2201X is SQLSTATE 2201X, invalid row count in result offset clause.
pub struct SQLState2201X {
	SQLState
}

fn sqlstate_2201x() IError {
	return SQLState2201X{
		code: sqlstate_to_int('2201X')
		msg:  'invalid row count in result offset clause'
	}
}

// SQLState22023 is SQLSTATE 22023, invalid parameter value. An argument of a
// function is not one that it accepts, such as CHR of a number that is not a
// Unicode code point.
pub struct SQLState22023 {
	SQLState
}

fn sqlstate_22023(msg string) IError {
	return SQLState22023{
		code: sqlstate_to_int('22023')
		msg:  'invalid parameter value: ${msg}'
	}
}

// SQLState22025 is SQLSTATE 22025, invalid escape sequence: in a LIKE pattern,
// the character after the escape character is not "%", "_" or the escape
// character.
pub struct SQLState22025 {
	SQLState
}

fn sqlstate_22025() IError {
	return SQLState22025{
		code: sqlstate_to_int('22025')
		msg:  'invalid escape sequence'
	}
}

// SQLState22027 is SQLSTATE 22027, trim error.
pub struct SQLState22027 {
	SQLState
}

fn sqlstate_22027() IError {
	return SQLState22027{
		code: sqlstate_to_int('22027')
		msg:  'trim error'
	}
}

// SQLState22029 is SQLSTATE 22029, non-character in character string.
pub struct SQLState22029 {
	SQLState
}

fn sqlstate_22029() IError {
	return SQLState22029{
		code: sqlstate_to_int('22029')
		msg:  'non-character in character string'
	}
}

// SQLState2202V is SQLSTATE 2202V, non-boolean SQL/JSON item.
pub struct SQLState2202V {
	SQLState
}

fn sqlstate_2202v() IError {
	return SQLState2202V{
		code: sqlstate_to_int('2202V')
		msg:  'non-boolean SQL/JSON item'
	}
}

// SQLState2202W is SQLSTATE 2202W, non-date SQL/JSON item.
pub struct SQLState2202W {
	SQLState
}

fn sqlstate_2202w() IError {
	return SQLState2202W{
		code: sqlstate_to_int('2202W')
		msg:  'non-date SQL/JSON item'
	}
}

// SQLState2202X is SQLSTATE 2202X, non-string SQL/JSON item.
pub struct SQLState2202X {
	SQLState
}

fn sqlstate_2202x() IError {
	return SQLState2202X{
		code: sqlstate_to_int('2202X')
		msg:  'non-string SQL/JSON item'
	}
}

// SQLState2202Y is SQLSTATE 2202Y, non-time SQL/JSON item.
pub struct SQLState2202Y {
	SQLState
}

fn sqlstate_2202y() IError {
	return SQLState2202Y{
		code: sqlstate_to_int('2202Y')
		msg:  'non-time SQL/JSON item'
	}
}

// SQLState2202Z is SQLSTATE 2202Z, non-timestamp SQL/JSON item.
pub struct SQLState2202Z {
	SQLState
}

fn sqlstate_2202z() IError {
	return SQLState2202Z{
		code: sqlstate_to_int('2202Z')
		msg:  'non-timestamp SQL/JSON item'
	}
}

// SQLState22030 is SQLSTATE 22030, duplicate JSON object key value. It is the
// error of a JSON_OBJECT or JSON_OBJECTAGG that has WITH UNIQUE KEYS.
pub struct SQLState22030 {
	SQLState
}

fn sqlstate_22030(key string) IError {
	return SQLState22030{
		code: sqlstate_to_int('22030')
		msg:  'duplicate JSON object key value: ${key}'
	}
}

// SQLState22031 is SQLSTATE 22031, invalid argument for SQL/JSON datetime function.
pub struct SQLState22031 {
	SQLState
}

fn sqlstate_22031() IError {
	return SQLState22031{
		code: sqlstate_to_int('22031')
		msg:  'invalid argument for SQL/JSON datetime function'
	}
}

// SQLState22032 is SQLSTATE 22032, invalid JSON text.
pub struct SQLState22032 {
	SQLState
}

fn sqlstate_22032(msg string) IError {
	return SQLState22032{
		code: sqlstate_to_int('22032')
		msg:  'invalid JSON text: ${msg}'
	}
}

// SQLState22033 is SQLSTATE 22033, invalid SQL/JSON subscript.
pub struct SQLState22033 {
	SQLState
}

fn sqlstate_22033() IError {
	return SQLState22033{
		code: sqlstate_to_int('22033')
		msg:  'invalid SQL/JSON subscript'
	}
}

// SQLState22034 is SQLSTATE 22034, more than one SQL/JSON item.
pub struct SQLState22034 {
	SQLState
}

fn sqlstate_22034() IError {
	return SQLState22034{
		code: sqlstate_to_int('22034')
		msg:  'more than one SQL/JSON item'
	}
}

// SQLState22035 is SQLSTATE 22035, no SQL/JSON item.
pub struct SQLState22035 {
	SQLState
}

fn sqlstate_22035() IError {
	return SQLState22035{
		code: sqlstate_to_int('22035')
		msg:  'no SQL/JSON item'
	}
}

// SQLState22036 is SQLSTATE 22036, non-numeric SQL/JSON item.
pub struct SQLState22036 {
	SQLState
}

fn sqlstate_22036() IError {
	return SQLState22036{
		code: sqlstate_to_int('22036')
		msg:  'non-numeric SQL/JSON item'
	}
}

// SQLState22037 is SQLSTATE 22037, non-unique keys in a JSON object. It is the
// error of JSON text with WITH UNIQUE KEYS.
pub struct SQLState22037 {
	SQLState
}

fn sqlstate_22037(key string) IError {
	return SQLState22037{
		code: sqlstate_to_int('22037')
		msg:  'non-unique keys in a JSON object: ${key}'
	}
}

// SQLState22038 is SQLSTATE 22038, singleton SQL/JSON item required.
pub struct SQLState22038 {
	SQLState
}

fn sqlstate_22038() IError {
	return SQLState22038{
		code: sqlstate_to_int('22038')
		msg:  'singleton SQL/JSON item required'
	}
}

// SQLState22039 is SQLSTATE 22039, SQL/JSON array not found.
pub struct SQLState22039 {
	SQLState
}

fn sqlstate_22039() IError {
	return SQLState22039{
		code: sqlstate_to_int('22039')
		msg:  'SQL/JSON array not found'
	}
}

// SQLState2203A is SQLSTATE 2203A, SQL/JSON member not found.
pub struct SQLState2203A {
	SQLState
}

fn sqlstate_2203a() IError {
	return SQLState2203A{
		code: sqlstate_to_int('2203A')
		msg:  'SQL/JSON member not found'
	}
}

// SQLState2203B is SQLSTATE 2203B, SQL/JSON number not found.
pub struct SQLState2203B {
	SQLState
}

fn sqlstate_2203b() IError {
	return SQLState2203B{
		code: sqlstate_to_int('2203B')
		msg:  'SQL/JSON number not found'
	}
}

// SQLState2203C is SQLSTATE 2203C, SQL/JSON object not found.
pub struct SQLState2203C {
	SQLState
}

fn sqlstate_2203c() IError {
	return SQLState2203C{
		code: sqlstate_to_int('2203C')
		msg:  'SQL/JSON object not found'
	}
}

// SQLState2203F is SQLSTATE 2203F, SQL/JSON scalar required.
pub struct SQLState2203F {
	SQLState
}

fn sqlstate_2203f() IError {
	return SQLState2203F{
		code: sqlstate_to_int('2203F')
		msg:  'SQL/JSON scalar required'
	}
}

// SQLState2203G is SQLSTATE 2203G, SQL/JSON item cannot be cast to target type.
pub struct SQLState2203G {
	SQLState
}

fn sqlstate_2203g() IError {
	return SQLState2203G{
		code: sqlstate_to_int('2203G')
		msg:  'SQL/JSON item cannot be cast to target type'
	}
}

// SQLState23001 is SQLSTATE 23001, restrict violation.
pub struct SQLState23001 {
	SQLState
	constraint Identifier
	table      Identifier
}

fn sqlstate_23001(msg string, constraint Identifier, table Identifier) IError {
	return SQLState23001{
		code:       sqlstate_to_int('23001')
		msg:        'restrict violation: ${msg}'
		constraint: constraint
		table:      table
	}
}

// SQLState23502 is SQLSTATE 23502, violates non-null constraint.
pub struct SQLState23502 {
	SQLState
	constraint Identifier
	table      Identifier
}

fn sqlstate_23502(t Table, column_name string) IError {
	return SQLState23502{
		code:       sqlstate_to_int('23502')
		msg:        'violates non-null constraint: column ${column_name}'
		constraint: t.constraint_identifier(t.not_null_names[column_name])
		table:      t.name
	}
}

// SQLState23503 is SQLSTATE 23503, violates foreign key constraint.
pub struct SQLState23503 {
	SQLState
	constraint Identifier
	table      Identifier
}

fn sqlstate_23503(msg string, constraint Identifier, table Identifier) IError {
	return SQLState23503{
		code:       sqlstate_to_int('23503')
		msg:        'violates foreign key constraint: ${msg}'
		constraint: constraint
		table:      table
	}
}

// SQLState23505 is SQLSTATE 23505, violates unique constraint.
pub struct SQLState23505 {
	SQLState
	constraint Identifier
	table      Identifier
}

fn sqlstate_23505(msg string, constraint Identifier, table Identifier) IError {
	return SQLState23505{
		code:       sqlstate_to_int('23505')
		msg:        'violates unique constraint: ${msg}'
		constraint: constraint
		table:      table
	}
}

// SQLState23514 is SQLSTATE 23514, violates check constraint.
pub struct SQLState23514 {
	SQLState
	constraint Identifier
	table      Identifier
}

fn sqlstate_23514(msg string, constraint Identifier, table Identifier) IError {
	return SQLState23514{
		code:       sqlstate_to_int('23514')
		msg:        'violates check constraint: ${msg}'
		constraint: constraint
		table:      table
	}
}

// SQLState2BP01 is SQLSTATE 2BP01, dependent objects still exist.
pub struct SQLState2BP01 {
	SQLState
pub:
	object_name string
}

fn sqlstate_2bp01(object_name string) IError {
	return SQLState2BP01{
		code:        sqlstate_to_int('2BP01')
		msg:         'dependent objects still exist on ${object_name}'
		object_name: object_name
	}
}

// SQLState3B001 is SQLSTATE 3B001, savepoint exception: invalid specification.
pub struct SQLState3B001 {
	SQLState
}

fn sqlstate_3b001(name string) IError {
	return SQLState3B001{
		code: sqlstate_to_int('3B001')
		msg:  'savepoint exception: invalid specification: ${name}'
	}
}

// SQLState3D000 is SQLSTATE 3D000, catalog name is invalid.
pub struct SQLState3D000 {
	SQLState
pub:
	catalog_name string
}

fn sqlstate_3d000(catalog_name string) IError {
	return SQLState3D000{
		code:         sqlstate_to_int('3D000')
		msg:          'invalid catalog name: ${catalog_name}'
		catalog_name: catalog_name
	}
}

// SQLState3F000 is SQLSTATE 3F000, schema name is invalid.
pub struct SQLState3F000 {
	SQLState
pub:
	schema_name string
}

fn sqlstate_3f000(schema_name string) IError {
	return SQLState3F000{
		code:        sqlstate_to_int('3F000')
		msg:         'invalid schema name: ${schema_name}'
		schema_name: schema_name
	}
}

// SQLState42601 is SQLSTATE 42601, syntax error. table is the table that caused
// it (see condition_table).
pub struct SQLState42601 {
	SQLState
	table Identifier
}

fn sqlstate_42601(message string) IError {
	return SQLState42601{
		code: sqlstate_to_int('42601')
		msg:  'syntax error: ${message}'
	}
}

// sqlstate_42601_table returns a syntax error in the definition of a table, for
// example a column that the definition defines more than once (see
// condition_table).
fn sqlstate_42601_table(message string, table Identifier) IError {
	return SQLState42601{
		code:  sqlstate_to_int('42601')
		msg:   'syntax error: ${message}'
		table: Identifier{
			catalog_name: table.catalog_name
			schema_name:  table.schema_name
			entity_name:  table.entity_name
		}
	}
}

// SQLState42P03 is SQLSTATE 42P03, duplicate cursor: a cursor with the name
// already exists.
pub struct SQLState42P03 {
	SQLState
pub:
	cursor_name string
}

fn sqlstate_42p03(cursor_name string) IError {
	return SQLState42P03{
		code:        sqlstate_to_int('42P03')
		msg:         'duplicate cursor: ${cursor_name}'
		cursor_name: cursor_name
	}
}

// SQLState42702 is SQLSTATE 42702, ambiguous column.
pub struct SQLState42702 {
	SQLState
pub:
	column_name string
}

fn sqlstate_42702(column_name string) IError {
	return SQLState42702{
		code:        sqlstate_to_int('42702')
		msg:         'ambiguous column: ${column_name}'
		column_name: column_name
	}
}

// SQLState42703 is SQLSTATE 42703, column does not exist. table is the table
// (if it is a table in a schema) that does not have the column, with the column
// as its sub_entity_name (see condition_table).
pub struct SQLState42703 {
	SQLState
	table Identifier
pub:
	column_name string
}

fn sqlstate_42703(table Identifier, column_name string) IError {
	return SQLState42703{
		code:        sqlstate_to_int('42703')
		msg:         'no such column: ${column_name}'
		table:       column_of(table, column_name)
		column_name: column_name
	}
}

// sqlstate_42703_reference returns the error for a column reference that is
// not a column of a table in scope. name is the resolved column reference.
// table is the table that qualifies it, if there is one.
fn sqlstate_42703_reference(name string, table Identifier, column_name string) IError {
	return SQLState42703{
		code:        sqlstate_to_int('42703')
		msg:         'no such column: ${name}'
		table:       column_of(table, column_name)
		column_name: column_name
	}
}

// column_of returns the column of a table, for condition_table. If the table is
// not a table in a schema (such as a derived table), the result does not have
// the table.
//
// The names are copies, because the condition lives longer than the table of
// the caller (https://github.com/vlang/v/issues/32453).
fn column_of(table Identifier, column_name string) Identifier {
	if table.schema_name == '' || table.custom_id != '' {
		return Identifier{
			sub_entity_name: column_name
		}
	}

	return Identifier{
		catalog_name:    table.catalog_name
		schema_name:     table.schema_name
		entity_name:     table.entity_name
		sub_entity_name: column_name
	}
}

// SQLState42704 is SQLSTATE 42704, no such object, such as a constraint.
pub struct SQLState42704 {
	SQLState
pub:
	// entity_type is 'constraint' or 'index'.
	entity_type string
	// entity_name is the name of the object.
	entity_name string
}

fn sqlstate_42704(entity_type string, entity_name string) IError {
	return SQLState42704{
		code:        sqlstate_to_int('42704')
		msg:         'no such ${entity_type}: ${entity_name}'
		entity_type: entity_type
		entity_name: entity_name
	}
}

// SQLState42710 is SQLSTATE 42710, duplicate object, such as a constraint.
pub struct SQLState42710 {
	SQLState
pub:
	// entity_type is 'constraint'
	entity_type string
	// entity_name is the name of the object
	entity_name string
}

fn sqlstate_42710(entity_type string, entity_name string) IError {
	return SQLState42710{
		code:        sqlstate_to_int('42710')
		msg:         'duplicate ${entity_type}: ${entity_name}'
		entity_type: entity_type
		entity_name: entity_name
	}
}

// SQLState42803 is SQLSTATE 42803, grouping error.
pub struct SQLState42803 {
	SQLState
pub:
	column_name string
}

fn sqlstate_42803(column_name string) IError {
	return SQLState42803{
		code:        sqlstate_to_int('42803')
		msg:         'column ${column_name} must be in the GROUP BY clause or used in an aggregate function'
		column_name: column_name
	}
}

// SQLState42804 is SQLSTATE 42804, data type mismatch.
pub struct SQLState42804 {
	SQLState
	expected string
	actual   string
}

fn sqlstate_42804(msg string, expected string, actual string) IError {
	return SQLState42804{
		code:     sqlstate_to_int('42804')
		msg:      'data type mismatch ${msg}: expected ${expected} but got ${actual}'
		expected: expected
		actual:   actual
	}
}

// SQLState42830 is SQLSTATE 42830, invalid foreign key.
pub struct SQLState42830 {
	SQLState
}

fn sqlstate_42830(msg string) IError {
	return SQLState42830{
		code: sqlstate_to_int('42830')
		msg:  'invalid foreign key: ${msg}'
	}
}

// SQLState42846 is SQLSTATE 42846, cannot coerce.
pub struct SQLState42846 {
	SQLState
	from Type
	to   Type
}

fn sqlstate_42846(from Type, to Type) IError {
	return SQLState42846{
		code: sqlstate_to_int('42846')
		msg:  'cannot coerce ${from} to ${to}'
		from: from
		to:   to
	}
}

// SQLState428C9 is SQLSTATE 428C9, generated always. An INSERT or UPDATE can
// set a generated column, or an identity column that is GENERATED ALWAYS, only
// to DEFAULT.
pub struct SQLState428C9 {
	SQLState
pub:
	column_name string
}

fn sqlstate_428c9(column_name string) IError {
	return SQLState428C9{
		code:        sqlstate_to_int('428C9')
		msg:         'cannot assign a value other than DEFAULT to column ${column_name}, which is GENERATED ALWAYS'
		column_name: column_name
	}
}

// SQLState42P01 is SQLSTATE 42P01, no such table.
pub struct SQLState42P01 {
	SQLState
	// table is the table that does not exist, or empty for a different type of
	// object (see condition_table).
	table Identifier
pub:
	// entity_type is 'table' or 'sequence'
	entity_type string
	// entity_name is the name of the table or sequence.
	entity_name string
}

fn sqlstate_42p01(entity_type string, entity_name string) IError {
	return SQLState42P01{
		code:        sqlstate_to_int('42P01')
		msg:         'no such ${entity_type}: ${entity_name}'
		entity_type: entity_type
		entity_name: entity_name
	}
}

// sqlstate_42p01_table returns no such table, for the table name (see
// condition_table).
fn sqlstate_42p01_table(name Identifier) IError {
	return SQLState42P01{
		code:        sqlstate_to_int('42P01')
		msg:         'no such table: ${name}'
		entity_type: 'table'
		entity_name: name.str()
		table:       Identifier{
			catalog_name: name.catalog_name
			schema_name:  name.schema_name
			entity_name:  name.entity_name
		}
	}
}

// SQLState42P06 is SQLSTATE 42P06, duplicate schema.
pub struct SQLState42P06 {
	SQLState
pub:
	schema_name string
}

fn sqlstate_42p06(schema_name string) IError {
	return SQLState42P06{
		code:        sqlstate_to_int('42P06')
		msg:         'duplicate schema: ${schema_name}'
		schema_name: schema_name
	}
}

// SQLState42P07 is SQLSTATE 42P07, duplicate table or sequence.
pub struct SQLState42P07 {
	SQLState
	// table is the table that already exists, or empty for another type of
	// object (see condition_table).
	table Identifier
pub:
	// entity_type is 'table' or 'sequence'
	entity_type string
	// entity_name is the name of the table or sequence.
	entity_name string
}

fn sqlstate_42p07(entity_type string, entity_name string) IError {
	return SQLState42P07{
		code:        sqlstate_to_int('42P07')
		msg:         'duplicate ${entity_type}: ${entity_name}'
		entity_type: entity_type
		entity_name: entity_name
	}
}

// sqlstate_42p07_table returns a duplicate table, for the table name (see
// condition_table).
fn sqlstate_42p07_table(name Identifier) IError {
	return SQLState42P07{
		code:        sqlstate_to_int('42P07')
		msg:         'duplicate table: ${name}'
		entity_type: 'table'
		entity_name: name.str()
		table:       Identifier{
			catalog_name: name.catalog_name
			schema_name:  name.schema_name
			entity_name:  name.entity_name
		}
	}
}

// SQLState42P10 is SQLSTATE 42P10, invalid column reference.
pub struct SQLState42P10 {
	SQLState
pub:
	column_name string
}

fn sqlstate_42p10(column_name string) IError {
	return SQLState42P10{
		code:        sqlstate_to_int('42P10')
		msg:         'column ${column_name} must be in the select list to be used in ORDER BY with SELECT DISTINCT'
		column_name: column_name
	}
}

// SQLState42723 is SQLSTATE 42723, a function with the same name and argument
// types already exists.
pub struct SQLState42723 {
	SQLState
}

fn sqlstate_42723(msg string) IError {
	return SQLState42723{
		code: sqlstate_to_int('42723')
		msg:  'duplicate function: ${msg}'
	}
}

// SQLState42883 is SQLSTATE 42883, no such function or operator (since
// operators are functions).
pub struct SQLState42883 {
	SQLState
}

fn sqlstate_42883(msg string) IError {
	return SQLState42883{
		code: sqlstate_to_int('42883')
		msg:  msg
	}
}

// SQLState42P02 is SQLSTATE 42P02, undefined parameter.
pub struct SQLState42P02 {
	SQLState
pub:
	parameter_name string
}

fn sqlstate_42p02(parameter_name string) IError {
	return SQLState42P02{
		code:           sqlstate_to_int('42P02')
		msg:            'parameter does not exist: ${parameter_name}'
		parameter_name: parameter_name
	}
}

// SQLState07006 is SQLSTATE 07006, restricted data type attribute violation.
// vsql cannot cast the value of a dynamic parameter to the data type of the
// dynamic parameter.
//
// ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 6.c.ii.2.A
pub struct SQLState07006 {
	SQLState
}

fn sqlstate_07006(from Type, to Type) IError {
	return SQLState07006{
		code: sqlstate_to_int('07006')
		msg:  'restricted data type attribute violation: cannot cast ${from} to ${to}'
	}
}

// SQLState08001 is SQLSTATE 08001, sql-client unable to establish
// sql-connection.
pub struct SQLState08001 {
	SQLState
}

fn sqlstate_08001(msg string) IError {
	return SQLState08001{
		code: sqlstate_to_int('08001')
		msg:  'sql-client unable to establish sql-connection: ${msg}'
	}
}

// SQLState08002 is SQLSTATE 08002, connection name in use.
pub struct SQLState08002 {
	SQLState
}

fn sqlstate_08002(msg string) IError {
	return SQLState08002{
		code: sqlstate_to_int('08002')
		msg:  'connection name in use: ${msg}'
	}
}

// SQLState08003 is SQLSTATE 08003, connection does not exist.
pub struct SQLState08003 {
	SQLState
}

fn sqlstate_08003(msg string) IError {
	return SQLState08003{
		code: sqlstate_to_int('08003')
		msg:  'connection does not exist: ${msg}'
	}
}

// SQLState2C000 is SQLSTATE 2C000, invalid character set name: a SET NAMES or a
// <character set specification> (such as in a data type) is not a character set
// that vsql supports.
pub struct SQLState2C000 {
	SQLState
}

fn sqlstate_2c000(name string) IError {
	return SQLState2C000{
		code: sqlstate_to_int('2C000')
		msg:  'invalid character set name: ${name}'
	}
}

// SQLState2H000 is SQLSTATE 2H000, invalid collation name: the value of a SET
// COLLATION is not the name of a collation.
pub struct SQLState2H000 {
	SQLState
}

fn sqlstate_2h000(name string) IError {
	return SQLState2H000{
		code: sqlstate_to_int('2H000')
		msg:  'invalid collation name: ${name}'.trim_right(' ')
	}
}

// SQLState28000 is SQLSTATE 28000, invalid authorization specification.
pub struct SQLState28000 {
	SQLState
}

fn sqlstate_28000(msg string) IError {
	return SQLState28000{
		code: sqlstate_to_int('28000')
		msg:  'invalid authorization specification: ${msg}'
	}
}

// SQLState2E000 is SQLSTATE 2E000, invalid connection name.
pub struct SQLState2E000 {
	SQLState
}

fn sqlstate_2e000(msg string) IError {
	return SQLState2E000{
		code: sqlstate_to_int('2E000')
		msg:  'invalid connection name: ${msg}'
	}
}

// SQLState01012 is SQLSTATE 01012, invalid number of conditions (a warning).
pub struct SQLState01012 {
	SQLState
}

fn sqlstate_01012() IError {
	return SQLState01012{
		code: sqlstate_to_int('01012')
		msg:  'invalid number of conditions'
	}
}

// SQLState35000 is SQLSTATE 35000, invalid condition number.
pub struct SQLState35000 {
	SQLState
}

fn sqlstate_35000() IError {
	return SQLState35000{
		code: sqlstate_to_int('35000')
		msg:  'invalid condition number'
	}
}

// SQLState25001 is SQLSTATE 25001, invalid transaction state: active sql
// transaction.
pub struct SQLState25001 {
	SQLState
}

fn sqlstate_25001() IError {
	return SQLState25001{
		code: sqlstate_to_int('25001')
		msg:  'invalid transaction state: active sql transaction'
	}
}

// SQLState25002 is SQLSTATE 25002, invalid transaction state: branch
// transaction already active.
pub struct SQLState25002 {
	SQLState
}

fn sqlstate_25002() IError {
	return SQLState25002{
		code: sqlstate_to_int('25002')
		msg:  'invalid transaction state: branch transaction already active'
	}
}

// SQLState25003 is SQLSTATE 25003, invalid transaction state: inappropriate
// access mode for branch transaction.
pub struct SQLState25003 {
	SQLState
}

fn sqlstate_25003() IError {
	return SQLState25003{
		code: sqlstate_to_int('25003')
		msg:  'invalid transaction state: inappropriate access mode for branch transaction'
	}
}

// SQLState25004 is SQLSTATE 25004, invalid transaction state: inappropriate
// isolation level for branch transaction.
pub struct SQLState25004 {
	SQLState
}

fn sqlstate_25004() IError {
	return SQLState25004{
		code: sqlstate_to_int('25004')
		msg:  'invalid transaction state: inappropriate isolation level for branch transaction'
	}
}

// SQLState25005 is SQLSTATE 25005, invalid transaction state: no active sql
// transaction for branch transaction.
pub struct SQLState25005 {
	SQLState
}

fn sqlstate_25005() IError {
	return SQLState25005{
		code: sqlstate_to_int('25005')
		msg:  'invalid transaction state: no active sql transaction for branch transaction'
	}
}

// SQLState25006 is SQLSTATE 25006, read-only sql transaction.
pub struct SQLState25006 {
	SQLState
}

fn sqlstate_25006(msg string) IError {
	return SQLState25006{
		code: sqlstate_to_int('25006')
		msg:  'read-only sql transaction: ${msg}'
	}
}

// SQLState25008 is SQLSTATE 25008, held cursor requires same isolation level.
pub struct SQLState25008 {
	SQLState
}

fn sqlstate_25008() IError {
	return SQLState25008{
		code: sqlstate_to_int('25008')
		msg:  'invalid transaction state: held cursor requires same isolation level'
	}
}

// SQLState27000 is SQLSTATE 27000, triggered data change violation. A
// referential action deletes a row that the same statement changed. Or, it
// changes a column that the statement changed, to a different value.
pub struct SQLState27000 {
	SQLState
}

fn sqlstate_27000(msg string) IError {
	return SQLState27000{
		code: sqlstate_to_int('27000')
		msg:  'triggered data change violation: ${msg}'
	}
}

// SQLState0B000 is SQLSTATE 0B000, invalid transaction initiation.
pub struct SQLState0B000 {
	SQLState
}

fn sqlstate_0b000(msg string) IError {
	return SQLState0B000{
		code: sqlstate_to_int('0B000')
		msg:  'invalid transaction initiation: ${msg}'
	}
}

// SQLState40001 is SQLSTATE 40001, serialization failure.
pub struct SQLState40001 {
	SQLState
}

fn sqlstate_40001(message string) IError {
	return SQLState40001{
		code: sqlstate_to_int('40001')
		msg:  'serialization failure: ${message}'
	}
}

// SQLState40002 is SQLSTATE 40002, transaction rollback: integrity constraint
// violation.
pub struct SQLState40002 {
	SQLState
	constraint Identifier
	table      Identifier
}

fn sqlstate_40002(message string, constraint Identifier, table Identifier) IError {
	return SQLState40002{
		code:       sqlstate_to_int('40002')
		msg:        'integrity constraint violation: ${message}'
		constraint: constraint
		table:      table
	}
}

// SQLState40V01 is SQLSTATE 40V01, transaction rollback: an error other than a
// constraint that is not satisfied prevented a COMMIT. The subclass is
// implementation-defined, and the standard does not reserve a subclass that
// starts with V.
pub struct SQLState40V01 {
	SQLState
}

fn sqlstate_40v01(message string) IError {
	return SQLState40V01{
		code: sqlstate_to_int('40V01')
		msg:  'transaction rollback: ${message}'
	}
}

// SQLState0A000 is SQLSTATE 0A000, feature not supported, such as a file that
// needs a different version of vsql to be opened.
pub struct SQLState0A000 {
	SQLState
}

fn sqlstate_0a000(msg string) IError {
	return SQLState0A000{
		code: sqlstate_to_int('0A000')
		msg:  msg
	}
}

// SQLState42501 is SQLSTATE 42501, insufficient privilege, such as a change to
// the INFORMATION_SCHEMA.
pub struct SQLState42501 {
	SQLState
}

fn sqlstate_42501(msg string) IError {
	return SQLState42501{
		code: sqlstate_to_int('42501')
		msg:  'insufficient privilege: ${msg}'
	}
}

// SQLState42P04 is SQLSTATE 42P04, duplicate catalog.
pub struct SQLState42P04 {
	SQLState
pub:
	catalog_name string
}

fn sqlstate_42p04(catalog_name string) IError {
	return SQLState42P04{
		code:         sqlstate_to_int('42P04')
		msg:          'duplicate catalog: ${catalog_name}'
		catalog_name: catalog_name
	}
}

// SQLState42602 is SQLSTATE 42602, invalid name, such as an identifier given to
// the API that vsql cannot parse.
pub struct SQLState42602 {
	SQLState
}

fn sqlstate_42602(msg string) IError {
	return SQLState42602{
		code: sqlstate_to_int('42602')
		msg:  msg
	}
}

// SQLState55000 is SQLSTATE 55000, object not in prerequisite state: CURRVAL or
// LASTVAL was called before this session took a value from the sequence.
pub struct SQLState55000 {
	SQLState
}

fn sqlstate_55000(msg string) IError {
	return SQLState55000{
		code: sqlstate_to_int('55000')
		msg:  msg
	}
}

// SQLState55P03 is SQLSTATE 55P03, lock not available: CREATE INDEX waited too
// long for other transactions to finish.
pub struct SQLState55P03 {
	SQLState
}

fn sqlstate_55p03(msg string) IError {
	return SQLState55P03{
		code: sqlstate_to_int('55P03')
		msg:  msg
	}
}

// SQLState44000 is SQLSTATE 44000, with check option violation. A view has
// CHECK OPTION, and it does not show a row that a statement inserted or changed
// through it. table is the view.
pub struct SQLState44000 {
	SQLState
pub:
	table Identifier
}

fn sqlstate_44000(view Identifier) IError {
	return SQLState44000{
		code:  sqlstate_to_int('44000')
		msg:   'with check option violation: ${view}'
		table: view
	}
}

// SQLState45000 is SQLSTATE 45000, unhandled user-defined exception. ERROR
// (V414-01) raises it.
pub struct SQLState45000 {
	SQLState
}

fn sqlstate_45000(msg string) IError {
	return SQLState45000{
		code: sqlstate_to_int('45000')
		msg:  msg
	}
}

// SQLState54000 is SQLSTATE 54000, program limit exceeded, such as a key that
// does not fit in a page.
pub struct SQLState54000 {
	SQLState
}

fn sqlstate_54000(msg string) IError {
	return SQLState54000{
		code: sqlstate_to_int('54000')
		msg:  msg
	}
}

// SQLState57014 is SQLSTATE 57014, query canceled: Connection.cancel stopped
// the statement.
pub struct SQLState57014 {
	SQLState
}

fn sqlstate_57014() IError {
	return SQLState57014{
		code: sqlstate_to_int('57014')
		msg:  'query canceled'
	}
}

// SQLState58030 is SQLSTATE 58030, io error: vsql could not read, write or lock
// a file.
pub struct SQLState58030 {
	SQLState
}

fn sqlstate_58030(msg string) IError {
	return SQLState58030{
		code: sqlstate_to_int('58030')
		msg:  msg
	}
}

// SQLState58P01 is SQLSTATE 58P01, undefined file: a file function (such as
// READ_FILE) used a path that does not exist, or that the connection cannot
// use (see ConnectionOptions.files).
pub struct SQLState58P01 {
	SQLState
}

fn sqlstate_58p01(name string) IError {
	return SQLState58P01{
		code: sqlstate_to_int('58P01')
		msg:  'file does not exist: ${name}'
	}
}

// io_error returns err as a 58030 io error, unless it already has a SQLSTATE.
// Errors from the os module have no SQLSTATE (some have an errno as their
// code).
fn io_error(err IError) IError {
	if err.code() >= sqlstate_to_int('01000') {
		return move_error(err)
	}

	// V never frees an error (https://github.com/vlang/v/issues/33843).
	message := err.msg()
	e := sqlstate_58030(message)
	unsafe { free_error(err) }
	return e
}

// SQLStateXX000 is SQLSTATE XX000, internal error: something that cannot
// happen, unless there is a bug in vsql.
pub struct SQLStateXX000 {
	SQLState
}

fn sqlstate_xx000(msg string) IError {
	return SQLStateXX000{
		code: sqlstate_to_int('XX000')
		msg:  msg
	}
}

// SQLStateXX001 is SQLSTATE XX001, data corrupted: a file is not a vsql
// database, or its contents are not valid.
pub struct SQLStateXX001 {
	SQLState
}

fn sqlstate_xx001(msg string) IError {
	return SQLStateXX001{
		code: sqlstate_to_int('XX001')
		msg:  msg
	}
}

// free_error frees an error that only vsql has: its message and the error. All
// errors of vsql start with SQLState, which starts with the message (the errors
// of error() and error_with_code() also do this). It frees only those errors,
// which are always on the heap, and not (for example) none.
//
// It is public, because V never frees an error
// (https://github.com/vlang/v/issues/33843). Thus, a program that is built
// with -autofree can free the error of a statement with it.
@[unsafe]
pub fn free_error(err IError) {
	$if autofree {
		object := unsafe { (&C.IError(&err))._object }
		if isnil(object) {
			return
		}
		if !is_vsql_error(err) {
			return
		}
		free_error_fields(err)
		unsafe {
			mut state := &SQLState(object)
			state.msg.free()
			free(object)
		}
	}
}

// is_vsql_error is true for the errors that free_error can free: the errors of
// vsql (SQLState) and of error() and error_with_code() (MessageError).
fn is_vsql_error(err IError) bool {
	name := err.type_name()
	return name.starts_with('SQLState') || name == 'MessageError'
}

// is_error_message is true if msg is the message of err itself, not a copy.
fn is_error_message(err IError, msg string) bool {
	object := unsafe { (&C.IError(&err))._object }
	return !isnil(object) && is_vsql_error(err)
		&& unsafe { (&SQLState(object)).msg.str == msg.str }
}

// owned_sqlstate_42601 is sqlstate_42601 for a manualfree function. It frees
// message, which is only for this call.
fn owned_sqlstate_42601(message string) IError {
	e := sqlstate_42601(message)
	unsafe { free_unfreed_string(message) }
	return e
}

// move_error returns a copy of err and frees err. A function that returns its
// IError parameter must use it. -autofree returns a copy of the parameter, and
// the caller does not free the parameter.
fn move_error(err IError) IError {
	e := copy_error(err)
	unsafe { free_error(err) }
	return e
}

// copy_error is a copy of err that vsql can keep after it frees err, for
// example a warning. With -autofree, when vsql puts err in an array, V makes a
// deep copy (field by field, vlang/v#33065). pop() moves the copy out of the
// array (one[0] copies it again, vlang/v#33010), and vsql frees only the array.
// (own_copy takes the address of err. That puts err in a box on the heap, and V
// never frees the box.)
fn copy_error(err IError) IError {
	$if autofree {
		mut one := [err]
		defer {
			unsafe { C.array__free(&one) }
		}
		return one.pop()
	} $else {
		return err
	}
}

// drop_error frees an error that vsql ignores (see free_error).
fn drop_error(err IError) {
	unsafe { free_error(err) }
}

// ignored frees an error that vsql ignores, and returns the value to use
// instead. value must not have memory on the heap.
fn ignored[T](err IError, value T) T {
	drop_error(err)
	return value
}

// no_value frees an error that vsql ignores, and returns none.
fn no_value[T](err IError) ?T {
	drop_error(err)
	return none
}
