module vsql

import math
import io
import os
import regex
import runtime
import strings
import time

struct SQLTest {
	setup       []string
	file_name   string
	line_number int
	// stmts are the statements and directives of the test, in order. A
	// statement from an include directive starts with "include ". It runs
	// like the setup: the test does not check its output, and it must not
	// fail.
	stmts      []string
	expected   string
	show_types bool
	show_flags bool
	// extensions are the vsql extensions (such as "V001-01") that the test
	// uses (see the "extensions" directive).
	extensions []string
	// page_size is the page size of the databases of the test, from its
	// "page_size" directive. If it is 0, the test uses the page size of
	// sql_test_options.
	page_size int
	// postgresql is true if the test registers the functions and tables for
	// PostgreSQL clients (see the "postgresql" directive).
	postgresql bool
	// files are the "fs" directives of the test, such as
	// "fs read_write data/:/data".
	files []string
}

fn get_test_filter() (string, int) {
	env_test := $env('TEST')
	parts := env_test.split(':')

	if parts.len == 1 {
		return parts[0], 0
	}

	return parts[0], parts[1].int()
}

// get_tests reads all of the SQL tests. vsql keeps the tests until the process
// ends.
fn get_tests() ![]SQLTest {
	return read_tests()!
}

// read_tests reads the tests. In this file, a string grows with "x = '${x}y'"
// and not "x += 'y'". -autofree does not free the old string of +=
// (https://github.com/vlang/v/issues/33541), or the right side of x + 'y'.
fn read_tests() ![]SQLTest {
	filter_test, filter_line := get_test_filter()

	mut tests := []SQLTest{}
	test_file_paths := os.walk_ext('tests', 'sql')
	for test_file_path in test_file_paths {
		// Skip the test files that the TEST filter does not include.
		if filter_test != '' && !test_file_path.contains(filter_test) {
			continue
		}

		lines := os.read_lines(test_file_path) or { []string{} }

		mut stmts := []string{}
		mut expected := []string{}
		// setup runs before each test of the file. defines are the named groups
		// of statements that the include directive runs (see SQLTest.stmts).
		// The map has the position of each group in define_stmts. -autofree
		// copies an array in a map for "<<", and does not free the old array.
		mut setup := []string{}
		mut defines := map[string]int{}
		mut define_stmts := [][]string{}
		mut define_name := ''
		mut included := map[string]bool{}
		mut file_tests := 0
		mut line_number := 0
		mut stmt := ''
		mut setup_stmt := ''
		mut in_setup := false
		mut show_types := false
		mut show_flags := false
		mut extensions := []string{}
		mut page_size := 0
		mut postgresql := false
		mut files := []string{}
		for line in lines {
			if line == '' {
				// A block with only a setup or comments is not a test. A block
				// with only an expected output is a test, so that it fails.
				if stmts.len > 0 || expected.len > 0 {
					if define_name != '' {
						panic('${test_file_path}:${line_number}: define ${define_name} can only have statements')
					}
					tests << SQLTest{setup, test_file_path, line_number, stmts, expected.join('\n'), show_types, show_flags, extensions, page_size, postgresql, files}
					file_tests++
				}
				stmts = []
				define_name = ''
				expected = []
				in_setup = false
				show_types = false
				show_flags = false
				extensions = []
				page_size = 0
				postgresql = false
				files = []
			} else if line.starts_with('/*') {
				contents := line[2..line.len - 2].trim_space()
				if contents == 'setup' {
					// The setup must come before the first test, so that each
					// test runs all of it.
					if file_tests > 0 || stmts.len > 0 || setup.len > 0 {
						panic('${test_file_path}:${line_number + 1}: there can only be one setup, before the first test')
					}
					in_setup = true
				} else if contents.starts_with('define ') {
					define_name = contents[7..].trim_space()
					if stmts.len > 0 || define_name in defines {
						panic('${test_file_path}:${line_number + 1}: define ${define_name} must be the start of its own block, and only defined once')
					}
					defines[define_name] = define_stmts.len
					define_stmts << []string{}
					// The flag is set on the array in define_stmts, because the
					// push copies an array without its flags.
				} else if contents.starts_with('include ') {
					// Locals, because -autofree does not free a substring that is
					// the receiver of a call.
					include_text := contents[8..]
					include_names := include_text.fields()
					for name in include_names {
						included_define := defines[name] or {
							panic('${test_file_path}:${line_number + 1}: define ${name} must be before it is included')
						}
						if name == define_name {
							panic('${test_file_path}:${line_number + 1}: define ${name} includes itself')
						}
						included[name] = true
						for j in 0 .. define_stmts[included_define].len {
							included_stmt := define_stmts[included_define][j].clone()
							if define_name == '' {
								stmts << included_stmt
							} else {
								define_stmts[defines[define_name]] << included_stmt
							}
						}
					}
				} else if contents.starts_with('generate ') {
					// Locals, because -autofree does not free a slice that is an
					// argument, or the result of a ! call that is a statement.
					spec := contents[9..]
					checked := generate_table_sql(spec) or {
						panic('${test_file_path}:${line_number + 1}: ${err.msg()}')
					}
					_ = checked
					// The statements of a generate directive run like the
					// setup or an include: their output is not checked.
					if in_setup {
						setup << contents
					} else if define_name != '' {
						define_stmts[defines[define_name]] << 'include ${contents}'
					} else {
						stmts << 'include ${contents}'
					}
				} else if define_name != '' {
					panic('${test_file_path}:${line_number + 1}: define ${define_name} can only have statements')
				} else if contents.starts_with('connection ') {
					stmts << replace_unicode(contents)
				} else if contents.starts_with('fault ') || contents.starts_with('disconnect ') {
					stmts << replace_unicode(contents)
				} else if contents.starts_with('create_catalog ')
					|| contents.starts_with('virtual_table ')
					|| contents.starts_with('external_function ') {
					stmts << replace_unicode(contents)
				} else if contents == 'out' || contents == 'in' {
					stmts << contents
				} else if contents.starts_with('clock ') {
					stmts << contents
				} else if contents.starts_with('types') {
					show_types = true
				} else if contents == 'flags' {
					show_flags = true
				} else if contents == 'postgresql' {
					postgresql = true
				} else if contents.starts_with('fs ') {
					files << contents
				} else if contents.starts_with('extensions ') {
					extensions = parse_extensions(contents[11..])
				} else if contents.starts_with('page_size ') {
					page_size = contents[10..].int()
					if page_size <= 0 {
						panic('bad page_size directive: "${contents}"')
					}
				} else if contents == 'params' || contents.starts_with('params ') {
					stmts << '${contents} '
				} else {
					panic('bad directive: "${contents}"')
				}
			} else if line == '-- #' || line.starts_with('-- # ') {
				line_number++
				continue
			} else if line.starts_with('-- ') {
				expected << line[3..]
			} else {
				if in_setup {
					setup_stmt = '${setup_stmt}\n${line}'
					if line.ends_with(';') {
						setup << replace_unicode(setup_stmt)
						setup_stmt = ''
					}
				} else {
					// There is no new line before the first line, so the line
					// numbers of a syntax error are the lines of the statement.
					if stmt == '' {
						stmt = line.clone()
					} else {
						stmt = '${stmt}\n${line}'
					}
					if line.ends_with(';') {
						// Each statement of a define starts with "include "
						// (see SQLTest.stmts).
						if define_name == '' {
							stmts << replace_unicode(stmt)
						} else {
							// A local, because -autofree does not free a call result
							// that is a part of an expression.
							replaced := replace_unicode(stmt)
							define_stmts[defines[define_name]] << 'include ${replaced}'
						}
						stmt = ''
					}
				}
			}

			line_number++
		}

		if stmts.len > 0 {
			tests << SQLTest{setup, test_file_path, line_number, stmts, expected.join('\n'), show_types, show_flags, extensions, page_size, postgresql, files}
		}

		// Indexes, because -autofree copies each key of a for loop.
		define_names := defines.keys()
		for i in 0 .. define_names.len {
			if define_names[i] !in included {
				panic('${test_file_path}: define ${define_names[i]} is not included by any test')
			}
		}
	}

	return tests
}

