// calibrate-costs.v finds the weight of each kind of work of a step (see
// StepWork in vsql/explain.v), so that the weighted sum of the work of a step
// (ACTUAL_COST in VSQL.LAST_EXPLAIN) is like its time. It runs queries that
// each do mostly one kind of work, on tables of different sizes, and fits the
// time of each step to its work with non-negative least squares.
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

// features are the columns of VSQL.LAST_EXPLAIN that the cost uses, in the
// order of CostWeights (see vsql/cost_weights.v).
const features = ['ACTUAL_ROWS', 'ACTUAL_LOOPS', 'ACTUAL_ROWS_READ', 'ACTUAL_PAGES_READ',
	'ACTUAL_EVALUATIONS', 'ACTUAL_HASH_PROBES']

// The last feature is sort_comparisons, which is calculated from OPERATOR,
// ACTUAL_ROWS and ACTUAL_LOOPS.

// field_names are the fields of CostWeights, in the order of features, then
// sort_comparisons.
const field_names = ['rows', 'loops', 'rows_read', 'pages_read', 'evaluations', 'hash_probes',
	'sort_comparisons']

const sizes = [2000, 10000, 40000]

// repeats is the number of times that each query runs. The time of each step
// is the median of these.
const repeats = 7

// min_time_ms is the shortest time of a step that is used. The time of a
// shorter step is mostly the time of the clock.
const min_time_ms = 0.05

// A Sample is one step of a query: its work and its median time.
struct Sample {
	query    string
	step     int
	operator string
	work     []f64
	time_ms  f64
}

fn main() {
	mut samples := []Sample{}
	for size in sizes {
		samples << run_size(size) or { panic(err) }
	}
	samples = samples.filter(it.time_ms >= min_time_ms)

	// Each sample is divided by its time, so the fit is of the relative error.
	// A long step then counts the same as a short step.
	mut a := [][]f64{}
	mut b := []f64{}
	for sample in samples {
		a << sample.work.map(it / sample.time_ms)
		b << 1.0
	}
	weights_ms := nnls(a, b)

	// The weight of a row read is 1.
	scale := weights_ms[2]
	if scale <= 0 {
		panic('the weight of a row read is 0, so the weights cannot be relative to it')
	}
	weights := weights_ms.map(it / scale)

	println('Weights (a row read is 1, which is ${scale * 1e6:.1f} ns):')
	for i, name in field_names {
		println('  ${name:-24} ${weights[i]:12.4f}')
	}

	// ratio is the time of a step divided by the time that the weights
	// predict. It is more than 1 for a step that does work that is not
	// counted.
	println('')
	println('Steps with the worst fit (time / predicted time), of ${samples.len}:')
	mut ratios := []f64{}
	mut order := []int{len: samples.len, init: index}
	for sample in samples {
		mut predicted := 0.0
		for i, w in sample.work {
			predicted += w * weights_ms[i]
		}
		ratios << if predicted > 0 { sample.time_ms / predicted } else { math.inf(1) }
	}
	within := fn [ratios] (factor f64) int {
		return ratios.filter(it <= factor && it >= 1 / factor).len
	}
	println('  within 1.5x: ${within(1.5)}, within 2x: ${within(2)}, within 4x: ${within(4)}')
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
		sample := samples[i]
		println('  ${ratios[i]:6.2f}  ${sample.time_ms:8.3f} ms  step ${sample.step} ${sample.operator:-16} ${sample.query}')
	}

	if os.getenv('WRITE') != '' {
		write_weights(weights, scale)!
		println('')
		println('Wrote vsql/cost_weights.v')
	}
}

