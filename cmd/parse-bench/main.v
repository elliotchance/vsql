// parse-bench is the parse-only benchmark, see "make parse-bench". It must be
// built with "-d parsebench" (see vsql/parse_bench_d_parsebench.v).
module main

import os
import vsql

fn main() {
	rounds := if os.args.len > 1 { os.args[1].int() } else { 20 }
	dir := if os.args.len > 2 { os.args[2] } else { 'tests' }
	stmts := vsql.parse_bench_statements(dir) or { panic(err) }
	println('${stmts.len} statements from ${dir}/*.sql, ${rounds} rounds')
	println('${'phase':-28} ${'stmts':>6} ${'ns/stmt':>10} ${'bytes/stmt':>11}')
	for r in vsql.parse_bench(stmts, rounds) {
		if r.statements == 0 {
			continue
		}
		println('${r.name:-28} ${r.statements:6} ${r.ns_per_statement():10.0f} ${r.bytes_per_statement():11.0f}')
	}
}