// parse_extensions returns the Feature IDs of an "extensions" directive. Each
// ID must be a vsql extension (VXXX-YY), and must occur only once.
fn parse_extensions(s string) []string {
	mut extensions := []string{}
	for id in s.fields() {
		if !is_vsql_extension(id) || id in extensions {
			panic('bad extensions directive: "${s}"')
		}
		extensions << id
	}

	return extensions
}

// is_vsql_extension is true if a Feature ID is a vsql extension (VXXX-YY).
fn is_vsql_extension(id string) bool {
	if id.len != 7 || id[0] != `V` || id[4] != `-` {
		return false
	}
	// An index loop, because -autofree does not free a slice that the code
	// calls a method of.
	for i in 1 .. 7 {
		if i != 4 && !id[i].is_digit() {
			return false
		}
	}
	return true
}

// sql_test_extensions returns the vsql extensions that a statement uses.
fn sql_test_extensions(stmt string) []string {
	// -autofree does not free the parsed array after the copy.
	return parsed_extensions(stmt)
}

fn parsed_extensions(stmt string) []string {
	parsed := parse_sql_boxes(stmt, '', true) or {
		drop_error(err)
		return []
	}
	extensions := parsed.features.filter(is_vsql_extension(it))
	free_ast_boxes(parsed.ast_boxes)

	return extensions
}

// generate_hash is a value from 0 to 2147483646 for each row of a "generate"
// directive (see generate_table_sql). Each column and each use in a column has
// its own salt, so the values of different columns are not related. It is a
// function, and not a closure, because -autofree does not free the result of a
// closure (https://github.com/vlang/v/issues/35663).
fn generate_hash(column_index int, use int) string {
	salt := 7919 * (column_index * 3 + use + 1)
	x := 'MOD(CAST(n AS BIGINT) * 48271 + ${salt}, CAST(2147483647 AS BIGINT))'
	return 'MOD(${x} * ${x}, CAST(2147483647 AS BIGINT))'
}

// generate_table_sql returns the statements of a "generate" directive, which
// makes a table with many rows:
//
//   generate NAME ROWS: COLUMN, ...
//
// Each COLUMN is a name, a kind of value and then options. The kinds are:
//
// - serial: 1, 2, 3 and so on, in the order of the rows.
// - unique: each value from 1 to ROWS one time, in a mixed order.
// - range A B: a value from A to B (both included).
// - skew P: 1 in P percent of the rows, and a value from 2 to ROWS + 1 in the
//   other rows.
// - text N: a CHARACTER VARYING(N) of N characters, with the number of the row
//   at the end, so each value is different.
//
// The options are "nulls P" (P percent of the values are NULL), "primary key"
// and "index" (an index of only that column). The values are always the same:
// they come from a hash of the number of the row, not from a random number.
fn generate_table_sql(spec string) ![]string {
	// index and slices, and not split_once, because -autofree does not free
	// the locals of a multi-return assignment
	// (https://github.com/vlang/v/issues/34316).
	colon := spec.index(':') or {
		return error('generate needs "NAME ROWS: COLUMN, ...": ${spec}')
	}
	head := spec[..colon]
	columns_spec := spec[colon + 1..]
	head_parts := head.fields()
	if head_parts.len != 2 || !head_parts[1].is_int() || head_parts[1].int() < 0 {
		return error('generate needs "NAME ROWS: COLUMN, ...": ${spec}')
	}
	table := head_parts[0]
	rows := head_parts[1].int()

	mut definitions := []string{}
	mut names := []string{}
	mut values := []string{}
	mut indexes := []string{}
	for column_index, column_spec in columns_spec.split(',') {
		words := column_spec.fields()
		if words.len < 2 {
			return error('generate needs a name and a kind for each column: ${spec}')
		}
		name := words[0]
		mut data_type := 'INTEGER'
		mut value := ''
		mut i := 2
		match words[1] {
			'serial' {
				value = 'n'
			}
			'unique' {
				// n * prime MOD rows is each value one time, when rows is not a
				// multiple of the prime.
				mut prime := 7919
				for p in [7919, 7927, 7933] {
					if rows % p != 0 {
						prime = p
						break
					}
				}
				value = 'CAST(MOD(CAST(n AS BIGINT) * ${prime}, ${math.max(rows, 1)}) + 1 AS INTEGER)'
			}
			'range' {
				if words.len < 4 || !words[2].is_int() || !words[3].is_int()
					|| words[3].int() < words[2].int() {
					return error('generate needs "range A B" with A <= B: ${spec}')
				}
				// A local, because -autofree does not free a call result in an
				// interpolation.
				h0 := generate_hash(column_index, 0)
				value = 'CAST(${words[2]} + MOD(${h0}, ${words[3].int() - words[2].int() + 1}) AS INTEGER)'
				i = 4
			}
			'skew' {
				if words.len < 3 || !words[2].is_int() {
					return error('generate needs "skew P": ${spec}')
				}
				// Locals (see range).
				h0 := generate_hash(column_index, 0)
				h1 := generate_hash(column_index, 1)
				value = 'CASE WHEN MOD(${h0}, 100) < ${words[2]} THEN 1 ELSE CAST(2 + MOD(${h1}, ${math.max(rows, 1)}) AS INTEGER) END'
				i = 3
			}
			'text' {
				if words.len < 3 || !words[2].is_int() || words[2].int() < 10 {
					return error('generate needs "text N" with N >= 10: ${spec}')
				}
				data_type = 'CHARACTER VARYING(${words[2]})'
				value = "LPAD(CAST(n AS CHARACTER VARYING(10)), ${words[2]}, 'x')"
				i = 3
			}
			else {
				return error('generate has no kind "${words[1]}": ${spec}')
			}
		}
		mut definition := '${name} ${data_type}'
		for i < words.len {
			if words[i] == 'nulls' && i + 1 < words.len && words[i + 1].is_int() {
				// A local (see range).
				h2 := generate_hash(column_index, 2)
				value = 'CASE WHEN MOD(${h2}, 100) < ${words[i + 1]} THEN NULL ELSE ${value} END'
				i += 2
			} else if words[i] == 'primary' && i + 1 < words.len && words[i + 1] == 'key' {
				definition += ' PRIMARY KEY'
				i += 2
			} else if words[i] == 'index' {
				indexes << 'CREATE INDEX ${table}_${name} ON ${table} (${name});'
				i++
			} else {
				return error('generate has no option "${words[i]}": ${spec}')
			}
		}
		definitions << definition
		names << name
		values << value
	}

	mut sqls := ['CREATE TABLE ${table} (${definitions.join(', ')});']
	if rows > 0 {
		sqls << 'INSERT INTO ${table} (${names.join(', ')}) SELECT ${values.join(', ')} FROM GENERATE_SERIES(1, ${rows}) AS generated (n);'
	}
	sqls << indexes

	return sqls
}

// parse_params returns the values of a "params" directive, with the names
// "?1", "?2", and so on. Each value is one of these:
//
// - A character string, such as 'it''s'.
// - NULL and then its type, such as NULL INTEGER.
// - A number, which is a DOUBLE PRECISION.
fn parse_params(s string) map[string]Value {
	mut params := map[string]Value{}
	mut i := 0
	for i < s.len {
		if s[i] == ` ` {
			i++
			continue
		}

		name := '?${params.len + 1}'
		if s[i] == `'` {
			start := i + 1
			i = start
			for i < s.len && !(s[i] == `'` && (i + 1 == s.len || s[i + 1] != `'`)) {
				i += if s[i] == `'` { 2 } else { 1 }
			}
			// Locals, because -autofree does not free the results of a chain.
			quoted := s[start..i]
			text := quoted.replace("''", "'")
			params[name] = new_character_value(text)
			i++
			continue
		}

		word, after_word := next_param_word(s, i)
		i = after_word
		if word == 'NULL' {
			typ, after_type := next_param_word(s, i)
			i = after_type
			params[name] = new_null_value(new_type(typ, 0, 0).typ)
		} else {
			params[name] = new_double_precision_value(word.f64())
		}
	}

	return params
}

