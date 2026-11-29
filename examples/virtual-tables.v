import os
import vsql

fn main() {
	os.rm('test.vsql') or {}
	example() or { panic(err) }
}

fn example() ! {
	mut db := vsql.open('test.vsql')!

	db.register_virtual_table('CREATE VIRTUAL TABLE produce (name VARCHAR(50), price NUMERIC(5, 2), organic BOOLEAN, picked DATE)',
		fn (mut t vsql.VirtualTable) ! {
			t.next_values([
				vsql.new_varchar_value('Apple'),
				vsql.new_numeric_value('0.42'),
				vsql.new_boolean_value(true),
				vsql.new_date_value('2026-11-20')!,
			])

			t.next_values([
				vsql.new_varchar_value('Banana'),
				vsql.new_numeric_value('0.28'),
				vsql.new_boolean_value(false),
				vsql.new_date_value('2026-11-25')!,
			])

			t.next_values([
				vsql.new_varchar_value('Avocado'),
				vsql.new_numeric_value('1.67'),
				vsql.new_boolean_value(true),
				vsql.new_null_value(.is_date),
			])

			t.done()
		})!

	explain := db.query('EXPLAIN SELECT * FROM produce')!
	mut lines := []string{}
	for row in explain {
		lines << row.get_string('EXPLAIN')!
	}

	assert lines == [
		'VIRTUAL TABLE PUBLIC.PRODUCE (NAME CHARACTER VARYING(50), PRICE NUMERIC(5, 2), ORGANIC BOOLEAN, PICKED DATE)',
		'EXPR ("test".PUBLIC.PRODUCE.NAME CHARACTER VARYING(50), "test".PUBLIC.PRODUCE.PRICE NUMERIC(5, 2), "test".PUBLIC.PRODUCE.ORGANIC BOOLEAN, "test".PUBLIC.PRODUCE.PICKED DATE)',
	]

	result := db.query('SELECT name, price, picked FROM produce WHERE organic ORDER BY price')!
	for row in result {
		name := row.get_string('NAME')!
		price := row.get_string('PRICE')!
		picked := row.get_string('PICKED')!
		println('${name} ${price} ${picked}')
	}
}
