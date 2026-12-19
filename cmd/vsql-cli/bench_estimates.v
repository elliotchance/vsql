// bench_estimates.v is the estimates suite of "vsql bench". It measures how
// close the estimates of the query planner are to what each step of a query
// really does, after VACUUM ANALYZE collected the statistics of the tables.
//
// See https://github.com/elliotchance/vsql/blob/main/docs/benchmark.rst

module main

import math
import time
import vsql

// estimates_queries are the queries of the estimates suite. They have
// columns with values that are spread evenly, values that are much more
// common than others, NULLs, columns that depend on each other, joins and
// groups. The planner estimates some of them well and some of them badly, so
// that a change to the estimates shows in the results.
const estimates_queries = [
	// Customers: evenly spread, common, rare, NULL, two columns that depend on
	// each other (each COUNTRY is in one REGION), and a key range.
	'SELECT * FROM est.customers WHERE region = 3',
	'SELECT * FROM est.customers WHERE tier = 1',
	'SELECT * FROM est.customers WHERE tier = 4',
	'SELECT * FROM est.customers WHERE email IS NULL',
	'SELECT * FROM est.customers WHERE region = 3 AND country = 7',
	'SELECT * FROM est.customers WHERE id BETWEEN 100 AND 199',
	"SELECT * FROM est.customers WHERE email LIKE 'c1%'",
	// Orders: a common and a rare status, a range, a customer with many orders
	// and one with few (by an index), an index range, OR and IN.
	"SELECT * FROM est.orders WHERE status = 'done'",
	"SELECT * FROM est.orders WHERE status = 'lost'",
	'SELECT * FROM est.orders WHERE amount < 100',
	'SELECT * FROM est.orders WHERE customer_id = 5',
	'SELECT * FROM est.orders WHERE customer_id = 500',
	'SELECT * FROM est.orders WHERE order_day BETWEEN 10 AND 20',
	"SELECT * FROM est.orders WHERE status = 'open' OR amount > 900",
	"SELECT * FROM est.orders WHERE status IN ('late', 'lost')",
	// Joins, groups, DISTINCT and the first rows of an order.
	'SELECT COUNT(*) FROM est.orders o JOIN est.customers c ON o.customer_id = c.id WHERE c.tier = 4',
	'SELECT c.region, COUNT(*) FROM est.orders o JOIN est.customers c ON o.customer_id = c.id GROUP BY c.region',
	'SELECT region, COUNT(*) FROM est.customers GROUP BY region',
	'SELECT DISTINCT status FROM est.orders',
	'SELECT * FROM est.orders ORDER BY amount DESC FETCH FIRST 10 ROWS ONLY',
]

// estimates_modes are the ways that the suite collects the statistics, and
// the name of each one in the results.
const estimates_modes = [
	['full', 'VACUUM ANALYZE ON SCHEMA est'],
	['sample_10', 'VACUUM ANALYZE ON SCHEMA est TABLESAMPLE SYSTEM (10)'],
]

// estimates is the estimates suite. It creates the EST schema, with 1,000
// customers and 10,000 orders for each size. Then, for each of
// estimates_modes, it collects the statistics and runs each query of
// estimates_queries. See estimates_mode for the results.
fn estimates(mut conn vsql.Connection, size int) ! {
	conn.query('CREATE SCHEMA est') or {
		return error('${err.msg()} (use DROP SCHEMA est CASCADE to remove it and its tables)')
	}
	customers := 1000 * size
	orders := 10000 * size
	conn.query('CREATE TABLE est.customers (id INT NOT NULL PRIMARY KEY, region INT, country INT, tier INT, email VARCHAR(40))')!
	conn.query('INSERT INTO est.customers SELECT x, MOD(x * 7, 10) + 1, MOD(x * 7, 10) * 3 + MOD(x, 3) + 1, ' +
		'CASE WHEN MOD(x, 100) < 70 THEN 1 WHEN MOD(x, 100) < 90 THEN 2 WHEN MOD(x, 100) < 98 THEN 3 ELSE 4 END, ' +
		"CASE WHEN MOD(x, 10) = 0 THEN NULL ELSE 'c' || CAST(x AS VARCHAR(10)) || '@example.com' END " +
		'FROM GENERATE_SERIES(1, ${customers}) AS g(x)')!
	// Half of the orders are for the first 20 customers. ORDER_DAY goes up with ID,
	// so the orders of a day are next to each other.
	conn.query('CREATE TABLE est.orders (id INT NOT NULL PRIMARY KEY, customer_id INT, status VARCHAR(10), amount INT, order_day INT)')!
	conn.query('INSERT INTO est.orders SELECT x, ' +
		'CASE WHEN MOD(x, 2) = 0 THEN MOD(x * 13, 20) + 1 ELSE MOD(x * 31, ${customers}) + 1 END, ' +
		"CASE WHEN MOD(x, 100) < 80 THEN 'done' WHEN MOD(x, 100) < 95 THEN 'open' WHEN MOD(x, 100) < 99 THEN 'late' ELSE 'lost' END, " +
		'MOD(x * 7919, 1000) + 1, (x - 1) / (10 * ${size}) + 1 FROM GENERATE_SERIES(1, ${orders}) AS g(x)')!
	conn.query('CREATE INDEX orders_customer_id ON est.orders (customer_id)')!
	conn.query('CREATE INDEX orders_order_day ON est.orders (order_day)')!

	println('')
	println('# estimates')
	print_value('customers', customers.str())
	print_value('orders', orders.str())
	print_value('queries', estimates_queries.len.str())
	for mode in estimates_modes {
		estimates_mode(mut conn, mode[0], mode[1])!
	}
}