// next_param_word returns the next word in s from the position i, and the
// position after that word.
fn next_param_word(s string, i int) (string, int) {
	mut start := i
	for start < s.len && s[start] == ` ` {
		start++
	}

	mut end := start
	for end < s.len && s[end] != ` ` {
		end++
	}

	// A copy, because -autofree needs a multi-return value that does not share
	// the memory of a parameter.
	return s[start..end].clone(), end
}

// substitute_params returns the statement on one line, with the literal of its
// value in place of each "?" or "$n". A parameter that has no value does not
// change. If no parameter has a value, it returns none.
fn substitute_params(stmt string, params map[string]Value) ?string {
	mut sb := strings.new_builder(stmt.len)
	mut n := 0
	mut replaced := 0
	mut quote := u8(0)
	mut i := 0
	for i < stmt.len {
		c := stmt[i]
		i++
		if quote != 0 {
			if c == quote {
				quote = 0
			}
		} else if c == `'` || c == `"` {
			quote = c
		} else if c == `?` || (c == `$` && i < stmt.len && stmt[i].is_digit()) {
			mut name := ''
			mut end := i
			if c == `?` {
				n++
				name = '?${n}'
			} else {
				for end < stmt.len && stmt[end].is_digit() {
					end++
				}
				name = '?${stmt[i..end].int()}'
			}
			if v := params[name] {
				// A local, because -autofree does not free the result of an if
				// expression that is an argument.
				literal := if v.is_null { 'CAST(NULL AS ${v.typ})' } else { v.literal() }
				sb.write_string(literal)
				$if autofree {
					unsafe { literal.free() }
				}
				replaced++
				i = end
				continue
			}
		}

		sb.write_u8(c)
	}

	if replaced == 0 {
		return none
	}

	// Locals, because -autofree does not free the results of a chain.
	text := sb.str()
	trimmed := text.trim_space()
	single := trimmed.trim_right(';')
	return single.replace('\n', ' ')
}

// replace_unicode replaces each "<U+XXXX>" in s with the character. It
// returns a new string. It does not use regex, because replace_by_fn does not
// free the strings of the function with -autofree.
fn replace_unicode(s string) string {
	mut sb := strings.new_builder(s.len)
	mut i := 0
	for i < s.len {
		if i + 8 <= s.len && s[i] == `<` && s[i + 1] == `U` && s[i + 2] == `+`
			&& s[i + 7] == `>` && s[i + 3].is_hex_digit() && s[i + 4].is_hex_digit()
			&& s[i + 5].is_hex_digit() && s[i + 6].is_hex_digit() {
			mut code := 0
			for k in 3 .. 7 {
				c := s[i + k]
				code = code * 16 + if c.is_digit() {
					int(c - `0`)
				} else if c >= `a` {
					int(c - `a`) + 10
				} else {
					int(c - `A`) + 10
				}
			}
			sb.write_rune(rune(code))
			i += 8
			continue
		}
		sb.write_u8(s[i])
		i++
	}
	return builder_string(mut sb)
}

enum SQLTestResult {
	passed
	failed
	skipped
}

// SQLTestMode is how a test runs. Each test runs in all of the modes that it
// can run in, and it passes only if it passes in all of them.
enum SQLTestMode {
	in_memory
	on_disk
}

fn (mode SQLTestMode) str() string {
	return match mode {
		.in_memory { 'in memory' }
		.on_disk { 'on disk' }
	}
}

// modes are the modes that a test can run in. A test that needs more than one
// connection does not run in memory, because connections cannot share a
// database in memory. A test with a fault also does not run in memory,
// because the faults occur when vsql reads and writes the file. A test of a
// plan (in a file that ends with "_explain.sql") runs only in memory, because
// a plan is the same on disk. The MEMORY=0 and FILE=0 environment variables
// remove a mode.
fn (test SQLTest) modes() []SQLTestMode {
	mut modes := []SQLTestMode{}
	// The value of each $env is a local, because -autofree gives the wrong
	// drops after an if that is removed at compile time
	// (https://github.com/vlang/v/issues/35106).
	memory := $env('MEMORY')
	file := $env('FILE')
	if memory != '0'
		&& !test.stmts.any(it.starts_with('connection ') || it.starts_with('fault ')) {
		modes << .in_memory
	}
	if file != '0' && !test.file_name.ends_with('_explain.sql') {
		modes << .on_disk
	}

	return modes
}

// through_server is true if a PostgreSQL client sends the statements of the
// test to a Server over TCP (in each mode). All of the tests of a process use
// the same server. A test that uses something that only the V API has (such
// as faults, dynamic parameters, the type of each value or the flags) uses a
// Connection directly. SERVER=0 makes all of the tests use a Connection.
fn (test SQLTest) through_server() bool {
	return $env('SERVER') != '0' && !test.show_types && !test.show_flags
		&& !test.stmts.any(it.starts_with('params '))
		&& !test.stmts.any(it.starts_with('fault ') || it.starts_with('disconnect ')
			|| it.starts_with('create_catalog ') || it.starts_with('virtual_table ')
			|| it.starts_with('external_function ') || it == 'out' || it == 'in' || it.starts_with('clock '))
		&& !test.stmts.any(is_empty_query(it))
}

// testsuite_begin runs the share of the SQL tests of this process, and then
// exits, if test_all started this process (SQL_TEST_SHARD is set). It does
// this here, and not in test_all, so that no other test runs in the process.
// This is necessary when the SQL tests and the other tests are in one build
// (see scripts/all-tests.sh).
@[manualfree]
fn testsuite_begin() {
	if shards_of := os.getenv_opt('SQL_TEST_SHARDS_OF') {
		print_sql_test_shards_of(shards_of) or { panic(err) }
		exit(0)
	}
	shard := os.getenv('SQL_TEST_SHARD')
	if shard == '' {
		return
	}
	install_sql_test_crash_report()
	write_sql_test_shard_outcome(shard)
	$if autofree {
		unsafe { shard.free() }
	}
	// The process that started this process runs the other tests. The
	// process still writes the coverage when it exits.
	exit(0)
}

// print_sql_test_shards_of prints the shards (one on each line) that have a
// test from one of the files of shards_of. shards_of is "SHARDS:FILE,FILE...",
// for example "300:std_11_5_77_short_name_views.sql". scripts/autofree-test.sh
// uses it to start the shards with the slowest tests first.
fn print_sql_test_shards_of(shards_of string) ! {
	shards := shards_of.all_before(':').int()
	files := shards_of.all_after(':').split(',')
	tests := get_tests()!
	mut printed := map[int]bool{}
	for i, test in tests {
		shard := i % shards
		if shard !in printed && os.base(test.file_name) in files {
			println(shard)
			printed[shard] = true
		}
	}
}

fn write_sql_test_shard_outcome(shard string) {
	parts := shard.split('/')
	// An error stops the tests of this process. The outcome gives the error to
	// the process that started this process.
	mut outcome := run_sql_test_shard(parts[0].int(), parts[1].int()) or {
		SQLTestOutcome{
			failed: [err.msg()]
		}
	}
	// Locals, because -autofree does not free a call result that is an
	// argument.
	outcome_path := os.getenv('SQL_TEST_OUTCOME')
	encoded := outcome.encode()
	os.write_file(outcome_path, encoded) or { panic(err) }
	$if autofree {
		unsafe {
			outcome_path.free()
			encoded.free()
		}
	}
	unsafe { free_map(&outcome.flagged) }
}

@[manualfree]
fn run_sql_test_shard(shard int, jobs int) !SQLTestOutcome {
	_, filter_line := get_test_filter()
	mut tests := get_tests()!
	defer {
		free_sql_tests(mut tests)
	}
	return run_sql_tests(tests, shard, jobs, false, filter_line)!
}

// free_sql_tests frees tests (see read_tests).
@[manualfree]
fn free_sql_tests(mut tests []SQLTest) {
	$if autofree {
		unsafe { tests.free() }
	}
}

