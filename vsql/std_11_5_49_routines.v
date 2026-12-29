module vsql

// ISO/IEC 9075-11:2006, 5.49, ROUTINES view
//
// The ROUTINES view has a row for each SQL-invoked routine. These are:
//
// - The SQL functions that CREATE FUNCTION created with a RETURN (see
//   SqlFunction), by schema and name. sql_function_routines_row describes
//   them.
//
// - The functions that create_function registered, which are external
//   FUNCTIONs in the VSQL schema (see vsql_routines).
//
// The functions that are built into vsql are not routines, so they are not in
// the view (VSQL.FUNCTIONS has them, see register_functions_views). The CREATE
// FUNCTION of a function that create_function registered gives the values of
// its row:
//
// - ROUTINE_TYPE is FUNCTION and ROUTINE_BODY is EXTERNAL (Description, 5 and 7
//   of ISO/IEC 9075-11:2006, 6.40, ROUTINES base table), with its EXTERNAL
//   NAME, LANGUAGE C (which is what vsql is compiled to, Description, 12.a) and
//   PARAMETER STYLE SQL, the implicit style.
//
// - IS_DETERMINISTIC is YES for DETERMINISTIC, and NO for NOT DETERMINISTIC
//   (Description, 9).
//
// - SQL_DATA_ACCESS is NO SQL, because that is the only data access that a
//   function can have (Description, 8).
//
// - IS_NULL_CALL is YES for RETURNS NULL ON NULL INPUT, and NO for CALLED ON
//   NULL INPUT (Description, 10).
//
// - SECURITY_TYPE is the external security characteristic of the CREATE
//   FUNCTION: DEFINER, INVOKER or IMPLEMENTATION DEFINED (Description, 18).
//   vsql does not have authorization identifiers yet (#732). Thus, a routine
//   runs the same for all users, whatever its security characteristic is.
//
// - The file does not keep these functions, so CREATED and LAST_ALTERED are
//   NULL (Description, 24 and 25). An SQL function has them (see
//   routine_time_value).
//
// - vsql does not support Feature T272, "Enhanced savepoint management", so
//   NEW_SAVEPOINT_LEVEL is NULL (Description, 21).
//
// - AS_LOCATOR is YES for RETURNS ... AS LOCATOR (Description, 20).
//
// - TYPE_UDT_* are the distinct type of the result, if any (Description, 22).
//
// - There are no modules (Description, 3), methods (Description, 4), transforms (Description, 19) or result casts (Description, 23).
//   Thus, their columns are NULL or NO.
//
// - IS_USER_DEFINED_CAST is YES for the function of a user-defined cast.
//   IS_IMPLICITLY_INVOCABLE is then YES if the cast is AS ASSIGNMENT, and NO if it
//   is not. It is NULL for each other routine (Description, 16 and 17).
//
// The data type of the result has the same description as the data type of a
// column (see routine_data_type). The DTD_IDENTIFIER is
// implementation-dependent, but it must identify the data type in the
// routine. Thus, it is 0 for the result, and the ordinal position for a
// parameter (see PARAMETERS).
//
// The view only has the routines that the current user has the EXECUTE
// privilege on. There are no privileges (#732), so it has every routine.
fn (mut catalog CatalogConnection) register_routines_view() ! {
	c := &catalog
	catalog.add_information_schema_table('CREATE TABLE ROUTINES (\n${routines_columns()}\n)',
		fn [c] (mut t VirtualTable) ! {
			for function in c.storage.all_sql_functions(c.catalog_name)! {
				t.next_values(sql_function_routines_row(c.catalog_name, function, c.storage.casts.values()))
			}
			for procedure in c.storage.all_sql_procedures(c.catalog_name)! {
				t.next_values(sql_procedure_routines_row(c.catalog_name, procedure))
			}
			for routine in t.conn.vsql_routines() {
				t.next_values(routines_view_row(c.catalog_name, routine.specific_name, vsql_schema_name,
					routine.func, routine.external, c.storage.casts.values()))
			}
			t.done()
		})!
}

