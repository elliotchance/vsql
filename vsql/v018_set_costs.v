// v018_set_costs.v contains SET COSTS, which is not part of the standard. It
// changes the weights of the work of a step (see CostWeights) that the current
// catalog keeps:
//
//   SET COSTS <ref> TO <value> [ , <ref> TO <value> ]...
//
//   <ref>   ::= <name> [ , <name> ]... | ALL
//   <value> ::= <value specification> | DEFAULT | CALIBRATED
//
// Each name is one of cost_weight_names. COSTS, CALIBRATED and the names are
// not key words. A list of names always ends with TO, so a comma after a value
// starts the next <ref>. vsql changes the weights in the order of the
// statement, so a later <ref> can change a weight again.
//
// Each weight is a Cost Object (see "Cost Object" in docs/file-format.rst).
// A new catalog has an object for each weight (see init_catalog). A catalog
// that an older version of vsql made has none, until SET COSTS changes them.
// Until then, it has the default weights (see default_cost_weights).
module vsql

import time

// cost_weight_names are the names of the weights, in the order of the fields
// of CostWeights.
const cost_weight_names = ['ROW', 'LOOP', 'ROW_READ', 'PAGE_READ', 'EVALUATION', 'HASH_PROBE',
	'SORT_COMPARISON']

// cost_unit_name is the weight that the others are relative to. It is always
// 1, so a number cannot change it.
const cost_unit_name = 'ROW_READ'

// CostSource is what set a weight (the SOURCE column of VSQL.COSTS).
enum CostSource as u8 {
	// is_default is the default weight (see default_cost_weights).
	is_default
	// is_set is a number of a SET COSTS.
	is_set
	// is_calibrated is a weight that vsql measured on this computer (see
	// calibrate_costs).
	is_calibrated
}

fn (s CostSource) str() string {
	return match s {
		.is_default { 'DEFAULT' }
		.is_set { 'SET' }
		.is_calibrated { 'CALIBRATED' }
	}
}

// A CostWeight is one weight of a catalog (a row of VSQL.COSTS).
struct CostWeight {
	name   string
	weight f64
	source CostSource
	// changed_at is the time of the SET COSTS that changed it, in microseconds
	// since 1970-01-01 00:00:00 UTC. It is 0 for a weight that the file does not
	// have.
	changed_at i64
}

// bytes is the value of the Cost Object of the weight.
fn (w CostWeight) bytes() []u8 {
	mut b := new_empty_bytes()
	b.write_f64(w.weight)
	b.write_u8(u8(w.source))
	b.write_i64(w.changed_at)

	return b.bytes()
}

fn new_cost_weight_from_bytes(name string, data []u8) CostWeight {
	mut b := new_bytes(data)
	weight := b.read_f64()
	source := unsafe { CostSource(b.read_u8()) }

	return CostWeight{name, weight, source, b.read_i64()}
}

// CostValueKind is the kind of value of a <ref>.
enum CostValueKind {
	number
	default_weight
	calibrated
}

// A CostAssignment is one "<ref> TO <value>" of SET COSTS.
struct CostAssignment {
	// names are the weights, which are all of them for ALL.
	names []string
	kind  CostValueKind
	// value is the number, only for a kind of number.
	value ?ValueSpecification
}

struct SetCostsStatement {
	assignments []CostAssignment
}

fn (stmt SetCostsStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// vsql checks each number before it changes a weight, and calibrates
	// once, before it locks the file.
	mut numbers := []f64{len: stmt.assignments.len}
	mut calibrate := false
	for i, assignment in stmt.assignments {
		if value := assignment.value {
			numbers[i] = cost_weight_value(mut conn, params, value)!
		}
		calibrate = calibrate || assignment.kind == .calibrated
	}
	mut calibrated := []f64{}
	if calibrate {
		calibration := conn.calibrate_costs()!
		calibrated = calibration.weights
		conn.last_calibration = calibration.rows()
	}

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut catalog := conn.catalog()
	mut weights := catalog.storage.cost_weights()!
	now, _ := conn.now()
	changed_at := now.unix_micro()
	defaults := default_cost_weights.values()
	mut changed := []string{}
	// Indexes and references, because -autofree copies each element of a
	// for-in loop, and does not free the copy of a name.
	for i in 0 .. stmt.assignments.len {
		assignment := unsafe { &stmt.assignments[i] }
		for k in 0 .. assignment.names.len {
			name := unsafe { &assignment.names[k] }
			j := cost_weight_names.index(*name)
			// -autofree frees the old value of the element when it is
			// assigned.
			weights.weights[j] = match assignment.kind {
				.number { CostWeight{(*name).clone(), numbers[i], .is_set, changed_at} }
				.default_weight {
					CostWeight{(*name).clone(), defaults[j], .is_default, changed_at}
				}
				.calibrated {
					CostWeight{(*name).clone(), calibrated[j], .is_calibrated, changed_at}
				}
			}
			if *name !in changed {
				changed << (*name).clone()
			}
		}
	}
	// An index, because -autofree copies each element of a for-in loop, and
	// does not free the copy that is an argument.
	for i in 0 .. weights.weights.len {
		weight := unsafe { &weights.weights[i] }
		if weight.name in changed {
			catalog.storage.set_cost_weight(weight)!
		}
	}

	return new_result_msg('SET COSTS ${changed.len}', elapsed_parse, t.elapsed())
}