fn test_all() ! {
	stopwatch := time.new_stopwatch()
	filter_test, filter_line := get_test_filter()
	verbose := $env('VERBOSE')
	// The value of each $env is a local, because -autofree gives the wrong
	// drops after an if that is removed at compile time
	// (https://github.com/vlang/v/issues/35106).
	memory := $env('MEMORY')
	file := $env('FILE')
	jobs_env := $env('SQL_TEST_JOBS')
	if memory == '0' && file == '0' {
		return error('MEMORY=0 and FILE=0 leave nothing to test')
	}

	// SQL_TEST_JOBS processes (by default, one for each CPU) share the tests.
	// Each process is this test program again, with SQL_TEST_SHARD set (see
	// testsuite_begin). The tests use processes and not threads, because
	// threads wait for each other to allocate memory. With a filter or
	// VERBOSE, this process runs all of the tests in order, so the output is
	// in order.
	tests := get_tests()!
	jobs := if verbose != '' || filter_test != '' {
		1
	} else if jobs_env != '' {
		math.max(jobs_env.int(), 1)
	} else {
		runtime.nr_cpus()
	}
	mut outcomes := []SQLTestOutcome{}
	if jobs == 1 {
		outcomes << run_sql_tests(tests, 0, 1, verbose != '', filter_line)!
	} else {
		os.mkdir_all(sql_test_dir())!
		defer {
			sql_test_rmdir_all(sql_test_dir())
		}
		mut processes := []&os.Process{}
		for i in 0 .. jobs {
			mut env := os.environ()
			env['SQL_TEST_SHARD'] = '${i}/${jobs}'
			env['SQL_TEST_OUTCOME'] = os.join_path(sql_test_dir(), 'outcome-${i}')
			mut process := os.new_process(os.executable())
			process.set_environment(env)
			process.run()
			processes << process
		}
		for i, mut process in processes {
			process.wait()
			process.close()
			outcome_path := os.join_path(sql_test_dir(), 'outcome-${i}')
			outcomes << decode_sql_test_outcome(os.read_file(outcome_path) or {
				'failed process ${i}/${jobs} stopped with exit code ${process.code}\n'
			})
		}
	}

	// The V test summary does not include the failed assertions (only the
	// assertions that pass), so the tests keep their own count. A test is
	// only a group of statements, so the count is of all of the statements
	// that ran (see SQLTestConn.statements).
	mut failed := []string{}
	mut statements := 0
	mut assertions := 0
	mut flagged := map[string]bool{}
	for outcome in outcomes {
		failed << outcome.failed
		statements += outcome.statements
		assertions += outcome.assertions
		for id, _ in outcome.flagged {
			flagged[id] = true
		}
	}
	failed.sort()

	// The time does not include the build of the tests. Thus, it is the same
	// as the time of the "SQL tests" status that CI adds to a pull request.
	seconds := stopwatch.elapsed().seconds()
	println('SQL tests: ${statements} statements, ${assertions} assertions, ${failed.len} failed, ${seconds:.2f} seconds')
	for location in failed {
		println('  FAILED ${location}')
	}
	// V does not count the asserts of the other processes, so this assert
	// shows all of the failures.
	assert failed == []

	// Each feature that vsql can flag (also the vsql extensions) must be in
	// the flags of at least one test that has the "flags" directive. Thus, a
	// test that uses the feature by accident is not the only test of it.
	// test_flagging_module checks the features that only an SQL-client module
	// has (such as a descriptor name), with flagging_modules.
	if filter_test == '' {
		mut module_features := []string{}
		for _, features in flagging_modules {
			module_features << features
		}
		missing := sql_flagger_features()!.filter(it !in flagged && it !in module_features)
		assert missing == [], 'not flagged by any test with /* flags */: ${missing.join(', ')}'
	}
}

// SQLTestOutcome is the result of the tests that one process ran (see
// run_sql_tests).
struct SQLTestOutcome {
mut:
	failed     []string
	statements int
	assertions int
	flagged    map[string]bool
}

// run_sql_tests runs the tests at the indexes first, first + jobs,
// first + 2 * jobs, and so on, in each of their modes.
fn run_sql_tests(tests []SQLTest, first int, jobs int, verbose bool, filter_line int) !SQLTestOutcome {
	// All of the tests of this process use the same server (see
	// through_server). vsql stops the server, and waits for its thread, before
	// it frees the data of the server (see testsuite_begin).
	mut server := &Server(unsafe { nil })
	mut serving := []thread{}
	mut port := 0
	// The value of $env is a local, because -autofree gives the wrong
	// drops after an if that is removed at compile time
	// (https://github.com/vlang/v/issues/35106).
	server_env := $env('SERVER')
	if server_env != '0' {
		server = start_sql_test_server()!
		serving << spawn fn (mut server Server) {
			server.serve() or { eprintln('server stopped: ${err}') }
		}(mut server)
		port = server.port()!
	}
	defer {
		if server != unsafe { nil } {
			server.stop() or {}
			serving.wait()
			server.wait_for_clients()
			unsafe {
				server.mutex.destroy()
				$if autofree {
					free(server.mutex)
					free(server.listener)
					free(server)
				}
			}
		}
	}
	// A local, because -autofree does not free a call result that is an
	// argument.
	test_dir := sql_test_dir()
	defer {
		sql_test_rmdir_all(test_dir)
	}

	mut outcome := SQLTestOutcome{}
	for i := first; i < tests.len; i += jobs {
		run_sql_test(tests[i], verbose, filter_line, port, mut outcome) or {
			text := err.msg()
			msg := text.clone()
			return error(msg)
		}
	}
	set_sql_test_location('the end of the tests (stopping the server)')

	return outcome
}

fn run_sql_test(test SQLTest, verbose bool, filter_line int, port int, mut outcome SQLTestOutcome) ! {
	modes := test.modes()
	if modes.len == 0 {
		return
	}
	through_server := test.through_server()
	mut failed_modes := []string{}
	mut skipped := false
	for mode in modes {
		// Locals, because -autofree does not free a call result in an
		// interpolation, or an interpolation that is an argument.
		mode_str := sql_test_mode_str(mode, through_server)
		location := '${test.file_name}:${test.line_number} (${mode_str})'
		set_sql_test_location(location)
		// An error (not a failed assertion) also shows the test that
		// failed.
		result := run_single_test(test, verbose, filter_line, mode, through_server, port, mut
			outcome) or {
			return error('${test.file_name}:${test.line_number} (${sql_test_mode_str(mode, through_server)}): ${err}')
		}
		match result {
			.passed {}
			.failed { failed_modes << sql_test_mode_str(mode, through_server) }
			.skipped { skipped = true }
		}
	}

	if !skipped && failed_modes.len > 0 {
		outcome.failed << '${test.file_name}:${test.line_number} (${failed_modes.join(', ')})'
	}
}

// encode gives the outcome as text, with one line for each value. A process
// that ran some of the tests uses it to give its outcome to the process that
// started it.
//
// It uses a builder and indexes, because -autofree does not free the
// interpolations in an array literal. It also does not free the copy of each
// value of a for-in loop, or a call result that is an operand.
fn (outcome SQLTestOutcome) encode() string {
	mut b := strings.new_builder(256)
	defer {
		$if autofree {
			unsafe { b.free() }
		}
	}
	b.write_string('statements ')
	b.write_decimal(outcome.statements)
	b.write_string('\nassertions ')
	b.write_decimal(outcome.assertions)
	b.write_u8(`\n`)
	for i in 0 .. outcome.failed.len {
		b.write_string('failed ')
		b.write_string(outcome.failed[i])
		b.write_u8(`\n`)
	}
	ids := outcome.flagged.keys()
	for i in 0 .. ids.len {
		b.write_string('flagged ')
		b.write_string(ids[i])
		b.write_u8(`\n`)
	}

	return b.str()
}

// decode_sql_test_outcome reads what SQLTestOutcome.encode wrote.
fn decode_sql_test_outcome(s string) SQLTestOutcome {
	mut outcome := SQLTestOutcome{}
	for line in s.split_into_lines() {
		kind, value := line.split_once(' ') or { continue }
		match kind {
			'statements' { outcome.statements = value.int() }
			'assertions' { outcome.assertions = value.int() }
			'failed' { outcome.failed << value }
			else { outcome.flagged[value] = true }
		}
	}

	return outcome
}