// sql_function_routines_row returns the row of the ROUTINES view for an SQL
// function. It is the same as for a function that create_function registered,
// but:
//
// - The specific name is in the schema of the function (see
//   SqlFunction.specific_name).
// - ROUTINE_BODY is SQL, and ROUTINE_DEFINITION is the RETURN (Description,
//   11.a).
// - EXTERNAL_NAME, EXTERNAL_LANGUAGE and PARAMETER_STYLE are NULL (Description,
//   12.b).
// - SQL_DATA_ACCESS is CONTAINS SQL, the only SQL-data access that it can have
//   (see new_sql_function).
// - SQL_PATH is the SQL-path that the body uses: the schema of the function,
//   then VSQL (Description, 13.a, see find_function_in).
// - SECURITY_TYPE is INVOKER or DEFINER, the rights clause of the function
//   (DEFINER is implicit without one) (Description, 18). They run the same,
//   because vsql does not have authorization identifiers yet (#732).
fn sql_function_routines_row(catalog_name string, function SqlFunction, casts []UserDefinedCast) []Value {
	mut row := routines_view_row(catalog_name, function.specific_name(), function.name.schema_name,
		function.func(), none, casts)
	null_varchar := new_null_value(.is_varchar)
	security := if function.rights == '' { 'DEFINER' } else { function.rights }
	values := {
		'SPECIFIC_SCHEMA':    new_varchar_value(function.name.schema_name)
		'ROUTINE_BODY':       new_varchar_value('SQL')
		'ROUTINE_DEFINITION': new_varchar_value('RETURN ${escape_definition_strings(function.body)}')
		'EXTERNAL_NAME':      null_varchar
		'EXTERNAL_LANGUAGE':  null_varchar
		'PARAMETER_STYLE':    null_varchar
		'SQL_DATA_ACCESS':    new_varchar_value('CONTAINS SQL')
		'SQL_PATH':           new_varchar_value('${delimit_identifier(function.name.schema_name)}, ${delimit_identifier(vsql_schema_name)}')
		'SECURITY_TYPE':      new_varchar_value(security)
		'CREATED':            routine_time_value(function.properties, property_created)
		'LAST_ALTERED':       routine_time_value(function.properties, property_last_altered)
	}
	for i, line in routines_columns().split_into_lines() {
		if value := values[line.trim_space().all_before(' ')] {
			row[i] = value
		}
	}

	return row
}

// sql_procedure_routines_row returns the row of the ROUTINES view for an SQL
// procedure. It is the row of a function, but:
//
// - ROUTINE_TYPE is PROCEDURE, and there is no result type, so DATA_TYPE to
//   INTERVAL_PRECISION are NULL.
// - ROUTINE_DEFINITION is the body (Description, 11.a).
// - EXTERNAL_NAME, EXTERNAL_LANGUAGE, PARAMETER_STYLE and IS_NULL_CALL are NULL.
// - SQL_DATA_ACCESS is READS SQL DATA or MODIFIES SQL DATA (see
//   new_sql_procedure).
// - MAX_DYNAMIC_RESULT_SETS is 0, because vsql does not support cursors in a
//   procedure (11.60 SR 9.d).
// - CREATED and LAST_ALTERED are NULL, because vsql does not keep the
//   properties of a procedure (see object_properties).
fn sql_procedure_routines_row(catalog_name string, procedure SqlProcedure) []Value {
	func := Func{
		name:             procedure.name.entity_name
		arg_types:        procedure.parameters.map(it.typ)
		arg_names:        procedure.parameters.map(it.name)
		return_type:      Type{ typ: SQLType.is_varchar }
		is_deterministic: procedure.is_deterministic
	}
	mut row := routines_view_row(catalog_name, procedure.specific_name(), procedure.name.schema_name,
		func, none, [])
	null_varchar := new_null_value(.is_varchar)
	mut values := map[string]Value{}
	for column in routines_data_type_columns {
		values[column] = null_varchar
	}
	values['SPECIFIC_SCHEMA'] = new_varchar_value(procedure.name.schema_name)
	values['ROUTINE_TYPE'] = new_varchar_value('PROCEDURE')
	values['ROUTINE_BODY'] = new_varchar_value('SQL')
	values['ROUTINE_DEFINITION'] = new_varchar_value(escape_definition_strings(procedure.body))
	values['EXTERNAL_NAME'] = null_varchar
	values['EXTERNAL_LANGUAGE'] = null_varchar
	values['PARAMETER_STYLE'] = null_varchar
	values['SQL_DATA_ACCESS'] = new_varchar_value(procedure.sql_data_access())
	values['IS_NULL_CALL'] = null_varchar
	values['SQL_PATH'] = new_varchar_value('${delimit_identifier(procedure.name.schema_name)}, ${delimit_identifier(vsql_schema_name)}')
	values['MAX_DYNAMIC_RESULT_SETS'] = new_integer_value(0)
	values['SECURITY_TYPE'] = new_varchar_value(if procedure.rights == '' {
		'DEFINER'
	} else {
		procedure.rights
	})
	for i, line in routines_columns().split_into_lines() {
		if value := values[line.trim_space().all_before(' ')] {
			row[i] = value
		}
	}

	return row
}

