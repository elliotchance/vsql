module vsql

import math

// The best fit of b with no limit has a negative slope. Thus nnls leaves out
// the slope (it is 0), and the intercept is the mean of b.
fn test_nnls_without_negative_weights() {
	a := [[1.0, 1], [1.0, 2], [1.0, 3]]
	x := nnls(a, [3.0, 2, 1], 2)
	assert math.abs(x[0] - 2) < 1e-6
	assert x[1] == 0
}

// A catalog in memory makes the tables of the calibration in memory, with the
// page size of the connection. The SQL tests can only calibrate a file,
// because they need a fault.
fn test_calibrate_costs_in_memory() {
	arm_fault('calibration_size', 1)!
	defer {
		disarm_faults()
	}
	mut db := open(':memory:')!
	defer {
		db.close()
	}

	db.query('SET COSTS PAGE_READ TO CALIBRATED')!
	mut sources := []string{}
	for row in db.query("SELECT source FROM vsql.costs WHERE name = 'PAGE_READ'")! {
		sources << row.get_string('SOURCE')!
	}
	assert sources == ['CALIBRATED']
}