// sql_flagger_features returns all of the Feature IDs that the SQL Flagger can
// flag. These are the quoted Feature IDs (such as 'F591' or 'V001-01') in the
// parser (each fn of Parser), the lexer and the flagger.
fn sql_flagger_features() ![]string {
	mut sources := [os.read_file('vsql/lexer.v')!, os.read_file('vsql/std_1_9_6_sql_flagger.v')!]
	for file in os.ls('vsql')! {
		if file.ends_with('.v') && !file.ends_with('_test.v') {
			for f in os.read_file('vsql/${file}')!.split('\nfn ') {
				if f.starts_with('(mut p Parser) ') {
					sources << f
				}
			}
		}
	}
	mut re := regex.regex_opt(r"'[A-Z]\d\d\d(-\d\d)?'")!
	mut features := []string{}
	for source in sources {
		for id in re.find_all_str(source) {
			if id[1..id.len - 1] !in features {
				features << id[1..id.len - 1]
			}
		}
	}
	features.sort()

	return features
}

// sql_test_mode_str tells how a test ran, such as "on disk through server".
fn sql_test_mode_str(mode SQLTestMode, through_server bool) string {
	return if through_server { '${mode} through server' } else { mode.str() }
}

// start_sql_test_server starts the server for all of the tests of this
// process. Each client opens the database of its connection, which is a file
// or ":memory:" (a new database in memory). The server comes from the public
// API, as in an application that embeds the server.
fn start_sql_test_server() !&Server {
	options := sql_test_options()
	mut server := new_server(ServerOptions{
		connect: fn [options] (database string) !&Connection {
			return open_sql_test_server_database(database, options)
		}
	})
	server.listen()!

	return server
}

// open_sql_test_server_database opens the database that a client of the test
// server connected to. A test with a "page_size" directive puts the page size
// after the name of the database (see new_sql_test_conn). It is @[manualfree],
// because the connection keeps its own copy of the path, and -autofree does
// not free the copy.
// sql_test_no_params is the params of a statement that has none. It is a
// constant, because -autofree does not free a map literal that is an argument
// of SQLTestConn.run.
const sql_test_no_params = map[string]Value{}

@[manualfree]
fn open_sql_test_server_database(database string, options ConnectionOptions) !&Connection {
	// A test with a "page_size" or "fs" directive puts them after the name of
	// the database (see new_sql_test_conn).
	mut db_options := options
	path := database.all_before('?')
	query := database.all_after('?')
	params := query.split('&')
	// db_options is a copy of options that shares its empty files, until the
	// first alias makes a new array.
	mut has_files := false
	// An index, because a for-in loop copies each string.
	for i in 0 .. params.len {
		value := params[i].all_after('=')
		key := params[i].all_before('=')
		mut kept := false
		if key == 'page_size' {
			db_options.page_size = value.int()
		} else if access := sql_test_file_access[key] {
			db_options.files << parse_file_alias(value, access)!
			// The path is value when the alias has no name after a colon.
			kept = voidptr(db_options.files[db_options.files.len - 1].path.str) == voidptr(value.str)
			has_files = true
		}
		// The function is @[manualfree] (see above), so it frees key and value.
		// value is kept if it is the path of a file alias.
		$if autofree {
			unsafe {
				key.free()
				if !kept {
					value.free()
				}
			}
		}
	}
	$if autofree {
		unsafe {
			params.free()
			query.free()
		}
	}
	mut db := open_sql_test_database(path, db_options)!
	db.now = sql_test_now
	// The connection has its own copy of the path and of the file aliases
	// (see check_file_aliases).
	$if autofree {
		unsafe { path.free() }
		if has_files {
			drop_file_aliases(&db_options.files)
		}
	}

	return db
}

