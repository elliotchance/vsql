import math
import os
import vsql

fn main() {
	os.rm('test.vsql') or {}
	example() or { panic(err) }
}

fn example() ! {
	mut db := vsql.open('test.vsql')!

	// no_pennies rounds an amount to the nearest 0.05. It returns NULL for
	// NULL, and an error for a negative amount.
	db.create_function('CREATE FUNCTION no_pennies(amount DOUBLE PRECISION) RETURNS DOUBLE PRECISION LANGUAGE C NO SQL EXTERNAL', fn (_ vsql.FunctionContext, a []vsql.Value) !vsql.Value {
		if a[0].is_null {
			return vsql.new_null_value(.is_double_precision)
		}
		amount := a[0].f64_value()
		if amount < 0 {
			return error_with_code('amount is negative', vsql.sqlstate_to_int('22003'))
		}

		return vsql.new_double_precision_value(math.round(amount / 0.05) * 0.05)
	})!

	db.query('CREATE TABLE products (product_name VARCHAR(100), price FLOAT)')!
	db.query("INSERT INTO products (product_name, price) VALUES ('Ice Cream', 5.99)")!
	db.query("INSERT INTO products (product_name, price) VALUES ('Ham Sandwich', 3.47)")!
	db.query("INSERT INTO products (product_name, price) VALUES ('Bagel', 1.25)")!

	result := db.query('SELECT product_name, no_pennies(price) as total FROM products')!
	for row in result {
		total := row.get_f64('TOTAL')!
		println('${row.get_string('PRODUCT_NAME')!} $${total:.2f}')
	}

	db.query('VALUES no_pennies(-1.0)') or {
		println('${vsql.sqlstate_from_int(err.code())}: ${err.msg()}')
	}
}