// run_size makes the tables with size rows, and returns the samples of each
// query.
fn run_size(size int) ![]Sample {
	mut db := vsql.open(':memory:')!
	setup := [
		'CREATE TABLE ints (id INTEGER PRIMARY KEY, a INTEGER, b INTEGER)',
		'INSERT INTO ints (id, a, b) SELECT n, MOD(n * 7919, ${size}), MOD(n, 100) FROM GENERATE_SERIES(1, ${size}) AS g (n)',
		'CREATE TABLE others (id INTEGER PRIMARY KEY, d DOUBLE PRECISION, x NUMERIC(12, 2), s VARCHAR(40), dt DATE)',
		"INSERT INTO others (id, d, x, s, dt) SELECT n, CAST(MOD(n * 7919, ${size}) AS DOUBLE PRECISION), CAST(MOD(n * 7919, ${size}) AS NUMERIC(12, 2)) / 3, LPAD(CAST(MOD(n * 7919, ${size}) AS VARCHAR(20)), 30, 'x'), DATE '2000-01-01' + CAST(MOD(n * 7919, ${size}) AS INTERVAL DAY(5)) FROM GENERATE_SERIES(1, ${size}) AS g (n)",
		'CREATE TABLE wide (id INTEGER PRIMARY KEY, w VARCHAR(400))',
		"INSERT INTO wide (id, w) SELECT n, LPAD(CAST(n AS VARCHAR(20)), 400, 'x') FROM GENERATE_SERIES(1, ${size / 4}) AS g (n)",
		'CREATE TABLE small (id INTEGER PRIMARY KEY)',
		'INSERT INTO small (id) SELECT n * 3 FROM GENERATE_SERIES(1, ${size / 10}) AS g (n)',
	]
	for sql in setup {
		db.query(sql)!
	}

	half := size / 2
	queries := [
		'SELECT COUNT(*) FROM ints',
		'SELECT COUNT(*) FROM wide',
		'SELECT COUNT(*) FROM ints WHERE id <= ${half}',
		'SELECT COUNT(*) FROM ints WHERE a > ${half}',
		'SELECT COUNT(*) FROM others WHERE d > ${half}',
		'SELECT COUNT(*) FROM others WHERE x > ${half / 3}',
		"SELECT COUNT(*) FROM others WHERE s > 'xxxxxxxxxxxxxxxxxxxxxxxxx${half}'",
		"SELECT COUNT(*) FROM others WHERE dt > DATE '2000-01-01' + CAST(${half} AS INTERVAL DAY(5))",
		'SELECT a + b * 2, a - b FROM ints',
		'SELECT a FROM ints ORDER BY a',
		'SELECT d FROM others ORDER BY d',
		'SELECT x FROM others ORDER BY x',
		'SELECT s FROM others ORDER BY s',
		'SELECT dt FROM others ORDER BY dt',
		'SELECT b, COUNT(*) FROM ints GROUP BY b',
		'SELECT a, COUNT(*) FROM ints GROUP BY a',
		'SELECT DISTINCT b FROM ints',
		'SELECT COUNT(*) FROM ints AS p JOIN others AS q ON p.a = q.id',
		'SELECT COUNT(*) FROM small JOIN ints ON ints.id = small.id',
	]

	mut samples := []Sample{}
	for query in queries {
		mut times := [][]f64{}
		mut last := []vsql.Row{}
		for _ in 0 .. repeats {
			db.query(query)!
			last = []vsql.Row{}
			for row in db.query('SELECT * FROM vsql.last_explain ORDER BY step')! {
				last << row
			}
			for i, row in last {
				if times.len <= i {
					times << []f64{}
				}
				// ACTUAL_TIME is in seconds.
				times[i] << if row.get_null('ACTUAL_TIME')! {
					0.0
				} else {
					row.get_f64('ACTUAL_TIME')! * 1000
				}
			}
		}
		for i, row in last {
			if row.get_null('ACTUAL_LOOPS')! {
				continue
			}
			mut work := []f64{}
			for feature in features {
				work << f64(row.get_int(feature)!)
			}
			operator := row.get_string('OPERATOR')!
			work << sort_comparisons(operator, u64(row.get_int('ACTUAL_ROWS')!), u64(row.get_int('ACTUAL_LOOPS')!))
			samples << Sample{
				query:    '${query} (${size} rows)'
				step:     row.get_int('STEP')!
				operator: operator
				work:     work
				time_ms:  median(times[i])
			}
		}
	}
	db.close()

	return samples
}

fn median(values []f64) f64 {
	mut sorted := values.clone()
	sorted.sort()
	return sorted[sorted.len / 2]
}