@[assert_continues]
fn run_single_test(test SQLTest, verbose bool, filter_line int, mode SQLTestMode, through_server bool, port int, mut outcome SQLTestOutcome) !SQLTestResult {
	if filter_line != 0 && test.line_number != filter_line {
		if verbose {
			println('SKIP ${test.file_name}:${test.line_number}\n')
		}

		return SQLTestResult.skipped
	}

	mode_str := sql_test_mode_str(mode, through_server)
	if verbose {
		println('BEGIN ${test.file_name}:${test.line_number} (${mode_str})')
		defer {
			println('END ${test.file_name}:${test.line_number} (${mode_str})\n')
		}
	}

	mut options := sql_test_options()
	if test.page_size > 0 {
		options.page_size = test.page_size
	}
	// This defer is before the defer that closes the connections (below), so
	// it runs after that defer.
	defer {
		free_sql_test_options(options)
	}

	// Each test has its own directory, because the file names are the same in
	// each test. Through the server, the thread of the server closes its
	// connection after the client closes. Thus, the files of the last test can
	// still be open when the next test starts. The catalog of the main file
	// still has the name ":memory:" (see open_sql_test_database).
	// Locals, because -autofree does not free a call result that is an
	// argument.
	test_dir := sql_test_dir()
	test_name := test.file_name.replace('/', '_')
	dir_name := '${test_name}_${test.line_number}'
	dir := os.join_path(test_dir, dir_name)
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	options.files = sql_test_files(test.files, dir)!
	main_path := if mode == .on_disk { os.join_path(dir, sql_test_main_file) } else { ':memory:' }
	file_name := os.join_path(dir, 'test.vsql')

	mut db := new_sql_test_conn(through_server, main_path, options, port, test.postgresql)!
	mut opened := [db]
	defer {
		for mut conn in opened {
			outcome.statements += conn.statements
			conn.close()
			$if autofree {
				unsafe { free(conn) }
			}
		}
	}

	// The named connections ("connection" directive) share the file
	// test.vsql, which is not the database of the default connection
	// (main_path). Thus, a test with connections must start with a
	// "connection" directive (see docs/testing.rst). The default connection
	// has no name, so its output has no prefix.
	mut connections := map[string]&SQLTestConn{}
	mut current_connection_name := ''

	// A test can use only the vsql extensions in its "extensions" directive,
	// and it must use each of them. The setup of a file must not use a vsql
	// extension.
	mut problems := []string{}
	mut used := []string{}
	for stmt in test.setup {
		if verbose {
			println('  ${stmt.trim_space()}')
		}

		if stmt.starts_with('generate ') {
			for sql in generate_table_sql(stmt[9..])! {
				output := db.run(sql, no_params, false, false)!
				if output.error != '' {
					return error('setup failed: ${sql}: ${output.error}')
				}
			}
			continue
		}

		// Locals, because -autofree does not free a call result that is a
		// loop container or an argument.
		extensions := sql_test_extensions(stmt)
		trimmed := stmt.trim_space()
		for id in extensions {
			problems << 'setup uses vsql extension ${id}: ${trimmed}'
		}
		// -autofree does not free extensions in this function (see the
		// statements below).
		$if autofree {
			unsafe { extensions.free() }
		}

		output := db.run(stmt, sql_test_no_params, false, false)!
		if output.error != '' {
			return error('setup failed: ${stmt}: ${output.error}')
		}
	}

	mut actual := ''
	// Not an option, because -autofree does not free the value of an option
	// local.
	mut last_dump := ''
	mut has_dump := false
	mut restores := 0
	mut params := map[string]Value{}
	defer {
		sql_test_disarm_faults()
	}
	for stmt in test.stmts {
		if stmt.starts_with('include ') {
			sql := stmt[8..]
			if verbose {
				println('  ${sql.trim_space()}')
			}
			if sql.starts_with('generate ') {
				for generated in generate_table_sql(sql[9..])! {
					output := db.run(generated, no_params, false, false)!
					if output.error != '' {
						problems << 'generate failed: ${generated}: ${output.error}'
					}
				}
				continue
			}
			// A local, because -autofree does not free a call result that is a
			// loop container.
			extensions := sql_test_extensions(sql)
			for id in extensions {
				problems << 'include uses vsql extension ${id}: ${sql.trim_space()}'
			}
			// -autofree does not free extensions in this function (see the
			// statements below).
			$if autofree {
				unsafe { extensions.free() }
			}
			output := db.run(sql, sql_test_no_params, false, false)!
			if output.error != '' {
				problems << 'include failed: ${sql.trim_space()}: ${output.error}'
			}
			continue
		}

		// "fault <name>" fails the next time that vsql gets to the fault.
		// "fault <name> <n>" fails the nth time.
		if stmt.starts_with('fault ') {
			parts := stmt.split(' ')
			sql_test_arm_fault(parts[1], if parts.len > 2 { parts[2].int() } else { 1 })!
			continue
		}

		// "disconnect <name>" closes a connection and does not roll back its
		// transaction, as if its process stopped.
		if stmt.starts_with('disconnect ') {
			connection_name := stmt[11..]
			mut conn := connections[connection_name] or {
				panic('unknown connection: ${connection_name}')
			}
			conn.close()
			connections.delete(connection_name)
			continue
		}

		// "params <value> ..." sets the value of each "?" for the statements
		// that follow.
		if stmt.starts_with('params ') {
			params = parse_params(stmt[7..])
			continue
		}

		// "clock <offset>" sets the time zone of the current connection, such
		// as "-05:00" (the time is still sql_test_now). "clock real" uses the
		// real clock and time zone. "clock tick" uses SQLTestTickingClock.
		if stmt.starts_with('clock ') {
			set_sql_test_clock(mut db.db, stmt[6..])
			continue
		}

		if stmt.starts_with('create_catalog ') {
			sql_test_add_catalog(mut db.db, stmt[15..], options)!
			continue
		}

		// "external_function CREATE FUNCTION ..." registers a function (see
		// register_test_external_function).
		if stmt.starts_with('external_function ') {
			// A local, because -autofree does not free a slice that is an argument.
			create_function := stmt[18..].clone()
			register_test_external_function(mut db.db, create_function) or {
				line := sql_error_line(err)
				actual = '${actual}${line}'
				drop_error(err)
			}
			continue
		}

		// "virtual_table CREATE TABLE ... AS <query>" registers a virtual table
		// on the current connection, with the rows of the query.
		if stmt.starts_with('virtual_table ') {
			// A local, because -autofree does not free a slice that is an
			// argument.
			directive := stmt[14..]
			register_test_virtual_table(mut db.db, directive) or {
				line := sql_error_line(err)
				actual = '${actual}${line}'
				// V never frees an error
				// (https://github.com/vlang/v/issues/33843).
				drop_error(err)
			}
			continue
		}

		// "out" dumps the database, as "vsql out" does. "in" loads the dump
		// into a new database and uses it in place of the old database, as
		// "vsql in" does. The output of "in" shows only the errors of the
		// load.
		if stmt == 'out' {
			if connections.len > 0 {
				return error('out cannot be used with connection')
			}
			dumped := sql_test_dump(mut db.db)!
			last_dump = dumped
			has_dump = true
			for line in dumped.split_into_lines() {
				if line != '' {
					actual = '${actual}#out ${line}\n'
				}
			}
			continue
		}

		if stmt == 'in' {
			if !has_dump {
				return error('in needs an out before it')
			}
			restores++
			mut path := ':memory:'
			if mode == .on_disk {
				// A local, because -autofree does not free an interpolation
				// that is an argument.
				restored_name := 'in_${restores}'
				restored_dir := os.join_path(dir, restored_name)
				os.mkdir_all(restored_dir)!
				path = os.join_path(restored_dir, sql_test_main_file)
			}
			db = new_sql_test_conn(false, path, options, port, test.postgresql)!
			opened << db
			for dump_stmt in split_statements(last_dump) {
				sql_test_query(mut db.db, dump_stmt) or {
					line := sql_error_line(err)
					actual = '${actual}${line}'
				}
			}
			continue
		}

		if stmt.starts_with('connection ') {
			connection_name := stmt[11..]
			if connection_name !in connections {
				// If the connection does not open (for example, because of a
				// fault), the error is in the output of the test, and the
				// current connection does not change.
				conn := new_sql_test_conn(through_server, file_name, options, port, test.postgresql) or {
					line := sql_error_line(err)
					actual = '${actual}${connection_name}: ${line}'
					drop_error(err)
					continue
				}
				connections[connection_name] = conn
				opened << conn
			}

			db = connections[connection_name] or { panic('unknown connection: ${connection_name}') }
			current_connection_name = connection_name
			continue
		}

		if verbose {
			println('  ${stmt.trim_space()}')
		}

		prefix := if current_connection_name == '' { '' } else { '${current_connection_name}: ' }

		// A local, because -autofree does not free a call result that is a
		// loop container.
		extensions := sql_test_extensions(stmt)
		for id in extensions {
			if id !in test.extensions {
				problems << "uses vsql extension ${id}, which isn't in /* extensions */: ${stmt.trim_space()}"
			}
			used << id
		}
		// -autofree does not free extensions in this function (the loop
		// copies each id). free also frees the strings.
		$if autofree {
			unsafe { extensions.free() }
		}

		// The output of a statement with a "?" also shows the statement with
		// the value of each "?" (see substitute_params).
		if substituted := substitute_params(stmt, params) {
			actual = '${actual}${prefix}#params ${substituted}\n'
			// -autofree does not free the value of an option.
			$if autofree {
				unsafe { substituted.free() }
			}
		}

		output := db.run(stmt, params, test.show_types, test.show_flags)!
		if output.flags != '' {
			actual = '${actual}${prefix}${output.flags}\n'
			sql_test_flagged(mut outcome, output.flags)
		}

		if output.error != '' {
			actual = '${actual}${prefix}${output.error}\n'
			continue
		}

		for warning in output.warnings {
			actual = '${actual}${warning}\n'
		}

		if output.msg != '' {
			actual = '${actual}${prefix}msg: ${output.msg}\n'
		}

		for row in output.rows {
			actual = '${actual}${prefix}${row}\n'
		}
	}

	at := 'at ${test.file_name}:${test.line_number} (${mode_str}):\n'
	mut expected := at + test.expected.trim_space()
	actual_trim := at + actual.trim_space()

	// SQL_TEST_REWRITE is a directory: each test whose output is different
	// writes its output there, for scripts/rewrite-sql-tests.py.
	rewrite_dir := os.getenv('SQL_TEST_REWRITE')
	if rewrite_dir != '' && expected != actual_trim {
		name := '${test.file_name.replace('/', '_')}@${test.line_number}'
		os.write_file('${rewrite_dir}/${name}', actual.trim_space()) or {}
	}
	assert expected == actual_trim
	// Each "--" line of the test is an assertion that the output must match.
	// Locals, because -autofree does not free a temporary value of a chain.
	expected_lines := test.expected.trim_space()
	if expected_lines != '' {
		lines := expected_lines.split_into_lines()
		outcome.assertions += lines.len
	}

	for id in test.extensions {
		if id !in used {
			problems << '/* extensions */ lists ${id}, but no statement uses it'
		}
	}

	// Each index must still have an entry for each row of its table, with the
	// values of the row. The check opens the files again, because the test
	// can use them through the server. If a database does not open (for
	// example, after a fault), the check ignores it, and the test must check
	// it.
	sql_test_disarm_faults()
	mut checked := []&Connection{}
	if mode == .on_disk {
		for path in [main_path, file_name] {
			if os.exists(path) {
				checked << sql_test_open(path, options) or { continue }
			}
		}
	} else if db.db != unsafe { nil } {
		checked << db.db
	}
	for mut conn in checked {
		if problem := sql_test_check_indexes(mut conn, mode == .on_disk) {
			problems << problem
		}
	}

	for problem in problems {
		eprintln('${at}${problem}\n')
	}

	return if expected == actual_trim && problems.len == 0 {
		SQLTestResult.passed
	} else {
		SQLTestResult.failed
	}
}

