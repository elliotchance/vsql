// cost_calibration.v finds the weights of the work of a step (see CostWeights)
// on this computer, for SET COSTS ... TO CALIBRATED. It runs queries on tables
// of different sizes, and each query does mostly one kind of work. Then it fits
// the time of each step to its work with non-negative least squares.
//
// The weights are relative: the weight of a row that a step read is 1. Thus,
// they are almost the same on a different computer, except for a page read,
// which depends on the disk. vsql makes the tables in a new file next to the
// file of the catalog, with the same page size. Thus, a page read is a read of
// that disk. For a catalog in memory, the tables are also in memory.
//
// scripts/calibrate-costs.v uses SET COSTS ALL TO CALIBRATED in memory to make
// the default weights (see cost_weights.v), and VSQL.LAST_CALIBRATION to show
// the steps whose time is far from their cost.
module vsql

import math
import os

// CalibrationSettings are the sizes of the tables of a calibration, and how
// many times each query runs. The time of each step is the median of these.
// A step that is faster than min_time_ms is not used, because its time is
// mostly the time of the clock.
struct CalibrationSettings {
	sizes       []int
	repeats     int
	min_time_ms f64
	// simulated uses the cost of each step with the default weights as its
	// time (a row read is 0.1 microseconds), so that the result is always
	// the same.
	simulated bool
}

const calibration_settings = CalibrationSettings{
	sizes:       [2000, 10000, 40000]
	repeats:     7
	min_time_ms: 0.05
}

// The calibration_size fault makes the calibration fast enough for a test (see
// fault.v). The time of a step in such small tables is mostly noise, so the
// test does not use it.
const small_calibration_settings = CalibrationSettings{
	sizes:       [20, 40]
	repeats:     1
	min_time_ms: 0
	simulated:   true
}

// A CalibrationSample is one step of a query of a calibration: its work (in
// the order of cost_weight_names) and its median time.
struct CalibrationSample {
	query      string
	table_rows int
	step       int
	operator   string
	work       []f64
	time_ms    f64
}

// A CostCalibration is the result of a calibration.
struct CostCalibration {
	// weights are in the order of cost_weight_names.
	weights []f64
	// row_read_ms is the time of a row read (the weight of 1).
	row_read_ms f64
	samples     []CalibrationSample
}

// rows are the rows of VSQL.LAST_CALIBRATION: each step of each query, with
// its time and its cost with the new weights. PREDICTED_TIME is the cost
// times the time of a row read.
fn (c CostCalibration) rows() [][]Value {
	mut rows := [][]Value{}
	for sample in c.samples {
		mut cost := 0.0
		for i, w in sample.work {
			cost += w * c.weights[i]
		}
		rows << [new_varchar_value(sample.query), new_bigint_value(sample.table_rows),
			new_integer_value(sample.step), new_varchar_value(sample.operator),
			new_double_precision_value(sample.time_ms / 1000), new_double_precision_value(cost),
			new_double_precision_value(cost * c.row_read_ms / 1000)]
	}

	return rows
}

// calibrate_costs runs the queries of a calibration for the current catalog,
// and fits the weights.
fn (mut conn Connection) calibrate_costs() !CostCalibration {
	mut settings := calibration_settings
	if fault_reached('calibration_size') {
		settings = small_calibration_settings
	}
	catalog := conn.catalog()
	mut options := default_connection_options()
	defer {
		$if autofree {
			// Each connection closed before it.
			options.mutex.destroy()
			unsafe { free(options.mutex) }
		}
	}
	options.page_size = if catalog.path == ':memory:' {
		catalog.options.page_size
	} else {
		catalog.storage.header.page_size
	}
	path := if catalog.path == ':memory:' {
		':memory:'
	} else {
		'${catalog.path}.calibrate-${os.getpid()}'
	}

	mut samples := []CalibrationSample{}
	for size in settings.sizes {
		size_samples := calibration_samples(path, options, size, settings)!
		// The loop is by index, because -autofree does not free the elements
		// that filter leaves out.
		for i in 0 .. size_samples.len {
			if size_samples[i].time_ms > settings.min_time_ms {
				samples << size_samples[i]
			}
		}
	}
	if fault_reached('calibration_time') {
		// Not clear, which does not free the elements with -autofree.
		samples = []CalibrationSample{}
	}

	// Each sample is divided by its time, so the fit is of the relative error.
	// A long step then counts the same as a short step.
	mut a := [][]f64{}
	mut b := []f64{}
	for sample in samples {
		a << sample.work.map(it / sample.time_ms)
		b << 1.0
	}
	weights_ms := nnls(a, b, cost_weight_names.len)

	// The weight of a row read is 1.
	scale := weights_ms[cost_weight_names.index(cost_unit_name)]
	if scale <= 0 {
		return sqlstate_xx000('cannot calibrate the costs, because the time of a row read is not known')
	}

	return CostCalibration{
		weights:     weights_ms.map(it / scale)
		row_read_ms: scale
		samples:     samples
	}
}