// routines_data_type_columns are the columns of the ROUTINES view from
// DATA_TYPE to INTERVAL_PRECISION, which describe the result of a function (see
// routine_data_type). A procedure has no result, so they are NULL.
const routines_data_type_columns = ['DATA_TYPE', 'CHARACTER_MAXIMUM_LENGTH', 'CHARACTER_OCTET_LENGTH',
	'CHARACTER_SET_CATALOG', 'CHARACTER_SET_SCHEMA', 'CHARACTER_SET_NAME', 'COLLATION_CATALOG',
	'COLLATION_SCHEMA', 'COLLATION_NAME', 'NUMERIC_PRECISION', 'NUMERIC_PRECISION_RADIX',
	'NUMERIC_SCALE', 'DATETIME_PRECISION', 'INTERVAL_TYPE', 'INTERVAL_PRECISION']

// routines_columns returns the columns of the ROUTINES view, which
// VSQL.FUNCTIONS also has (see register_functions_views).
fn routines_columns() string {
	id := information_schema_sql_identifier
	cd := information_schema_character_data
	cn := information_schema_cardinal_number
	yn := information_schema_yes_or_no
	ts := information_schema_time_stamp
	return '		SPECIFIC_CATALOG ${id} NOT NULL,
		SPECIFIC_SCHEMA ${id} NOT NULL,
		SPECIFIC_NAME ${id} NOT NULL,
		ROUTINE_CATALOG ${id},
		ROUTINE_SCHEMA ${id},
		ROUTINE_NAME ${id},
		ROUTINE_TYPE ${cd} NOT NULL,
		MODULE_CATALOG ${id},
		MODULE_SCHEMA ${id},
		MODULE_NAME ${id},
		UDT_CATALOG ${id},
		UDT_SCHEMA ${id},
		UDT_NAME ${id},
		DATA_TYPE ${cd},
		CHARACTER_MAXIMUM_LENGTH ${cn},
		CHARACTER_OCTET_LENGTH ${cn},
		CHARACTER_SET_CATALOG ${id},
		CHARACTER_SET_SCHEMA ${id},
		CHARACTER_SET_NAME ${id},
		COLLATION_CATALOG ${id},
		COLLATION_SCHEMA ${id},
		COLLATION_NAME ${id},
		NUMERIC_PRECISION ${cn},
		NUMERIC_PRECISION_RADIX ${cn},
		NUMERIC_SCALE ${cn},
		DATETIME_PRECISION ${cn},
		INTERVAL_TYPE ${cd},
		INTERVAL_PRECISION ${cn},
		TYPE_UDT_CATALOG ${id},
		TYPE_UDT_SCHEMA ${id},
		TYPE_UDT_NAME ${id},
		SCOPE_CATALOG ${id},
		SCOPE_SCHEMA ${id},
		SCOPE_NAME ${id},
		MAXIMUM_CARDINALITY ${cn},
		DTD_IDENTIFIER ${id},
		ROUTINE_BODY ${cd} NOT NULL,
		ROUTINE_DEFINITION ${cd},
		EXTERNAL_NAME ${id},
		EXTERNAL_LANGUAGE ${cd},
		PARAMETER_STYLE ${cd},
		IS_DETERMINISTIC ${yn} NOT NULL,
		SQL_DATA_ACCESS ${cd} NOT NULL,
		IS_NULL_CALL ${yn},
		SQL_PATH ${cd},
		SCHEMA_LEVEL_ROUTINE ${yn},
		MAX_DYNAMIC_RESULT_SETS ${cn},
		IS_USER_DEFINED_CAST ${yn},
		IS_IMPLICITLY_INVOCABLE ${yn},
		SECURITY_TYPE ${cd},
		TO_SQL_SPECIFIC_CATALOG ${id},
		TO_SQL_SPECIFIC_SCHEMA ${id},
		TO_SQL_SPECIFIC_NAME ${id},
		AS_LOCATOR ${yn},
		CREATED ${ts},
		LAST_ALTERED ${ts},
		NEW_SAVEPOINT_LEVEL ${yn},
		IS_UDT_DEPENDENT ${yn} NOT NULL,
		RESULT_CAST_FROM_DATA_TYPE ${cd},
		RESULT_CAST_AS_LOCATOR ${yn},
		RESULT_CAST_CHAR_MAX_LENGTH ${cn},
		RESULT_CAST_CHAR_OCTET_LENGTH ${cn},
		RESULT_CAST_CHAR_SET_CATALOG ${id},
		RESULT_CAST_CHAR_SET_SCHEMA ${id},
		RESULT_CAST_CHARACTER_SET_NAME ${id},
		RESULT_CAST_COLLATION_CATALOG ${id},
		RESULT_CAST_COLLATION_SCHEMA ${id},
		RESULT_CAST_COLLATION_NAME ${id},
		RESULT_CAST_NUMERIC_PRECISION ${cn},
		RESULT_CAST_NUMERIC_RADIX ${cn},
		RESULT_CAST_NUMERIC_SCALE ${cn},
		RESULT_CAST_DATETIME_PRECISION ${cn},
		RESULT_CAST_INTERVAL_TYPE ${cd},
		RESULT_CAST_INTERVAL_PRECISION ${cn},
		RESULT_CAST_TYPE_UDT_CATALOG ${id},
		RESULT_CAST_TYPE_UDT_SCHEMA ${id},
		RESULT_CAST_TYPE_UDT_NAME ${id},
		RESULT_CAST_SCOPE_CATALOG ${id},
		RESULT_CAST_SCOPE_SCHEMA ${id},
		RESULT_CAST_SCOPE_NAME ${id},
		RESULT_CAST_MAX_CARDINALITY ${cn},
		RESULT_CAST_DTD_IDENTIFIER ${id}'
}