// register_test_external_function registers a function from an
// "external_function" directive, which is a CREATE FUNCTION that returns an
// INTEGER or a CHARACTER VARYING. The INTEGER result is the number of
// arguments that are NULL, so a test can see if vsql called it with a NULL
// argument. The CHARACTER VARYING result is each argument between square
// brackets, so a test can see the value that the function gets. A function
// that RETURNS ... AS LOCATOR returns its first argument, which must be a
// locator or an INTEGER.
fn register_test_external_function(mut db Connection, create_function string) ! {
	tokens := tokenize(create_function)!
	parsed := parse_statement(tokens, create_function, create_function)!
	stmt := parsed.stmt
	if stmt is SchemaFunction && stmt.returns_locator {
		// A local, because -autofree does not free a call result that is
		// not used.
		registered := db.create_function(create_function, fn (_ FunctionContext, args []Value) !Value {
			return args[0]
		})!
		_ = registered
		return
	}
	if stmt is SchemaFunction && stmt.return_type.typ == .is_varchar {
		// A local, because -autofree does not free a call result that is
		// not used.
		registered := db.create_function(create_function, fn (_ FunctionContext, args []Value) !Value {
			return new_varchar_value(bracketed_values(args))
		})!
		_ = registered
		return
	}

	registered := db.create_function(create_function, fn (_ FunctionContext, args []Value) !Value {
		return new_integer_value(null_count(args))
	})!
	_ = registered
}

// bracketed_values is each value in brackets, such as "[1][a]". It is a loop,
// because -autofree does not free the result of map() or filter().
fn bracketed_values(values []Value) string {
	mut sb := strings.new_builder(values.len * 8)
	for value in values {
		text := value.str()
		sb.write_string('[')
		sb.write_string(text)
		sb.write_string(']')
	}
	return builder_string(mut sb)
}

// null_count is the number of NULL values.
fn null_count(values []Value) int {
	mut count := 0
	for value in values {
		if value.is_null {
			count++
		}
	}
	return count
}

// register_test_virtual_table registers a virtual table from a "virtual_table"
// directive, such as "CREATE TABLE t (x INT) AS VALUES 1, 2". The query runs
// once. Then each call of the provider function adds the next row, so vsql
// calls it once for each row (and one more time to finish).
@[manualfree]
fn register_test_virtual_table(mut db Connection, directive string) ! {
	i := directive.index(') AS ') or { panic('bad virtual_table directive: ${directive}') }
	create_table := directive[..i + 1]
	query := directive[i + 5..]
	mut result := db.query(query) or {
		$if autofree {
			unsafe { query.free() }
		}
		return err
	}
	defer {
		result.free()
	}
	$if autofree {
		unsafe { query.free() }
	}

	mut rows := [][]Value{}
	for row in result {
		mut values := []Value{}
		// Indexes, because the function is manualfree, and V copies the
		// element of a for-in loop.
		for j in 0 .. result.columns.len {
			// vsql copies the value out of the result, because it frees the
			// result when this function returns (with -autofree, see
			// Result.free).
			value := row.get_column(unsafe { result.columns[j] })!
			values << value.clone()
			// detached is a copy, and the function is manualfree.
			$if autofree {
				unsafe { value.free() }
			}
		}
		// rows has the values (<< does not copy them), and the function is
		// manualfree.
		rows << values
	}

	// The connection makes the closure of the table in a frame (see
	// Connection.keep). Thus, it releases the closure and its copy of the rows
	// when it closes.
	mut work := &KeptWork{
		rows_table: create_table
		rows:       rows
	}
	// The work shares the rows (which are freed here) and owns the name of
	// the table. The function is manualfree.
	db.keep(mut work) or {
		$if autofree {
			unsafe {
				free_rows_of_values(mut rows)
				work.rows_table.free()
				free(work)
			}
		}
		return err
	}
	$if autofree {
		unsafe {
			free_rows_of_values(mut rows)
			work.rows_table.free()
			free(work)
		}
	}
}

// free_rows_of_values frees the values, and the lists.
@[unsafe]
fn free_rows_of_values(mut rows [][]Value) {
	for i in 0 .. rows.len {
		for j in 0 .. rows[i].len {
			$if autofree {
				unsafe { rows[i][j].free() }
			}
		}
		$if autofree {
			unsafe { rows[i].free() }
		}
	}
	$if autofree {
		unsafe { rows.free() }
	}
}

@[manualfree]
fn sql_test_dump(mut db Connection) !string {
	// The builder is on the heap, so that the writer points to it. A writer of
	// a local variable is a copy of it on the heap, and vsql does not free this
	// copy.
	mut sb := &strings.Builder{}
	unsafe {
		*sb = strings.new_builder(1024)
	}
	defer {
		$if autofree {
			unsafe {
				sb.free()
				free(sb)
			}
		}
	}
	mut w := io.Writer(sb)
	// The writer is a copy on the heap, because it is passed as mut, and V
	// does not free that copy.
	defer {
		$if autofree {
			unsafe { free(&w) }
		}
	}
	sql_test_dump_into(mut db, mut w)!
	return sb.str()
}

fn sql_test_dump_into(mut db Connection, mut w io.Writer) ! {
	return db.dump(mut w)
}

@[manualfree]
fn sql_test_query(mut db Connection, stmt string) ! {
	mut result := db.query(stmt)!
	result.free()
}

fn sql_test_prepare(mut db Connection, stmt string) !PreparedStmt {
	return db.prepare(stmt)
}

fn sql_test_execute(mut db Connection, mut prepared PreparedStmt, params map[string]Value) !Result {
	db.clear_warnings()
	return prepared.query(params)
}

fn sql_test_open(path string, options ConnectionOptions) !&Connection {
	return open_database(path, options)
}

// It returns the problem that it found, if there is one.
fn sql_test_check_indexes(mut conn Connection, close bool) ?string {
	conn.check_indexes() or {
		if close {
			conn.close()
		}
		mut problem := ?string(none)
		if err is SQLStateXX001 {
			problem = err.msg()
		}
		drop_error(err)
		return problem
	}
	if close {
		conn.close()
	}
	return none
}

fn sql_test_flagged(mut outcome SQLTestOutcome, flags string) {
	// Locals, because -autofree does not free the temporary values of a
	// chain.
	list := flags.all_after('#flags')
	ids := list.split(',')
	for id in ids {
		trimmed := id.trim_space()
		if trimmed != '' {
			outcome.flagged[trimmed] = true
		}
	}
}

// sql_test_rmdir_all removes a folder and all of its contents.
fn sql_test_rmdir_all(path string) {
	os.rmdir_all(path) or {}
}

fn sql_test_arm_fault(name string, nth int) ! {
	arm_fault(name, nth)!
}

fn sql_test_add_catalog(mut db Connection, name string, options ConnectionOptions) ! {
	db.add_catalog(name, ':memory:', options)!
}

fn sql_test_disarm_faults() {
	disarm_faults()
}

// set_sql_test_clock sets the clock of db for a "clock" directive.
fn set_sql_test_clock(mut db Connection, clock string) {
	if clock == 'real' {
		db.now = default_now
		return
	}

	if clock == 'tick' {
		mut ticking := &SQLTestTickingClock{}
		db.now = ticking.now
		return
	}

	sign := if clock.starts_with('-') { -1 } else { 1 }
	// A local, because -autofree does not free a slice that is a receiver.
	hours_minutes := clock[1..]
	parts := hours_minutes.split(':')
	offset := i16(sign * (parts[0].int() * 60 + parts[1].int()))
	db.now = fn [offset] () (time.Time, i16) {
		now, _ := sql_test_now()
		return now, offset
	}
}

// SQLTestConn runs the statements of a test, either with a Connection (db) or
// through the server (client).
struct SQLTestConn {
mut:
	db     &Connection   = unsafe { nil }
	client &PGTestClient = unsafe { nil }
	// statements is the number of statements that this connection ran.
	statements int
	// closed is true after a "disconnect" closes the connection, because vsql
	// frees a connection when it closes (with -autofree).
	closed bool
}

// sql_test_main_file is the name of the file of a test that runs on disk. Its
// catalog has the name ":memory:", as in memory, so the tests have the same
// results in the two modes. The file name cannot be ":memory:.vsql", because
// Windows does not let a file name have a colon.
const sql_test_main_file = 'memory.vsql'

// open_sql_test_database opens the database at path (":memory:" or a file)
// for a test. The catalog of sql_test_main_file has the name ":memory:".
fn open_sql_test_database(path string, options ConnectionOptions) !&Connection {
	if path.ends_with(sql_test_main_file) {
		return open_database_named(path, ':memory:', options)
	}

	return open_database(path, options)
}