// calibration_samples makes the tables with size rows in a new database at
// path, and returns the samples of each query. It removes the file after.
fn calibration_samples(path string, options ConnectionOptions, size int, settings CalibrationSettings) ![]CalibrationSample {
	mut db := open_database(path, options)!
	defer {
		db.close()
		if path != ':memory:' {
			os.rm(path) or {}
		}
	}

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
		// A local, because -autofree does not free the result of a ! call that
		// is a statement.
		result := db.query(sql)!
		_ = result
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

	mut samples := []CalibrationSample{}
	for query in queries {
		mut times := [][]f64{}
		mut last := []Row{}
		for _ in 0 .. settings.repeats {
			// Locals, because -autofree does not free the result of a ! call
			// that is a statement, or that a loop reads.
			result := db.query(query)!
			_ = result
			last = []Row{}
			explained := db.query('SELECT * FROM vsql.last_explain ORDER BY step')!
			for row in explained {
				last << row
			}
			for i, row in last {
				if times.len <= i {
					times << []f64{}
				}
				// ACTUAL_TIME is in seconds.
				times[i] << row.get_f64('ACTUAL_TIME')! * 1000
			}
		}
		for i, row in last {
			mut work := []f64{}
			for name in ['ACTUAL_ROWS', 'ACTUAL_LOOPS', 'ACTUAL_ROWS_READ', 'ACTUAL_PAGES_READ',
				'ACTUAL_EVALUATIONS', 'ACTUAL_HASH_PROBES'] {
				work << f64(row.get_int(name)!)
			}
			operator := row.get_string('OPERATOR')!
			work << sort_comparisons(operator, work[0], work[1])
			mut time_ms := median(times[i])
			if settings.simulated {
				time_ms = default_cost_weights.cost(operator, StepStats{
					rows:  u64(work[0])
					loops: u64(work[1])
					work:  StepWork{
						rows_read:   u64(work[2])
						pages_read:  u64(work[3])
						evaluations: u64(work[4])
						hash_probes: u64(work[5])
					}
				}) / 10_000
			}
			samples << CalibrationSample{
				query:      query
				table_rows: size
				step:       row.get_int('STEP')!
				operator:   operator
				work:       work
				time_ms:    time_ms
			}
		}
	}

	return samples
}

fn median(values []f64) f64 {
	mut sorted := values.clone()
	sorted.sort()
	return sorted[sorted.len / 2]
}

// nnls returns the x >= 0 (with n values) for which a * x is nearest to b (the
// least squares), with the active set method of Lawson and Hanson.
fn nnls(a [][]f64, b []f64, n int) []f64 {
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
	// A loop, and not init, because -autofree does not free the array of init.
	mut m := [][]f64{cap: k}
	for _ in 0 .. k {
		equation := []f64{len: k + 1}
		m << equation
	}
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
		// Each value, because a swap of the rows copies them with -autofree,
		// which does not free the rows that it replaces.
		if pivot != p {
			for c in 0 .. k + 1 {
				m[p][c], m[pivot][c] = m[pivot][c], m[p][c]
			}
		}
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
