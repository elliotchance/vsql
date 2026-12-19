module vsql

import time

// The VSQL schema has the objects of vsql that are not in the SQL standard.
// Like the INFORMATION_SCHEMA, it is in each catalog, and it is always there.
// You cannot create, drop or change it, and it is not in the file. _SYSTEM
// owns it, like all other schemas (see SCHEMATA).
//
// These functions are the external routines of the VSQL schema:
//
// - The functions that vsql has, but the standard does not have (such as GCD,
//   NOW and the PostgreSQL functions).
// - The functions that create_function registers.
//
// Only the functions that create_function registers (or CREATE FUNCTION
// creates) are SQL-invoked routines, so only they are in the ROUTINES and
// PARAMETERS views. The VSQL.FUNCTIONS and VSQL.FUNCTION_PARAMETERS views show
// every function (see register_functions_views). A standard function (such as
// ABS or UPPER) is not in a schema. It is part of the grammar.
//
// The SQL-path finds a routine that has no schema name. It always ends with the
// VSQL schema, after all other schemas, and you cannot change this. Thus vsql
// always finds a routine with the same name in a different schema first, and
// VSQL.GCD is always the built-in GCD.
//
// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, Syntax Rules, 7.d
const vsql_schema_name = 'VSQL'

// system_schema_names are the schemas that are in each catalog. They are not
// in the file, and you cannot change them.
const system_schema_names = [information_schema_name, vsql_schema_name]

// A VsqlRoutine is a function that create_function registered, which the
// ROUTINES view shows as a routine of the VSQL schema. Each overload is a
// different routine, with its own specific name.
struct VsqlRoutine {
	specific_name string
	// func is a borrow of a function of the connection (see Func.free_heap).
	func &Func
	// external is its CREATE FUNCTION.
	external ExternalFunction
}

// is_vsql_routine is true for a function that is a routine of the VSQL schema:
//
// - A built-in function is a vsql extension if it has a vsql feature (see
//   Func.features). The name of a vsql feature always starts with V. A
//   standard function can also have a standard feature, such as POSITION of a
//   BINARY LARGE OBJECT (T047), but it is not a routine.
// - vsql always calls a function that create_function registered, also when an
//   argument is NULL. A built-in function is different (see
//   Connection.create_function for RETURNS NULL ON NULL INPUT).
// - Aggregate functions are not routines.
fn (f Func) is_vsql_routine() bool {
	return !f.is_agg && (f.features.any(it.starts_with('V')) || f.called_on_null_input)
}

// vsql_routines returns the functions that create_function registered (see
// VsqlRoutine), sorted by name, and then in the sequence that they were
// registered. The specific name is the
// name and the number of the overload (from 1), such as GCD_1. It is
// implementation-dependent, but it must be unique in the schema:
//
//   ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.s and 9.u
fn (conn &Connection) vsql_routines() []VsqlRoutine {
	mut overloads := map[string]int{}
	mut routines := []VsqlRoutine{}
	for f in conn.funcs {
		if external := conn.external_function(f) {
			overloads[f.name]++
			routines << VsqlRoutine{'${f.name}_${overloads[f.name]}', f, external}
		}
	}
	routines.sort_with_compare(fn (a &VsqlRoutine, b &VsqlRoutine) int {
		if a.func.name != b.func.name {
			return if a.func.name < b.func.name { -1 } else { 1 }
		}
		an := a.specific_name.all_after_last('_').int()
		bn := b.specific_name.all_after_last('_').int()
		return an - bn
	})

	return routines
}

// vsql_routine_specific_name is the specific name of a function that
// create_function registered (see vsql_routines).
fn (conn &Connection) vsql_routine_specific_name(f &Func) string {
	mut overload := 0
	for g in conn.funcs {
		if g.name == f.name && conn.has_external_function(g) {
			overload++
			if g.arg_types == f.arg_types {
				break
			}
		}
	}

	return '${f.name}_${overload}'
}

