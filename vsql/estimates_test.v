module vsql

import math

// EstimateLimit is a query of test_estimates. The limits are the largest
// ESTIMATE_ERROR that a step of the query can have. ESTIMATE_ERROR is how many
// times more or fewer rows a step gave than the planner estimated (1 is exact).
struct EstimateLimit {
	query string
	// full is the limit with the statistics of all of the rows.
	full f64
	// sample is the limit with the statistics of SAMPLE 10 PERCENT. The pages
	// of the sample depend on the layout of the file, so it is less strict.
	sample f64
}

// estimate_limits are the queries of test_estimates. A large limit is a known
// problem of the planner. When a change makes an estimate better, make its limit
// lower, so that the estimate stays better.
const estimate_limits = [
	// Customers: evenly spread, common, rare, NULL, two columns that depend on
	// each other (each COUNTRY is in one REGION), and a key range.
	EstimateLimit{'SELECT * FROM est.customers WHERE region = 3', 1.1, 2},
	EstimateLimit{'SELECT * FROM est.customers WHERE tier = 1', 3, 4},
	EstimateLimit{'SELECT * FROM est.customers WHERE tier = 4', 13, 25},
	EstimateLimit{'SELECT * FROM est.customers WHERE email IS NULL', 1.1, 2},
	EstimateLimit{'SELECT * FROM est.customers WHERE region = 3 AND country = 7', 11, 16},
	EstimateLimit{'SELECT * FROM est.customers WHERE id BETWEEN 100 AND 199', 1.1, 2},
	EstimateLimit{"SELECT * FROM est.customers WHERE email LIKE 'c1%'", 3.5, 7},
	// Orders: a common and a rare status, a range, a customer with many orders
	// and one with few (by an index), an index range, OR and IN.
	EstimateLimit{"SELECT * FROM est.orders WHERE status = 'done'", 3.5, 6},
	EstimateLimit{"SELECT * FROM est.orders WHERE status = 'lost'", 26, 40},
	EstimateLimit{'SELECT * FROM est.orders WHERE amount < 100', 1.1, 2},
	EstimateLimit{'SELECT * FROM est.orders WHERE customer_id = 5', 25, 55},
	EstimateLimit{'SELECT * FROM est.orders WHERE customer_id = 500', 2.5, 4},
	EstimateLimit{'SELECT * FROM est.orders WHERE order_day BETWEEN 10 AND 20', 1.2, 2},
	EstimateLimit{"SELECT * FROM est.orders WHERE status = 'open' OR amount > 900", 1.5, 2},
	EstimateLimit{"SELECT * FROM est.orders WHERE status IN ('late', 'lost')", 7, 10},
	// Joins, groups, DISTINCT and the first rows of an order.
	EstimateLimit{'SELECT COUNT(*) FROM est.orders o JOIN est.customers c ON o.customer_id = c.id WHERE c.tier = 4', 55, 75},
	EstimateLimit{'SELECT c.region, COUNT(*) FROM est.orders o JOIN est.customers c ON o.customer_id = c.id GROUP BY c.region', 2.5, 4},
	EstimateLimit{'SELECT region, COUNT(*) FROM est.customers GROUP BY region', 1.1, 2},
	// DISTINCT and a sort before FETCH FIRST are estimated to give all of the
	// rows that they read.
	EstimateLimit{'SELECT DISTINCT status FROM est.orders', 2500, 3500},
	EstimateLimit{'SELECT * FROM est.orders ORDER BY amount DESC FETCH FIRST 10 ROWS ONLY', 1000, 1500},
]

// The estimates of the planner must not become worse. The SQL tests check the
// estimates of small tables. This test has tables that are large enough to
// sample. Their values are hard to estimate. Some values are much more common
// than others, and some columns depend on each other.
fn test_estimates() {
	mut db := open(':memory:')!
	defer {
		db.close()
	}

	db.query('CREATE SCHEMA est')!
	db.query('CREATE TABLE est.customers (id INT NOT NULL PRIMARY KEY, region INT, country INT, tier INT, email VARCHAR(40))')!
	db.query('INSERT INTO est.customers SELECT x, MOD(x * 7, 10) + 1, MOD(x * 7, 10) * 3 + MOD(x, 3) + 1, ' +
		'CASE WHEN MOD(x, 100) < 70 THEN 1 WHEN MOD(x, 100) < 90 THEN 2 WHEN MOD(x, 100) < 98 THEN 3 ELSE 4 END, ' +
		"CASE WHEN MOD(x, 10) = 0 THEN NULL ELSE 'c' || CAST(x AS VARCHAR(10)) || '@example.com' END " +
		'FROM GENERATE_SERIES(1, 1000) AS g(x)')!
	// Half of the orders are for the first 20 customers. ORDER_DAY goes up with
	// ID, so the orders of a day are next to each other.
	db.query('CREATE TABLE est.orders (id INT NOT NULL PRIMARY KEY, customer_id INT, status VARCHAR(10), amount INT, order_day INT)')!
	db.query('INSERT INTO est.orders SELECT x, ' +
		'CASE WHEN MOD(x, 2) = 0 THEN MOD(x * 13, 20) + 1 ELSE MOD(x * 31, 1000) + 1 END, ' +
		"CASE WHEN MOD(x, 100) < 80 THEN 'done' WHEN MOD(x, 100) < 95 THEN 'open' WHEN MOD(x, 100) < 99 THEN 'late' ELSE 'lost' END, " +
		'MOD(x * 7919, 1000) + 1, (x - 1) / 10 + 1 FROM GENERATE_SERIES(1, 10000) AS g(x)')!
	db.query('CREATE INDEX orders_customer_id ON est.orders (customer_id)')!
	db.query('CREATE INDEX orders_order_day ON est.orders (order_day)')!

	mut worse := []string{}
	db.query('VACUUM ANALYZE ON SCHEMA est')!
	for limit in estimate_limits {
		error := largest_estimate_error(mut db, limit.query)!
		if error > limit.full {
			worse << 'full: ${error:.2f} is more than ${limit.full}: ${limit.query}'
		}
	}
	db.query('VACUUM ANALYZE ON SCHEMA est SAMPLE 10 PERCENT')!
	for limit in estimate_limits {
		error := largest_estimate_error(mut db, limit.query)!
		if error > limit.sample {
			worse << 'sample: ${error:.2f} is more than ${limit.sample}: ${limit.query}'
		}
	}
	assert worse == []
}

// largest_estimate_error runs query, and returns the largest ESTIMATE_ERROR of
// its steps. It is an error if no step has one.
fn largest_estimate_error(mut db Connection, query string) !f64 {
	// A step counts only the rows that the query read, so read all of them.
	mut result := db.query(query)!
	for {
		result.next() or { break }
	}

	mut largest := 0.0
	for row in db.query('SELECT estimate_error FROM vsql.last_explain WHERE estimate_error IS NOT NULL')! {
		largest = math.max(largest, row.get_f64('ESTIMATE_ERROR')!)
	}
	if largest == 0 {
		return error('no step has an estimate: ${query}')
	}
	return largest
}
