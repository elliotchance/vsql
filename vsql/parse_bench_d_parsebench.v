module vsql

// parse_bench_d_parsebench.v is the parse-only benchmark (see "make
// parse-bench" and cmd/parse-bench). It times the lexer and the parser on every
// statement of the SQL tests (tests/*.sql), without running them. This file is
// only compiled with "-d parsebench", so it isn't part of the module otherwise,
// and it's left out of the coverage.

import os
import time

// ParseBenchResult is how long one phase of the benchmark took for all of its
// statements, each parsed rounds times, and how much it allocated.
pub struct ParseBenchResult {
pub:
	name       string
	statements int
	rounds     int
	elapsed    time.Duration
	allocated  u64
}

// ns_per_statement is the average time for one statement.
pub fn (r ParseBenchResult) ns_per_statement() f64 {
	return f64(r.elapsed.nanoseconds()) / f64(r.statements * r.rounds)
}

// bytes_per_statement is the average number of bytes allocated for one
// statement.
pub fn (r ParseBenchResult) bytes_per_statement() f64 {
	return f64(r.allocated) / f64(r.statements * r.rounds)
}

// parse_bench_statements reads every statement of the SQL test files in dir.
// It's simpler than the SQL tests (see get_tests): a line that starts with "--"
// or "/*" is skipped, and any other lines are put together until one ends with
// a semicolon.
pub fn parse_bench_statements(dir string) ![]string {
	mut stmts := []string{}
	mut paths := os.walk_ext(dir, 'sql')
	paths.sort()
	for path in paths {
		mut stmt := ''
		for line in os.read_lines(path)! {
			if line == '' || line.starts_with('--') || line.starts_with('/*') {
				continue
			}
			stmt += if stmt == '' { line } else { '\n${line}' }
			if line.ends_with(';') {
				stmts << stmt
				stmt = ''
			}
		}
	}

	return stmts
}

// parse_bench runs the benchmark on stmts, each one rounds times. The
// statements that are a syntax error (or can't be tokenized) are timed on their
// own, since making the error message parses the statement again (see
// describe_syntax_error).
pub fn parse_bench(stmts []string, rounds int) []ParseBenchResult {
	mut ok := []string{}
	mut failed := []string{}
	mut stack := []YYSymType{}
	for stmt in stmts {
		parse_sql(stmt, mut stack) or {
			failed << stmt
			continue
		}
		ok << stmt
	}

	mut tokens := [][]Token{}
	for stmt in ok {
		// The parser is given the tokens after EXPLAIN, the same as parse_sql. It's
		// found from the text so that this doesn't depend on what a Token has.
		t, _ := tokenize_with_features(stmt) or { panic(err) }
		if stmt.trim_space().to_upper().starts_with('EXPLAIN ') {
			tokens << t[1..].clone()
		} else {
			tokens << t
		}
	}

	mut results := []ParseBenchResult{}

	mut start, mut bytes := parse_bench_start()
	for _ in 0 .. rounds {
		for stmt in ok {
			tokenize_with_features(stmt) or { panic(err) }
		}
	}
	results << parse_bench_result('lex', ok.len, rounds, start, bytes)

	start, bytes = parse_bench_start()
	for _ in 0 .. rounds {
		for i, stmt in ok {
			parse_statement(tokens[i], stmt, stmt, mut stack) or { panic(err) }
		}
	}
	results << parse_bench_result('parse (tokens given)', ok.len, rounds, start, bytes)

	start, bytes = parse_bench_start()
	for _ in 0 .. rounds {
		for stmt in ok {
			parse_sql(stmt, mut stack) or { panic(err) }
		}
	}
	results << parse_bench_result('lex + parse (parse_sql)', ok.len, rounds, start, bytes)

	start, bytes = parse_bench_start()
	for _ in 0 .. rounds {
		for stmt in failed {
			parse_sql(stmt, mut stack) or { continue }
		}
	}
	results << parse_bench_result('syntax errors (parse_sql)', failed.len, rounds, start,
		bytes)

	return results
}

fn parse_bench_start() (time.Time, u64) {
	return time.now(), u64(gc_heap_usage().total_bytes)
}

fn parse_bench_result(name string, statements int, rounds int, start time.Time, bytes u64) ParseBenchResult {
	return ParseBenchResult{
		name:       name
		statements: statements
		rounds:     rounds
		elapsed:    time.since(start)
		allocated:  u64(gc_heap_usage().total_bytes) - bytes
	}
}