// estimates_mode collects the statistics with analyze, and then runs each
// query and reads its steps from VSQL.LAST_EXPLAIN. The results are:
//
// - name_analyze_seconds: how long analyze took.
// - name_qN_error: the largest ESTIMATE_ERROR of the steps of query N (from 1).
//   It's how many times more or fewer rows a step gave than it was estimated
//   to (1 is exact).
// - name_steps, name_median_error, name_p90_error and name_max_error: the
//   steps of all of the queries that have an estimate, and their errors.
// - name_cost_median_error and name_cost_max_error: the same, for the total
//   ESTIMATED_COST and ACTUAL_COST of each query.
fn estimates_mode(mut conn vsql.Connection, name string, analyze string) ! {
	println('')
	println('# estimates ${name}')
	started := time.now()
	conn.query(analyze)!
	print_value('${name}_analyze_seconds', '${time.since(started).seconds():.3f}')

	mut errors := []f64{}
	mut cost_errors := []f64{}
	for i, query in estimates_queries {
		// Each step only counts the rows that the query read, so it reads all
		// of them.
		mut result := conn.query(query)!
		for {
			result.next() or { break }
		}

		mut explain := conn.query('SELECT estimate_error, estimated_cost, actual_cost FROM vsql.last_explain')!
		mut largest := 0.0
		mut estimated_cost := 0.0
		mut actual_cost := 0.0
		for {
			row := explain.next() or { break }
			if !row.get_null('ESTIMATE_ERROR')! {
				error := row.get_f64('ESTIMATE_ERROR')!
				errors << error
				largest = math.max(largest, error)
			}
			if !row.get_null('ESTIMATED_COST')! && !row.get_null('ACTUAL_COST')! {
				estimated_cost += row.get_f64('ESTIMATED_COST')!
				actual_cost += row.get_f64('ACTUAL_COST')!
			}
		}
		print_value('${name}_q${i + 1}_error', '${largest:.2f}')
		if estimated_cost > 0 && actual_cost > 0 {
			cost_errors << math.max(estimated_cost / actual_cost, actual_cost / estimated_cost)
		}
	}

	print_value('${name}_steps', errors.len.str())
	print_value('${name}_median_error', '${percentile(errors, 0.5):.2f}')
	print_value('${name}_p90_error', '${percentile(errors, 0.9):.2f}')
	print_value('${name}_max_error', '${percentile(errors, 1):.2f}')
	print_value('${name}_cost_median_error', '${percentile(cost_errors, 0.5):.2f}')
	print_value('${name}_cost_max_error', '${percentile(cost_errors, 1):.2f}')
}

// percentile is the value that a fraction p of the values are not more than
// (the nearest rank), or 0 without values.
fn percentile(values []f64, p f64) f64 {
	if values.len == 0 {
		return 0
	}
	mut sorted := values.clone()
	sorted.sort()
	rank := int(math.ceil(p * f64(sorted.len)))
	return sorted[math.max(rank, 1) - 1]
}