// routines_view_row returns a row of the ROUTINES view (or VSQL.FUNCTIONS) for
// a function. Its routine schema is empty for a function that is not in a
// schema, such as UPPER. external is the CREATE FUNCTION of a function that
// create_function registered.
fn routines_view_row(catalog_name string, specific_name string, routine_schema string, f Func, routine_external ?&ExternalFunction, casts []UserDefinedCast) []Value {
	// The CREATE FUNCTION of a function that create_function registered gives
	// PARAMETER STYLE SQL (the implicit style), RETURNS NULL ON NULL INPUT or
	// not, and the EXTERNAL NAME.
	mut external_name := f.name
	mut parameter_style := 'GENERAL'
	mut called_on_null_input := f.called_on_null_input
	mut security := 'IMPLEMENTATION DEFINED'
	mut as_locator := false
	if external := routine_external {
		external_name = external.external_name
		parameter_style = 'SQL'
		called_on_null_input = external.called_on_null_input
		security = external.security
		as_locator = external.returns_locator
	}
	null_varchar := new_null_value(.is_varchar)
	null_integer := new_null_value(.is_integer)
	function_casts := casts.filter(it.is_function(routine_schema, f))
	mut row := [
		new_varchar_value(catalog_name), // SPECIFIC_CATALOG
		new_varchar_value(vsql_schema_name), // SPECIFIC_SCHEMA
		new_varchar_value(specific_name), // SPECIFIC_NAME
		if routine_schema == '' { null_varchar } else { new_varchar_value(catalog_name) }, // ROUTINE_CATALOG
		if routine_schema == '' { null_varchar } else { new_varchar_value(routine_schema) }, // ROUTINE_SCHEMA
		new_varchar_value(f.name), // ROUTINE_NAME
		new_varchar_value('FUNCTION'), // ROUTINE_TYPE
		null_varchar, // MODULE_CATALOG
		null_varchar, // MODULE_SCHEMA
		null_varchar, // MODULE_NAME
		null_varchar, // UDT_CATALOG
		null_varchar, // UDT_SCHEMA
		null_varchar, // UDT_NAME
	]
	row << routine_data_type(catalog_name, f.return_type)
	// TYPE_UDT_CATALOG, TYPE_UDT_SCHEMA and TYPE_UDT_NAME.
	row << udt_name_values(catalog_name, f.return_type)
	row << [
		null_varchar, // SCOPE_CATALOG
		null_varchar, // SCOPE_SCHEMA
		null_varchar, // SCOPE_NAME
		null_integer, // MAXIMUM_CARDINALITY
		new_varchar_value('0'), // DTD_IDENTIFIER
		new_varchar_value('EXTERNAL'), // ROUTINE_BODY
		null_varchar, // ROUTINE_DEFINITION
		new_varchar_value(external_name), // EXTERNAL_NAME
		new_varchar_value('C'), // EXTERNAL_LANGUAGE
		new_varchar_value(parameter_style), // PARAMETER_STYLE
		yes_or_no(f.is_deterministic), // IS_DETERMINISTIC
		new_varchar_value('NO SQL'), // SQL_DATA_ACCESS
		yes_or_no(!called_on_null_input), // IS_NULL_CALL
		null_varchar, // SQL_PATH
		yes_or_no(true), // SCHEMA_LEVEL_ROUTINE
		new_integer_value(0), // MAX_DYNAMIC_RESULT_SETS
		yes_or_no(function_casts.len > 0), // IS_USER_DEFINED_CAST
		if function_casts.len > 0 {
			yes_or_no(function_casts.any(it.is_assignment))
		} else {
			null_varchar
		}, // IS_IMPLICITLY_INVOCABLE
		new_varchar_value(security), // SECURITY_TYPE
		null_varchar, // TO_SQL_SPECIFIC_CATALOG
		null_varchar, // TO_SQL_SPECIFIC_SCHEMA
		null_varchar, // TO_SQL_SPECIFIC_NAME
		yes_or_no(as_locator), // AS_LOCATOR
		new_null_value(.is_timestamp_with_time_zone), // CREATED
		new_null_value(.is_timestamp_with_time_zone), // LAST_ALTERED
		null_varchar, // NEW_SAVEPOINT_LEVEL
		yes_or_no(false), // IS_UDT_DEPENDENT
	]
	// RESULT_CAST_FROM_DATA_TYPE to RESULT_CAST_DTD_IDENTIFIER.
	for column in routines_result_cast_columns {
		row << if column.ends_with('LENGTH') || column.ends_with('PRECISION')
			|| column.ends_with('RADIX') || column.ends_with('SCALE')
			|| column.ends_with('CARDINALITY') {
			null_integer
		} else {
			null_varchar
		}
	}

	return row
}

