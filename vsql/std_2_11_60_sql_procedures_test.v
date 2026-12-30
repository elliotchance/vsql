module vsql

// std_2_11_60_sql_procedures_test.v tests what SQL cannot reach about the SQL
// procedures (see SqlProcedure). It tests the order of all_sql_procedures and a
// body that cannot be planned.

// test_all_sql_procedures_order reads procedures of two schemas. The names of a
// schema are compared by name, and other schemas by schema name.
fn test_all_sql_procedures_order() ! {
	mut db := open(':memory:')!
	defer {
		db.close()
	}
	db.query('CREATE TABLE t (x INTEGER)')!
	db.query('CREATE PROCEDURE b(x INTEGER) MODIFIES SQL DATA INSERT INTO t (x) VALUES (x)')!
	db.query('CREATE SCHEMA s')!
	db.query('CREATE PROCEDURE a(x INTEGER) MODIFIES SQL DATA INSERT INTO t (x) VALUES (x)')!
	db.query('CREATE PROCEDURE s.c(x INTEGER) MODIFIES SQL DATA INSERT INTO PUBLIC.t (x) VALUES (x)')!

	mut catalog := db.catalog()
	procedures := catalog.storage.all_sql_procedures(catalog.catalog_name)!
	assert procedures.map('${it.name.schema_name}.${it.name.entity_name}') == [
		'PUBLIC.A',
		'PUBLIC.B',
		'S.C',
	]
}

// test_procedure_that_cannot_be_planned uses a procedure whose body inserts
// into a table that does not exist. Its usage is none, so dependents does not
// count it as a dependent of anything.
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
		body: 'INSERT INTO no_such_table (x) VALUES (x)'
	}
	assert db.sql_procedure_usage(procedure) == none

	mut catalog := db.catalog()
	catalog.storage.create_sql_procedure(procedure)!
	_, _, procedures := db.dependents(catalog, [Identifier{
		schema_name: 'PUBLIC'
		entity_name: 'T'
	}.storage_id()], [], [], [])!
	assert procedures.len == 0
}
