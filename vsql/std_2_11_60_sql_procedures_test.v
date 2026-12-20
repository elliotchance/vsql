module vsql

// std_2_11_60_sql_procedures_test.v tests what SQL cannot reach about the SQL
// procedures (see SqlProcedure). It tests the order of all_sql_procedures, a
// body that cannot be planned, and the columns of a CALL.

// test_all_sql_procedures_order reads procedures of two schemas. The names of a
// schema are compared by name, and other schemas by schema name.
fn test_all_sql_procedures_order() ! {
	mut db := open(':memory:')!
	defer {
		db.close()
	}
	db.query('CREATE PROCEDURE b(x INTEGER) CONTAINS SQL SELECT x')!
	db.query('CREATE SCHEMA s')!
	db.query('CREATE PROCEDURE a(x INTEGER) CONTAINS SQL SELECT x')!
	db.query('CREATE PROCEDURE s.c(x INTEGER) CONTAINS SQL SELECT x')!

	mut catalog := db.catalog()
	procedures := catalog.storage.all_sql_procedures(catalog.catalog_name)!
	assert procedures.map('${it.name.schema_name}.${it.name.entity_name}') == [
		'PUBLIC.A',
		'PUBLIC.B',
		'S.C',
	]
}

// test_procedure_that_cannot_be_planned uses a procedure whose body reads a
// table that does not exist. Its usage is none, so dependents does not count it
// as a dependent of anything.
fn test_procedure_that_cannot_be_planned() ! {
	mut db := open(':memory:')!
	defer {
		db.close()
	}
	procedure := SqlProcedure{
		name: Identifier{
			schema_name: 'PUBLIC'
			entity_name: 'BROKEN'
		}
		body: 'SELECT x FROM no_such_table'
	}
	assert db.sql_procedure_usage(procedure) == none

	mut catalog := db.catalog()
	catalog.storage.create_sql_procedure(procedure)!
	_, _, procedures := db.dependents(catalog, [Identifier{
		schema_name: 'PUBLIC'
		entity_name: 'T'
	}.storage_id()], [], [])!
	assert procedures.len == 0
}

// test_call_columns describes the result of a CALL without running it, also
// with EXPLAIN, which describes the plan.
fn test_call_columns() ! {
	mut db := open(':memory:')!
	defer {
		db.close()
	}
	db.query('CREATE PROCEDURE add_one(x INTEGER) CONTAINS SQL SELECT x + 1')!
	mut stmt := db.prepare('CALL add_one(1)')!
	columns := stmt.columns({})!
	assert columns.len == 1

	mut explained := db.prepare('EXPLAIN CALL add_one(1)')!
	assert explained.columns({})!.map(it.name.sub_entity_name) == ['STEP', 'DESCRIPTION']
}