const routines_result_cast_columns = ['RESULT_CAST_FROM_DATA_TYPE', 'RESULT_CAST_AS_LOCATOR',
	'RESULT_CAST_CHAR_MAX_LENGTH', 'RESULT_CAST_CHAR_OCTET_LENGTH', 'RESULT_CAST_CHAR_SET_CATALOG',
	'RESULT_CAST_CHAR_SET_SCHEMA', 'RESULT_CAST_CHARACTER_SET_NAME', 'RESULT_CAST_COLLATION_CATALOG',
	'RESULT_CAST_COLLATION_SCHEMA', 'RESULT_CAST_COLLATION_NAME', 'RESULT_CAST_NUMERIC_PRECISION',
	'RESULT_CAST_NUMERIC_RADIX', 'RESULT_CAST_NUMERIC_SCALE', 'RESULT_CAST_DATETIME_PRECISION',
	'RESULT_CAST_INTERVAL_TYPE', 'RESULT_CAST_INTERVAL_PRECISION', 'RESULT_CAST_TYPE_UDT_CATALOG',
	'RESULT_CAST_TYPE_UDT_SCHEMA', 'RESULT_CAST_TYPE_UDT_NAME', 'RESULT_CAST_SCOPE_CATALOG',
	'RESULT_CAST_SCOPE_SCHEMA', 'RESULT_CAST_SCOPE_NAME', 'RESULT_CAST_MAX_CARDINALITY',
	'RESULT_CAST_DTD_IDENTIFIER']

// routine_data_type returns the values of the ROUTINES and PARAMETERS views,
// from DATA_TYPE to INTERVAL_PRECISION, that describe the data type of a
// result or a parameter. They are the same as the COLUMNS view (see
// data_type_descriptor), in a different order. A character string parameter
// or result can have all lengths, so its maximum length is the longest
// character string.
fn routine_data_type(catalog_name string, t Type) []Value {
	mut typ := t
	if typ.typ.is_string() && typ.size == 0 {
		typ.size = max_character_length
	}
	d := data_type_descriptor(catalog_name, typ)
	// DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, CHARACTER_OCTET_LENGTH, then the
	// character set and collation, then NUMERIC_PRECISION to INTERVAL_PRECISION.
	return [d[0], d[1], d[2], d[9], d[10], d[11], d[12], d[13], d[14], d[3], d[4], d[5], d[6],
		d[7], d[8]]
}

