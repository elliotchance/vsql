// calibrate-costs.v finds the default weights of the work of a step (see
// CostWeights in vsql/explain.v) with SET COSTS ALL TO CALIBRATED in memory
// (see vsql/cost_calibration.v). It prints the weights, and the steps whose
// time is far from their cost (from VSQL.LAST_CALIBRATION).
//
// The weights are relative: the weight of a row that a step read is 1. Thus,
// they are almost the same on a different computer, but they can change when
// vsql changes. Run it after a change that makes some work faster or slower:
//
//   make calibrate-costs            # print the weights and the worst fits
//   make calibrate-costs WRITE=1    # also write vsql/cost_weights.v
//
// A step whose time is much more than its cost does work that is not counted.
// The report shows these steps first.
module main

import math
import os
import vsql

fn main() {
	mut db := vsql.open(':memory:')!
	db.query('SET COSTS ALL TO CALIBRATED')!

	mut names := []string{}
	mut weights := []f64{}
	for row in db.query('SELECT name, weight FROM vsql.costs')! {
		names << row.get_string('NAME')!.to_lower()
		weights << row.get_f64('WEIGHT')!
	}

	// ratio is the time of a step divided by the time that the weights
	// predict. It is more than 1 for a step that does work that is not
	// counted.
	mut lines := []string{}
	mut ratios := []f64{}
	mut row_read_ns := 0.0
	for row in db.query('SELECT * FROM vsql.last_calibration')! {
		time_ms := row.get_f64('ACTUAL_TIME')! * 1000
		predicted_ms := row.get_f64('PREDICTED_TIME')! * 1000
		cost := row.get_f64('ACTUAL_COST')!
		if cost > 0 {
			row_read_ns = predicted_ms / cost * 1e6
		}
		ratios << if predicted_ms > 0 { time_ms / predicted_ms } else { math.inf(1) }
		lines << '${time_ms:8.3f} ms  step ${row.get_int('STEP')!} ${row.get_string('OPERATOR')!:-16} ${row.get_string('QUERY')!} (${row.get_int('TABLE_ROWS')!} rows)'
	}

	println('Weights (a row read is 1, which is ${row_read_ns:.1f} ns):')
	for i, name in names {
		println('  ${name:-24} ${weights[i]:12.4f}')
	}

	println('')
	println('Steps with the worst fit (time / predicted time), of ${ratios.len}:')
	within := fn [ratios] (factor f64) int {
		return ratios.filter(it <= factor && it >= 1 / factor).len
	}
	println('  within 1.5x: ${within(1.5)}, within 2x: ${within(2)}, within 4x: ${within(4)}')
	mut order := []int{len: ratios.len, init: index}
	order.sort_with_compare(fn [ratios] (x &int, y &int) int {
		dx := math.abs(math.log(ratios[*x]))
		dy := math.abs(math.log(ratios[*y]))
		return if dx > dy {
			-1
		} else if dx < dy {
			1
		} else {
			0
		}
	})
	for i in order[..math.min(15, order.len)] {
		println('  ${ratios[i]:6.2f}  ${lines[i]}')
	}

	if os.getenv('WRITE') != '' {
		write_weights(names, weights, row_read_ns)!
		println('')
		println('Wrote vsql/cost_weights.v')
	}
}

fn write_weights(names []string, weights []f64, row_read_ns f64) ! {
	mut lines := [
		'// cost_weights.v is made by scripts/calibrate-costs.v (make calibrate-costs',
		'// WRITE=1). Do not change it by hand.',
		'module vsql',
		'',
		'// default_cost_weights are the weights of the work of a step that a new',
		'// catalog starts with, and that SET COSTS ... TO DEFAULT puts back (see',
		'// CostWeights). A row read is 1, which took ${row_read_ns:.1f} nanoseconds.',
		'const default_cost_weights = CostWeights{',
	]
	for i, name in names {
		lines << '\t${name}: ${weights[i]:.6f}'
	}
	lines << '}'
	os.write_file('vsql/cost_weights.v', lines.join('\n') + '\n')!
}
