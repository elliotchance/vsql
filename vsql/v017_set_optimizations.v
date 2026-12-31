// v017_set_optimizations.v contains SET OPTIMIZATIONS, which is not part of the
// standard. It turns the query optimizations (see query_optimizations.v) off
// and on again for the connection:
//
//   SET OPTIMIZATIONS { ENABLE | DISABLE } { ALL | <value specification> }
//
// The value is a character string of codes separated by commas, such as
// 'Q301-01, Q401'. A group (such as Q401) or an area (such as Q4) is each code
// in it. DISABLE adds the codes to the codes that are off, and ENABLE removes
// them. ALL is each code.
//
// The planner checks if an optimization is on before it uses it (see
// Connection.optimization_enabled). Without it, the planner makes the plan that
// it makes when the optimization cannot be used. The result is the same,
// except for what the docs of the optimization say.
module vsql

import time

struct SetOptimizationsStatement {
	enable bool
	// codes is none for ALL.
	codes ?ValueSpecification
}

fn (stmt SetOptimizationsStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	mut codes := []string{}
	if value := stmt.codes {
		codes = optimization_codes(value.setting_string(mut conn, params, 'SET OPTIMIZATIONS')!)!
	} else {
		codes = optimization_codes('ALL')!
	}

	conn.set_optimizations(codes, stmt.enable)

	return new_result_msg('SET OPTIMIZATIONS 1', elapsed_parse, t.elapsed())
}

fn (stmt SetOptimizationsStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SET OPTIMIZATIONS')
}

// setting_string is the character string of the value of a statement, such as
// SET OPTIMIZATIONS. A different type or NULL is an error.
fn (value ValueSpecification) setting_string(mut conn Connection, params map[string]Value, statement string) !string {
	mut c := Compiler{
		conn:   conn
		params: params
	}
	compiled := value.compile(mut c)!
	v := compiled.eval(mut conn, Row{}, map[string]Value{})!
	if !v.typ.typ.is_string() {
		return sqlstate_42804('for ${statement}', 'character string', v.typ.str())
	}
	if v.is_null {
		return sqlstate_22004('${statement} cannot be NULL')
	}

	return v.string_value()
}

// set_optimizations turns each code off, or on again if enable is true.
fn (mut conn Connection) set_optimizations(codes []string, enable bool) {
	for code in codes {
		if enable {
			conn.disabled_optimizations.delete(code)
		} else {
			conn.disabled_optimizations[code] = true
		}
	}
}

// optimization_enabled is true if the query optimization code (such as
// Q301-01) is on. Each optimization is on, until SET OPTIMIZATIONS or
// ConnectionOptions.disabled_optimizations turns it off.
@[inline]
fn (conn &Connection) optimization_enabled(code string) bool {
	return conn.disabled_optimizations.len == 0 || code !in conn.disabled_optimizations
}

// disabled_optimizations_key identifies the optimizations that are off, for the
// key of a kept plan (see plan_cache_key). It is empty when they are all on.
fn (conn &Connection) disabled_optimizations_key() string {
	mut codes := conn.disabled_optimizations.keys()
	codes.sort()

	return codes.join(',')
}

// optimization_codes are the codes of the optimizations (each QXXX-YY) in text,
// which has codes separated by commas. A code can also be a group (such as
// Q301), an area (such as Q3) or ALL. The case of the letters, and spaces
// around a code, do not matter. An empty code is not an error, so '' has no
// codes. A code that is not one of these is an error. It is a list of the
// codes that vsql knows, so a code that is retired (see query_optimizations)
// is not an error.
fn optimization_codes(text string) ![]string {
	mut codes := []string{}
	for part in text.split(',') {
		name := part.trim_space().to_upper()
		if name == '' {
			continue
		}
		mut found := false
		for optimization in query_optimizations {
			code := optimization.code
			if !code.contains('-') {
				continue
			}
			if name == 'ALL' || code == name || code.starts_with(name + '-')
				|| (name.len == 2 && code.starts_with(name)) {
				found = true
				if code !in codes {
					codes << code
				}
			}
		}
		if !found {
			return sqlstate_22023('unknown query optimization: ${part.trim_space()}')
		}
	}

	return codes
}

// set_optimizations_statement is SET OPTIMIZATIONS, which is flagged with
// V017-01. OPTIMIZATIONS, ENABLE and DISABLE are not key words.
fn (mut p Parser) set_optimizations_statement() !Stmt {
	p.expect(token_set)!
	p.pos++
	p.flag(vsql_set_optimizations)

	mut enable := false
	if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'ENABLE') {
		enable = true
	} else if p.pos >= p.tokens.len || !p.tokens[p.pos].is_word(p.text, 'DISABLE') {
		return sqlstate_42601('SET OPTIMIZATIONS must be followed by ENABLE or DISABLE')
	}
	p.pos++

	if p.accept(token_all) {
		return Stmt(SetOptimizationsStatement{
			enable: enable
		})
	}

	return Stmt(SetOptimizationsStatement{
		enable: enable
		codes:  p.value_specification()!
	})
}