// variadic_data_type is routine_data_type for the parameter of a variadic
// function (see Func.is_variadic). It is an ARRAY, without a maximum
// cardinality, and without the type of its elements. Thus, all of the other
// columns are NULL.
fn variadic_data_type(catalog_name string) []Value {
	mut values := [new_varchar_value('ARRAY')]
	for v in routine_data_type(catalog_name, Type{ typ: SQLType.is_varchar })[1..] {
		values << new_null_value(v.typ.typ)
	}

	return values
}

// ISO/IEC 9075-11:2006, 5.35, PARAMETERS view
//
// The PARAMETERS view has a row for each parameter of each routine in the
// ROUTINES view. The order is the same as ROUTINES, and then the ordinal
// position of the parameter (Description, 2 of ISO/IEC 9075-11:2006, 6.31,
// PARAMETERS base table). Each parameter is an IN parameter (Description, 4).
// It is not a RESULT parameter (Description, 5). AS_LOCATOR is YES for a
// parameter that is AS LOCATOR (Description, 6).
//
// A parameter has a name if it has one in the CREATE FUNCTION (Description,
// 7.a). If not, PARAMETER_NAME is NULL (Description, 7.b). There are no
// transforms, so the from-sql and to-sql routines are NULL (Description, 8 and
// 9).
//
// VSQL.FUNCTION_PARAMETERS also has the parameters of the built-in functions,
// with the names of builtin_arg_names. A variadic function, such as CONCAT,
// has a last parameter with the name VARIADIC for its remaining arguments (see
// Func.is_variadic). The standard does not have variadic routines, so this
// parameter is an ARRAY, without a maximum cardinality (MAXIMUM_CARDINALITY is
// NULL) or other type information.
//
// The DTD_IDENTIFIER is the ordinal position of the parameter, because the
// DTD_IDENTIFIER of the result is 0 (see ROUTINES).
fn (mut catalog CatalogConnection) register_parameters_view() ! {
	c := &catalog
	catalog.add_information_schema_table('CREATE TABLE PARAMETERS (\n${parameters_columns()}\n)',
		fn [c] (mut t VirtualTable) ! {
			for function in c.storage.all_sql_functions(c.catalog_name)! {
				for row in parameters_view_rows(c.catalog_name, function.specific_name(),
					function.func(), []) {
					mut parameter := row.clone()
					parameter[1] = new_varchar_value(function.name.schema_name) // SPECIFIC_SCHEMA
					t.next_values(parameter)
				}
			}
			for procedure in c.storage.all_sql_procedures(c.catalog_name)! {
				func := Func{
					name:        procedure.name.entity_name
					arg_types:   procedure.parameters.map(it.typ)
					arg_names:   procedure.parameters.map(it.name)
					return_type: Type{ typ: SQLType.is_varchar }
				}
				for i, row in parameters_view_rows(c.catalog_name, procedure.specific_name(),
					func, []) {
					mut parameter := row.clone()
					parameter[1] = new_varchar_value(procedure.name.schema_name) // SPECIFIC_SCHEMA
					parameter[4] = new_varchar_value(procedure.parameters[i].mode.str()) // PARAMETER_MODE
					t.next_values(parameter)
				}
			}
			for routine in t.conn.vsql_routines() {
				for row in parameters_view_rows(c.catalog_name, routine.specific_name, routine.func,
					routine.external.parameter_locators) {
					t.next_values(row)
				}
			}
			t.done()
		})!
}