// register_vsql_schema adds the views of the VSQL schema to a catalog.
//
// The views are:
//
// - LAST_VACUUM has the rows of the last VACUUM of the connection that reads it
//   (see VacuumTarget.rows).
// - LAST_VACUUM_ANALYZE has the rows of the last VACUUM ANALYZE (see
//   VacuumAnalysis.rows).
// - LAST_EXPLAIN has the steps of the plan of the statement before the one
//   that reads it, with what happened when they ran (see LastExplain).
// - OPTIMIZATIONS has the codes of the query optimizations that EXPLAIN shows
//   (see query_optimizations.v).
// - FUNCTIONS and FUNCTION_PARAMETERS have every function (see
//   register_functions_views).
// - COSTS has the weights of the costs of the catalog (see v018_set_costs.v).
//   It is different in each catalog, like OBJECT_PROPERTIES. ACTUAL_COST and
//   ESTIMATED_COST of LAST_EXPLAIN also use the weights of the catalog of
//   the view.
// - LAST_CALIBRATION has the steps of the last calibration of the connection
//   (see CostCalibration.rows).
// - OBJECT_PROPERTIES and OBJECT_PROPERTY_TYPES have the properties of the
//   objects of the catalog (see register_object_properties_views).
//
// The vacuum views are only in memory, and they are removed when the connection closes.
// They are the same in all catalogs, because a VACUUM can be of more than
// one catalog. The names and types of their columns are like the views of the
// INFORMATION_SCHEMA. But the byte counts are BIGINT, because they can be
// larger than a CARDINAL_NUMBER.
fn register_vsql_schema(mut catalog CatalogConnection) ! {
	register_vsql_view(mut catalog, 'CREATE TABLE LAST_VACUUM (
		OBJECT_CATALOG ${information_schema_sql_identifier} NOT NULL,
		OBJECT_SCHEMA ${information_schema_sql_identifier},
		OBJECT_NAME ${information_schema_sql_identifier},
		OBJECT_TYPE ${information_schema_character_data} NOT NULL,
		PAGES_READ ${information_schema_cardinal_number} NOT NULL,
		PAGES_FREED ${information_schema_cardinal_number} NOT NULL,
		IS_FINISHED ${information_schema_yes_or_no} NOT NULL
	)', vsql_last_vacuum, fn (mut t VirtualTable) ! {
		for row in t.conn.last_vacuum {
			t.next_values(row)
		}
		t.done()
	})!

	register_vsql_view(mut catalog, 'CREATE TABLE LAST_VACUUM_ANALYZE (
		OBJECT_CATALOG ${information_schema_sql_identifier} NOT NULL,
		OBJECT_SCHEMA ${information_schema_sql_identifier},
		OBJECT_NAME ${information_schema_sql_identifier},
		OBJECT_TYPE ${information_schema_character_data} NOT NULL,
		PAGE_SIZE ${information_schema_cardinal_number} NOT NULL,
		PAGES ${information_schema_cardinal_number} NOT NULL,
		TOTAL_BYTES BIGINT NOT NULL,
		USED_BYTES BIGINT,
		VERSIONS ${information_schema_cardinal_number},
		EXPIRED_VERSIONS ${information_schema_cardinal_number},
		INTERNAL_PAGES ${information_schema_cardinal_number},
		FREE_PAGES ${information_schema_cardinal_number},
		PAGES_AFTER_COMPACT ${information_schema_cardinal_number} NOT NULL,
		PAGES_AFTER_FULL ${information_schema_cardinal_number},
		PAGES_AFTER_FREE_PAGES ${information_schema_cardinal_number} NOT NULL,
		TOTAL_BYTES_AFTER_COMPACT BIGINT NOT NULL,
		TOTAL_BYTES_AFTER_FULL BIGINT,
		TOTAL_BYTES_AFTER_FREE_PAGES BIGINT NOT NULL,
		IS_FINISHED ${information_schema_yes_or_no} NOT NULL
	)', vsql_last_vacuum_analyze, fn (mut t VirtualTable) ! {
		for row in t.conn.last_vacuum_analyze {
			t.next_values(row)
		}
		t.done()
	})!

	// LAST_EXPLAIN has the columns of the EXPLAIN() table function. vsql
	// makes its rows only when it is read (see LastExplain).
	register_vsql_view(mut catalog, 'CREATE TABLE LAST_EXPLAIN (
		STEP INTEGER NOT NULL,
		OPERATOR ${information_schema_character_data} NOT NULL,
		INPUT_1 INTEGER,
		INPUT_2 INTEGER,
		JOIN_TYPE ${information_schema_character_data},
		OBJECT_NAME ${information_schema_character_data},
		PREDICATE ${information_schema_character_data},
		BLOCKING BOOLEAN NOT NULL,
		DESCRIPTION ${information_schema_character_data} NOT NULL,
		ESTIMATED_ROWS BIGINT,
		ESTIMATED_LOOPS BIGINT,
		ESTIMATED_ROWS_READ BIGINT,
		ESTIMATED_PAGES_READ BIGINT,
		ESTIMATED_EVALUATIONS BIGINT,
		ESTIMATED_HASH_PROBES BIGINT,
		ESTIMATED_COST DOUBLE PRECISION,
		ESTIMATE_SOURCE ${information_schema_character_data},
		ESTIMATE_ERROR DOUBLE PRECISION,
		OPTIMIZATIONS ${information_schema_character_data},
		ACTUAL_ROWS BIGINT,
		ACTUAL_LOOPS BIGINT,
		ACTUAL_TIME DOUBLE PRECISION,
		ACTUAL_WAIT_TIME DOUBLE PRECISION,
		ACTUAL_ROWS_READ BIGINT,
		ACTUAL_PAGES_READ BIGINT,
		ACTUAL_EVALUATIONS BIGINT,
		ACTUAL_HASH_PROBES BIGINT,
		ACTUAL_ALLOCATED_BYTES BIGINT,
		ACTUAL_COST DOUBLE PRECISION,
		STATEMENT_TIME DOUBLE PRECISION,
		PLAN_TIME DOUBLE PRECISION,
		LOCK_WAIT_TIME DOUBLE PRECISION,
		IO_WAIT_TIME DOUBLE PRECISION,
		SLEEP_TIME DOUBLE PRECISION,
		ERROR_CODE ${information_schema_character_data},
		ERROR_MESSAGE ${information_schema_character_data}
	)', vsql_last_explain, fn (mut t VirtualTable) ! {
		if shown := t.conn.shown_explain {
			// last does not have the plan, and is not a struct update of
			// shown, because -autofree frees last, and the connection owns
			// the plan. explain_rows reads the plan from its receiver.
			last := LastExplain{
				weights:       t.conn.catalog_for(t.create_table_stmt.table_name).storage.cost_weights()!.weights()
				error_code:    shown.error_code.clone()
				error_message: shown.error_message.clone()
				times:         shown.times
			}
			// Locals and indexes, because -autofree does not free the list of
			// a for-in loop, or the result of map() that is an argument.
			rows := shown.plan.explain_rows(last)
			for i in 0 .. rows.len {
				mut values := []Value{cap: explain_columns.len}
				for j in 0 .. explain_columns.len {
					value := rows[i].data.get(explain_columns[j].name.sub_entity_name) or {
						new_null_value(explain_columns[j].typ.typ)
					}
					values << value
				}
				t.next_values(values)
			}
		}
		t.done()
	})!

	register_vsql_view(mut catalog, 'CREATE TABLE COSTS (
		NAME ${information_schema_sql_identifier} NOT NULL,
		WEIGHT DOUBLE PRECISION NOT NULL,
		DEFAULT_WEIGHT DOUBLE PRECISION NOT NULL,
		SOURCE ${information_schema_character_data} NOT NULL,
		CHANGED_AT TIMESTAMP(6) WITH TIME ZONE
	)', vsql_costs_view, fn (mut t VirtualTable) ! {
		costs := t.conn.catalog_for(t.create_table_stmt.table_name).storage.cost_weights()!
		defaults := default_cost_weights.values()
		for i, weight in costs.weights {
			changed_at := if weight.changed_at == 0 {
				new_null_value(.is_timestamp_with_time_zone)
			} else {
				new_timestamp_value(timestamp_with_time_zone_str(time.unix_microsecond(weight.changed_at / 1_000_000,
					int(weight.changed_at % 1_000_000)), 0, 6))!
			}
			// A local, because -autofree frees a local after next_values,
			// but not a call result or an array literal (next_values copies
			// the values).
			view_row := [new_varchar_value(weight.name), new_double_precision_value(weight.weight),
				new_double_precision_value(defaults[i]), new_varchar_value(weight.source.str()),
				changed_at]
			t.next_values(view_row)
		}
		t.done()
	})!

	register_vsql_view(mut catalog, 'CREATE TABLE LAST_CALIBRATION (
		QUERY ${information_schema_character_data} NOT NULL,
		TABLE_ROWS BIGINT NOT NULL,
		STEP INTEGER NOT NULL,
		OPERATOR ${information_schema_character_data} NOT NULL,
		ACTUAL_TIME DOUBLE PRECISION NOT NULL,
		ACTUAL_COST DOUBLE PRECISION NOT NULL,
		PREDICTED_TIME DOUBLE PRECISION NOT NULL
	)', vsql_last_calibration, fn (mut t VirtualTable) ! {
		for row in t.conn.last_calibration {
			t.next_values(row)
		}
		t.done()
	})!

	// OPTIMIZATIONS has the code and description of each query optimization
	// (see query_optimizations.v), and if it is on for the connection that
	// reads it.
	register_vsql_view(mut catalog, 'CREATE TABLE OPTIMIZATIONS (
		CODE ${information_schema_character_data} NOT NULL,
		DESCRIPTION ${information_schema_character_data} NOT NULL,
		IS_ENABLED ${information_schema_yes_or_no}
	)', vsql_optimizations, fn (mut t VirtualTable) ! {
		for row in t.conn.optimizations_rows() {
			t.next_values(row)
		}
		t.done()
	})!

	register_functions_views(mut catalog)!
	register_object_properties_views(mut catalog)!
}

fn register_vsql_view(mut catalog CatalogConnection, create_table string, feature string, data VirtualTableProviderFn) ! {
	stmt := parse_definition(create_table.bytes())!
	if stmt is TableDefinition {
		table_name := Identifier{
			catalog_name: catalog.catalog_name
			schema_name:  vsql_schema_name
			entity_name:  stmt.table_name.entity_name
		}
		catalog.virtual_tables[table_name.storage_id()] = VirtualTable{
			create_table_sql:  create_table
			create_table_stmt: TableDefinition{
				...stmt
				table_name: table_name
			}
			data:              data
			features:          [feature]
		}
		// The new definition has the other fields of stmt. -autofree does not
		// free the name that it replaces.
		$if autofree {
			drop_identifier(&stmt.table_name)
		}
	}
}