// sql_test_file_access is the access of each word of the "fs" directive.
const sql_test_file_access = {
	'read_only':  FileAccess.read_only
	'write_only': FileAccess.write_only
	'read_write': FileAccess.read_write
}

// sql_test_files are the files of the "fs" directives, such as
// "fs read_only data/:/r".
// Each path is in the directory of the test. A path that ends with "/" is a
// directory, which the test creates.
fn sql_test_files(directives []string, dir string) ![]FileAlias {
	mut files := []FileAlias{}
	for directive in directives {
		words := directive.split(' ')
		if words.len != 3 || words[1] !in sql_test_file_access {
			panic('bad fs directive: "${directive}"')
		}
		arg := words[2]
		// The name is split from the path first, because os.join_path changes
		// the "/" of the name to a backslash on Windows.
		alias := parse_file_alias(arg, sql_test_file_access[words[1]])!
		file := FileAlias{os.join_path(dir, alias.path), alias.name, alias.access}
		if alias.path.ends_with('/') {
			os.mkdir_all(file.path)!
		}
		files << file
	}

	return files
}

// new_sql_test_conn opens a connection for a test. postgresql registers the
// functions and tables that the server registers for its clients (see the
// "postgresql" directive), so a test has them in all of the modes.
fn new_sql_test_conn(through_server bool, path string, options ConnectionOptions, port int, postgresql bool) !&SQLTestConn {
	if through_server {
		return new_sql_test_client(path, options, port)!
	}

	return &SQLTestConn{
		db: open_sql_test_conn(path, options, postgresql)!
	}
}

// new_sql_test_client connects to the test server, for a test that runs
// through it. It is a separate function because of
// https://github.com/vlang/v/issues/32973 (-autofree).
fn new_sql_test_client(path string, options ConnectionOptions, port int) !&SQLTestConn {
	mut params := []string{}
	if options.page_size != sql_test_page_size {
		params << 'page_size=${options.page_size}'
	}
	for file in options.files {
		params << '${file.access}=${file.path}:${file.name}'
	}
	// A local, because -autofree does not free a call result in an
	// interpolation.
	joined := params.join('&')
	database := if params.len == 0 { path } else { '${path}?${joined}' }

	return &SQLTestConn{
		client: new_pg_test_client(port, database)!
	}
}

fn open_sql_test_conn(path string, options ConnectionOptions, postgresql bool) !&Connection {
	return open_sql_test_conn_paused(path, options, postgresql) or {
		// vsql copies the message, because when it frees err, it also frees
		// the message.
		// A local, because -autofree frees a call result that is an argument
		// of error_with_code (https://github.com/vlang/v/issues/35468).
		text := err.msg()
		msg := text.clone()
		code := err.code()
		drop_error(err)
		return error_with_code(msg, code)
	}
}

// sql_test_error_text is the output of a test for err. It is manualfree, and
// frees its parts, because -autofree does not free a call result in an
// interpolation. msg() of a vsql error returns a copy of the message, but
// msg() of MessageError returns the message itself.
@[manualfree]
fn sql_test_error_text(err IError) string {
	state := sqlstate_from_int(err.code())
	msg := err.msg()
	text := 'error ${state}: ${msg}'
	$if autofree {
		unsafe { state.free() }
	}
	if !is_error_message(err, msg) {
		$if autofree {
			unsafe { msg.free() }
		}
	}
	return text
}

fn open_sql_test_conn_paused(path string, options ConnectionOptions, postgresql bool) !&Connection {
	mut db := open_sql_test_database(path, options)!
	db.now = sql_test_now
	if postgresql {
		db.register_postgresql('') or {
			db.close()
			return err
		}
	}

	return db
}

fn (mut c SQLTestConn) close() {
	if c.closed {
		return
	}
	c.closed = true
	if c.client != unsafe { nil } {
		c.client.close()
		$if autofree {
			unsafe {
				drop_string_map(&c.client.parameters)
				free(c.client.conn)
				free(c.client)
			}
		}
	} else {
		c.db.close()
	}
}

// Then, like an application, it frees the statement and its result.
@[manualfree]
fn (mut c SQLTestConn) run(stmt string, params map[string]Value, show_types bool, show_flags bool) !SQLTestOutput {
	c.statements++
	if c.client != unsafe { nil } {
		return c.client.query(stmt)
	}

	mut output := SQLTestOutput{}
	mut prepared := sql_test_prepare(mut c.db, stmt) or {
		output.error = sql_test_error_text(err)
		drop_error(err)
		return output
	}
	defer {
		prepared.free()
	}
	if show_flags {
		// Locals, because -autofree does not free a temporary value of a chain.
		features := prepared.features()
		joined := features.join(', ')
		output.flags = if joined == '' { '#flags' } else { '#flags ${joined}' }
		// The function is manualfree.
		$if autofree {
			unsafe {
				features.free()
				joined.free()
			}
		}
	}
	mut result := sql_test_execute(mut c.db, mut prepared, params) or {
		output.error = sql_test_error_text(err)
		drop_error(err)
		return output
	}
	defer {
		result.free()
	}

	// Locals, because -autofree does not free a call result in a string
	// interpolation. msg() of a vsql error is a copy (see
	// explain_error_message).
	for i in 0 .. c.db.warnings.len {
		// Borrowed, because the function is manualfree and a copy would leak.
		warning := unsafe { &c.db.warnings[i] }
		code := sqlstate_from_int(warning.code())
		msg := warning.msg()
		output.warnings << 'warning ${code}: ${msg}'
		$if autofree {
			unsafe {
				code.free()
				if is_vsql_error(*warning) && !is_error_message(*warning, msg) {
					msg.free()
				}
			}
		}
	}

	output.msg = result.msg.clone()

	for row in result {
		// A builder, an index and frees, because the function is manualfree,
		// and -autofree copies each value of a for loop.
		mut sb := strings.new_builder(64)
		for i in 0 .. result.columns.len {
			col := unsafe { &result.columns[i] }
			mut value := row.get_column(col)!
			check_sql_test_getters(row, col, value)!
			text := value.str()
			sb.write_string(col.name.sub_entity_name)
			sb.write_string(': ')
			sb.write_string(text)
			sb.write_u8(` `)
			$if autofree {
				unsafe { text.free() }
			}
			if show_types {
				typ := value.typ.str()
				sb.write_u8(`(`)
				sb.write_string(typ)
				sb.write_string(') ')
				$if autofree {
					unsafe { typ.free() }
				}
			}
			$if autofree {
				unsafe { value.free() }
			}
		}
		line := builder_string(mut sb)
		output.rows << line.trim_space()
		$if autofree {
			unsafe {
				line.free()
				sb.free()
			}
		}
	}

	return output
}

// check_sql_test_getters returns an error if a getter of a row (which an
// application uses) does not return the value of the column.
fn check_sql_test_getters(row Row, col Column, value Value) ! {
	name := if col.name.custom_id != '' { col.name.custom_id } else { col.name.sub_entity_name }
	// Locals, because -autofree does not free a call result in an expression.
	text := value.str()
	got := row.get_string(name)!
	if row.get_null(name)! != value.is_null || got != text {
		return error('getters of ${name} are not ${text}')
	}
	if value.typ.uses_int() && row.get_int(name)! != int(value.int_value()) {
		return error('get_int(${name}) is not ${text}')
	}
	if value.typ.uses_f64() && !math.is_nan(value.f64_value())
		&& row.get_f64(name)! != value.f64_value() {
		return error('get_f64(${name}) is not ${text}')
	}
	if value.typ.typ == .is_boolean && row.get_bool(name)! != value.bool_value() {
		return error('get_bool(${name}) is not ${text}')
	}
}

// sql_error_line is the "error SQLSTATE: message" line of err. The parts are
// locals, because -autofree does not free a call result in an interpolation.
fn sql_error_line(err IError) string {
	code := sqlstate_from_int(err.code())
	msg := err.msg()
	return 'error ${code}: ${msg}\n'
}