// parameters_columns returns the columns of the PARAMETERS view, which
// VSQL.FUNCTION_PARAMETERS also has (see register_functions_views).
fn parameters_columns() string {
	id := information_schema_sql_identifier
	cd := information_schema_character_data
	cn := information_schema_cardinal_number
	yn := information_schema_yes_or_no
	return '		SPECIFIC_CATALOG ${id} NOT NULL,
		SPECIFIC_SCHEMA ${id} NOT NULL,
		SPECIFIC_NAME ${id} NOT NULL,
		ORDINAL_POSITION ${cn} NOT NULL,
		PARAMETER_MODE ${cd},
		IS_RESULT ${yn},
		AS_LOCATOR ${yn},
		PARAMETER_NAME ${id},
		FROM_SQL_SPECIFIC_CATALOG ${id},
		FROM_SQL_SPECIFIC_SCHEMA ${id},
		FROM_SQL_SPECIFIC_NAME ${id},
		TO_SQL_SPECIFIC_CATALOG ${id},
		TO_SQL_SPECIFIC_SCHEMA ${id},
		TO_SQL_SPECIFIC_NAME ${id},
		DATA_TYPE ${cd},
		CHARACTER_MAXIMUM_LENGTH ${cn},
		CHARACTER_OCTET_LENGTH ${cn},
		CHARACTER_SET_CATALOG ${id},
		CHARACTER_SET_SCHEMA ${id},
		CHARACTER_SET_NAME ${id},
		COLLATION_CATALOG ${id},
		COLLATION_SCHEMA ${id},
		COLLATION_NAME ${id},
		NUMERIC_PRECISION ${cn},
		NUMERIC_PRECISION_RADIX ${cn},
		NUMERIC_SCALE ${cn},
		DATETIME_PRECISION ${cn},
		INTERVAL_TYPE ${cd},
		INTERVAL_PRECISION ${cn},
		UDT_CATALOG ${id},
		UDT_SCHEMA ${id},
		UDT_NAME ${id},
		SCOPE_CATALOG ${id},
		SCOPE_SCHEMA ${id},
		SCOPE_NAME ${id},
		MAXIMUM_CARDINALITY ${cn},
		DTD_IDENTIFIER ${id}'
}

// parameters_view_rows returns the rows of the PARAMETERS view (or
// VSQL.FUNCTION_PARAMETERS) for the parameters of a function. locators are
// true for the parameters that are AS LOCATOR (see
// ExternalFunction.parameter_locators). They are empty for a function that
// create_function did not register.
fn parameters_view_rows(catalog_name string, specific_name string, f Func, locators []bool) [][]Value {
	null_varchar := new_null_value(.is_varchar)
	mut rows := [][]Value{}
	parameters := f.arg_types.len + if f.is_variadic { 1 } else { 0 }
	for i in 0 .. parameters {
		is_variadic := i == f.arg_types.len
		name := if is_variadic {
			variadic_parameter_name
		} else if i < f.arg_names.len && f.arg_names[i] != '' {
			f.arg_names[i]
		} else {
			''
		}
		mut row := [
			new_varchar_value(catalog_name), // SPECIFIC_CATALOG
			new_varchar_value(vsql_schema_name), // SPECIFIC_SCHEMA
			new_varchar_value(specific_name), // SPECIFIC_NAME
			new_integer_value(i + 1), // ORDINAL_POSITION
			new_varchar_value('IN'), // PARAMETER_MODE
			yes_or_no(false), // IS_RESULT
			yes_or_no(i < locators.len && locators[i]), // AS_LOCATOR
			if name == '' { null_varchar } else { new_varchar_value(name) }, // PARAMETER_NAME
			null_varchar, // FROM_SQL_SPECIFIC_CATALOG
			null_varchar, // FROM_SQL_SPECIFIC_SCHEMA
			null_varchar, // FROM_SQL_SPECIFIC_NAME
			null_varchar, // TO_SQL_SPECIFIC_CATALOG
			null_varchar, // TO_SQL_SPECIFIC_SCHEMA
			null_varchar, // TO_SQL_SPECIFIC_NAME
		]
		row << if is_variadic {
			variadic_data_type(catalog_name)
		} else {
			routine_data_type(catalog_name, f.arg_types[i])
		}
		// UDT_CATALOG, UDT_SCHEMA and UDT_NAME.
		row << udt_name_values(catalog_name, if is_variadic { Type{} } else { f.arg_types[i] })
		row << [
			null_varchar, // SCOPE_CATALOG
			null_varchar, // SCOPE_SCHEMA
			null_varchar, // SCOPE_NAME
			new_null_value(.is_integer), // MAXIMUM_CARDINALITY
			new_varchar_value('${i + 1}'), // DTD_IDENTIFIER
		]
		rows << row
	}

	return rows
}