fn (stmt SetCostsStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SET COSTS')
}

// cost_weight_value is the number of a <ref>, which must be a number that is
// not negative.
fn cost_weight_value(mut conn Connection, params map[string]Value, value ValueSpecification) !f64 {
	mut c := Compiler{
		conn:   conn
		params: params
	}
	compiled := c.compile_typed(value, new_type('DOUBLE PRECISION', 0, 0))!
	if !compiled.typ.typ.is_number() {
		return sqlstate_42804('for SET COSTS', 'number', compiled.typ.str())
	}
	v := compiled.eval(mut conn, Row{}, params)!
	if v.is_null {
		return sqlstate_22004('a weight of SET COSTS cannot be NULL')
	}
	weight := v.as_f64()!
	if weight < 0 {
		return sqlstate_22023('a weight of SET COSTS cannot be negative: ${weight}')
	}

	return weight
}

// CatalogCosts are the weights of a catalog, in the order of
// cost_weight_names.
struct CatalogCosts {
mut:
	weights []CostWeight
}

// weights are the values of the weights, for ACTUAL_COST.
fn (c CatalogCosts) weights() CostWeights {
	// A local, because -autofree does not free a call result that is an
	// argument.
	values := c.weights.map(it.weight)
	return new_cost_weights(values)
}

// cost_weights returns the weights of the catalog that the current
// transaction can see. A weight that the file does not have is the default.
fn (mut f Storage) cost_weights() !CatalogCosts {
	defaults := default_cost_weights.values()
	mut costs := CatalogCosts{}
	// Each weight has its own copy of its name, because the caller can free
	// it (see SetCostsStatement.execute). An index loop, because -autofree
	// frees the copy of a for-in loop.
	for i in 0 .. cost_weight_names.len {
		costs.weights << CostWeight{
			name:   cost_weight_names[i].clone()
			weight: defaults[i]
			source: .is_default
		}
	}
	for object in f.read_objects('C'.bytes(), 'D'.bytes())! {
		name := object.key[1..].bytestr()
		// A newer version of vsql can have more weights, which this version
		// does not use.
		i := cost_weight_names.index(name)
		if i >= 0 {
			costs.weights[i] = new_cost_weight_from_bytes(name, object.value)
		}
	}

	return costs
}

// set_cost_weight replaces a weight of the catalog (its Cost Object) in the
// current transaction.
fn (mut f Storage) set_cost_weight(weight &CostWeight) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// Two transactions cannot change the same weight at the same time (see
	// check_concurrent_name).
	key := 'C${weight.name}'.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on cost ${weight.name}')
	}
	value := weight.bytes()
	object := new_page_object(key, f.transaction_id, 0, value)
	f.btree.update(object)!
}

// set_costs_statement is SET COSTS, which is flagged with V018-01.
fn (mut p Parser) set_costs_statement() !Stmt {
	p.expect(token_set)!
	p.pos++
	p.flag(vsql_set_costs)

	mut assignments := []CostAssignment{}
	for {
		mut names := []string{}
		all := p.accept(token_all)
		if all {
			names = cost_weight_names.clone()
		} else {
			for {
				names << p.cost_weight_name()!
				if !p.accept(token_operator_comma) {
					break
				}
			}
		}
		p.expect(token_to)!

		if p.accept(token_default) {
			assignments << CostAssignment{names, .default_weight, none}
		} else if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'CALIBRATED') {
			p.pos++
			assignments << CostAssignment{names, .calibrated, none}
		} else {
			// Each weight is relative to ROW_READ, which is always 1.
			if all || cost_unit_name in names {
				return sqlstate_22023('${if all { 'ALL' } else { cost_unit_name }} can only be set to DEFAULT or CALIBRATED')
			}
			// A local, because -autofree does not free the fields of a struct
			// when a later field fails.
			weight := p.value_specification()!
			assignments << CostAssignment{names, .number, weight}
		}

		if !p.accept(token_operator_comma) {
			break
		}
	}

	return Stmt(SetCostsStatement{assignments})
}

// cost_weight_name is the name of a weight (see cost_weight_names), in any
// case. ROW is a key word, the others are not.
fn (mut p Parser) cost_weight_name() !string {
	if p.accept(token_row) {
		return 'ROW'
	}
	if p.peek() != token_literal_identifier {
		return unhandled()
	}
	token := p.tokens[p.pos]
	for name in cost_weight_names {
		if token.is_word(p.text, name) {
			p.pos++
			return name
		}
	}

	// A local, because -autofree does not free a slice in an interpolation.
	name := p.text[token.start..token.end]
	return sqlstate_22023('unknown cost: ${name}')
}