// nnls returns the x >= 0 for which a * x is nearest to b (the least squares),
// with the active set method of Lawson and Hanson.
fn nnls(a [][]f64, b []f64) []f64 {
	n := a[0].len
	mut x := []f64{len: n}
	mut passive := []bool{len: n}
	for _ in 0 .. 3 * n {
		w := gradient(a, b, x)
		mut best := -1
		for j in 0 .. n {
			if !passive[j] && w[j] > 1e-12 && (best < 0 || w[j] > w[best]) {
				best = j
			}
		}
		if best < 0 {
			break
		}
		passive[best] = true
		for _ in 0 .. 3 * n {
			z := least_squares(a, b, passive)
			mut all_positive := true
			for j in 0 .. n {
				if passive[j] && z[j] <= 0 {
					all_positive = false
				}
			}
			if all_positive {
				x = z.clone()
				break
			}
			// Move from x toward z until a weight is 0, then leave it out.
			mut alpha := 1.0
			for j in 0 .. n {
				if passive[j] && z[j] <= 0 {
					alpha = math.min(alpha, x[j] / (x[j] - z[j]))
				}
			}
			for j in 0 .. n {
				x[j] += alpha * (z[j] - x[j])
				if passive[j] && x[j] <= 1e-15 {
					passive[j] = false
					x[j] = 0
				}
			}
		}
	}

	return x
}

// gradient is the negative gradient of the squared error of a * x - b.
fn gradient(a [][]f64, b []f64, x []f64) []f64 {
	n := x.len
	mut w := []f64{len: n}
	for i, row in a {
		mut r := b[i]
		for j in 0 .. n {
			r -= row[j] * x[j]
		}
		for j in 0 .. n {
			w[j] += row[j] * r
		}
	}

	return w
}

// least_squares solves the least squares with only the columns of a that are
// passive (the others are 0), with the normal equations.
fn least_squares(a [][]f64, b []f64, passive []bool) []f64 {
	mut columns := []int{}
	for j, p in passive {
		if p {
			columns << j
		}
	}
	k := columns.len
	mut m := [][]f64{len: k, init: []f64{len: k + 1}}
	for i, row in a {
		for p in 0 .. k {
			for q in 0 .. k {
				m[p][q] += row[columns[p]] * row[columns[q]]
			}
			m[p][k] += row[columns[p]] * b[i]
		}
	}
	// A very small ridge keeps it solvable when two columns are the same.
	for p in 0 .. k {
		m[p][p] += 1e-9 * (m[p][p] + 1)
	}
	// Gaussian elimination with partial pivoting.
	for p in 0 .. k {
		mut pivot := p
		for r in p + 1 .. k {
			if math.abs(m[r][p]) > math.abs(m[pivot][p]) {
				pivot = r
			}
		}
		m[p], m[pivot] = m[pivot], m[p]
		for r in 0 .. k {
			if r != p {
				f := m[r][p] / m[p][p]
				for c in p .. k + 1 {
					m[r][c] -= f * m[p][c]
				}
			}
		}
	}
	mut z := []f64{len: passive.len}
	for p in 0 .. k {
		z[columns[p]] = m[p][k] / m[p][p]
	}

	return z
}

fn write_weights(weights []f64, scale f64) ! {
	mut lines := [
		'// cost_weights.v is made by scripts/calibrate-costs.v (make calibrate-costs',
		'// WRITE=1). Do not change it by hand.',
		'module vsql',
		'',
		'// cost_weights are the weights of the work of a step, for ACTUAL_COST (see',
		'// CostWeights). A row read is 1, which took ${scale * 1e6:.1f} nanoseconds.',
		'const cost_weights = CostWeights{',
	]
	for i, name in field_names {
		lines << '\t${name}: ${weights[i]:.6f}'
	}
	lines << '}'
	os.write_file('vsql/cost_weights.v', lines.join('\n') + '\n')!
}

// sort_comparisons is a copy of sort_comparisons in vsql/explain.v.
fn sort_comparisons(operator string, rows u64, loops u64) f64 {
	// A sort of 0 or 1 rows does not compare.
	if operator !in ['SORT', 'HASH_AGGREGATE'] || rows < 2 * loops {
		return 0
	}
	n := f64(rows) / f64(loops)

	return f64(loops) * n * math.log2(n)
}
