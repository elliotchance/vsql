module vsql

// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
//
// This file contains the SQL functions: the functions that CREATE FUNCTION
// creates with a RETURN as their body (see new_sql_function). The file has
// each function, so it is a part of the schema like a view. vsql reads a
// function when a statement calls it (see find_sql_function), and compiles its
// body into the statement (see SqlFunction.compile).
//
// The body resolves its names in the schema of the function, when vsql
// creates the function and when a statement calls it. Thus, a function means
// the same thing for all current schemas.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.12, Routines
// ISO/IEC 9075-2:2023, 4.35, SQL-invoked routines

// sql_function_file_format_version is the Write Version of a file that has an
// SQL function. An older version of vsql ignores the functions, so it could
// drop a schema and keep its functions.
const sql_function_file_format_version = u16(13)

// An SqlFunction is a function that CREATE FUNCTION created with a RETURN as
// its body. The file has it as a CREATE FUNCTION (see bytes).
struct SqlFunction {
	// name has the schema. It has the catalog only after vsql reads the
	// function from the file (see find_sql_function).
	name                 Identifier
	parameters           []SqlParameterDeclaration
	return_type          Type
	called_on_null_input bool
	is_deterministic     bool
	// is_not_deterministic is true only for an explicit NOT DETERMINISTIC (see
	// compile_implicit).
	is_not_deterministic bool
	// implicit_probe is true only while vsql compiles the body to find if it is
	// deterministic (see compile_implicit). The file does not have it.
	implicit_probe bool
	// rights is INVOKER or DEFINER for an <SQL routine spec> with a <rights
	// clause>, and empty without one (which is DEFINER).
	rights string
	// body is the <return value> of the RETURN, as it was written.
	body string
	tid  u64
	// properties are the properties of the function that are not in its
	// definition, such as when it was created (see object_properties). A
	// function that an older version of vsql created has none.
	properties map[string]Value
}

// bytes is the SQL of the function, which the file has. It is always CONTAINS
// SQL, because that is the only SQL-data access that a function with RETURN
// can have (see new_sql_function).
fn (f SqlFunction) bytes() []u8 {
	parameters := f.parameters.map('${delimit_identifier(it.name)} ${it.typ}').join(', ')
	// An explicit NOT DETERMINISTIC is kept, because it is different from no
	// <deterministic characteristic> (see compile_implicit).
	deterministic := if f.is_deterministic {
		' DETERMINISTIC'
	} else if f.is_not_deterministic {
		' NOT DETERMINISTIC'
	} else {
		''
	}
	null_call := if f.called_on_null_input { '' } else { ' RETURNS NULL ON NULL INPUT' }
	rights := if f.rights == '' { '' } else { ' SQL SECURITY ${f.rights}' }

	return 'CREATE FUNCTION ${f.name.storage_sql()}(${parameters}) RETURNS ${f.return_type} CONTAINS SQL${deterministic}${null_call}${rights} RETURN ${escape_definition_strings(f.body)}'.bytes()
}

// new_sql_function_from_bytes reads a Function Object, which is only ever a
// CREATE FUNCTION with a RETURN.
fn (f &Storage) new_sql_function_from_bytes(data []u8, tid u64, catalog_name string) !SqlFunction {
	stmt := parse_definition(data)! as SchemaFunction
	body := stmt.return_statement or {
		return error('a Function Object must be a CREATE FUNCTION with a RETURN')
	}
	mut parameters := []SqlParameterDeclaration{cap: stmt.parameters.len}
	for parameter in stmt.parameters {
		parameters << SqlParameterDeclaration{
			...parameter
			typ: f.routine_type(parameter.typ, parameter.type_name, catalog_name)
		}
	}

	return SqlFunction{
		name:                 Identifier{
			catalog_name: catalog_name
			schema_name:  stmt.name.schema_name
			entity_name:  stmt.name.entity_name
		}
		parameters:           parameters
		return_type:          f.routine_type(stmt.return_type, stmt.return_type_name, catalog_name)
		called_on_null_input: stmt.called_on_null_input
		is_deterministic:     stmt.is_deterministic
		is_not_deterministic: stmt.is_not_deterministic
		rights:               stmt.rights
		body:                 body.text
		tid:                  tid
	}
}

// specific_name is the specific name of the function. It is
// implementation-dependent, but it must be unique in the schema. It is the
// name and the number of the overload, like a routine of the VSQL schema (see
// vsql_routines). vsql does not support overloading, so the number is always
// 1.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.s and 9.u
fn (f SqlFunction) specific_name() string {
	return '${f.name.entity_name}_1'
}

// func is the function that a call finds (see find_function_in). vsql does not
// call its func, because it evaluates the body (see eval_routine).
fn (f SqlFunction) func() Func {
	return Func{
		name:                 f.name.entity_name
		arg_types:            f.parameters.map(it.typ)
		func:                 fn (_ FunctionContext, _ []Value) !Value {
			return error('an SQL function has no V function')
		}
		return_type:          f.return_type
		called_on_null_input: f.called_on_null_input
		is_deterministic:     f.is_deterministic
		arg_names:            f.parameters.map(it.name)
	}
}

// parameter_table is a table with the name of the function, which has a column
// for each parameter. The body is compiled with this table in scope. Thus, the
// body can use a parameter by its name, or with the name of the function as
// its qualifier (Feature T325, see check_qualified_parameter). The values of a
// call are a row of this table (see parameter_row).
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 17 and 18
fn (f SqlFunction) parameter_table() Table {
	return sql_routine_parameter_table(f.name, f.parameters)
}

// sql_routine_parameter_table is the table of the parameters of a routine
// called name, which has a column for each parameter. It is the table that the
// body of the routine sees (see SqlFunction.parameter_table).
fn sql_routine_parameter_table(name Identifier, parameters []SqlParameterDeclaration) Table {
	return Table{
		name:    name
		columns: parameters.map(Column{
			name: Identifier{
				catalog_name:    name.catalog_name
				schema_name:     name.schema_name
				entity_name:     name.entity_name
				sub_entity_name: it.name
			}
			typ:  it.typ
		})
	}
}

// parameter_row is the row of parameter_table that has the arguments of a
// call. Each argument already has the type of its parameter.
fn (f SqlFunction) parameter_row(args []Value) Row {
	return sql_routine_parameter_row(f.name, f.parameters, args)
}

// sql_routine_parameter_row is the row of sql_routine_parameter_table that has
// the arguments of a call (see SqlFunction.parameter_row).
fn sql_routine_parameter_row(name Identifier, parameters []SqlParameterDeclaration, args []Value) Row {
	mut data := map[string]Value{}
	for i, param in parameters {
		data[Identifier{
			...name
			sub_entity_name: param.name
		}.id()] = args[i]
	}

	return new_row(data)
}

// return_statement is the RETURN of the function.
fn (f SqlFunction) return_statement() !ReturnStatement {
	stmt := parse_definition(f.bytes())! as SchemaFunction

	return stmt.return_statement or { error('function ${f.name} has no RETURN') }
}

// compile compiles the body of the function, for CREATE FUNCTION and for each
// call. The name of the function must have its catalog. The body cannot have:
//
// - A subquery, because the function is CONTAINS SQL (see new_sql_function).
// - A parameter (see SchemaFunction.create).
// - An aggregate function, because the body has no group of rows.
// - A NEXT VALUE FOR. vsql does not support it in a function yet.
// - A potential source of non-determinism, if the function is DETERMINISTIC.
//   This is implementation-defined (IA077). vsql does not permit it, because
//   the CHECK constraints that call the function depend on it.
//
// A NULL has the type of the result. vsql assigns the value of the body to the
// result (see eval_routine). Thus, the type of the body must be assignable to
// the type of the result.
//
// The body does not use what the statement that calls it uses:
//
// - The columns of the parameter table are not columns of the query (see
//   Connection.collect_columns).
// - The routines that the body calls are not routines that a view uses (see
//   ViewUsage).
//
// usage gets the routines that the body calls, unless it is nil. at_definition
// is true for the compile of CREATE FUNCTION, which flags the parameter
// references that use Feature T325.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 23.e
// ISO/IEC 9075-2:2023, 16.2, <return statement>, Syntax Rules, 2 and 4
fn (f SqlFunction) compile(mut conn Connection, catalog_name string, usage &ViewUsage, at_definition bool) !BoundExpr {
	function := SqlFunction{
		...f
		name: Identifier{
			...f.name
			catalog_name: catalog_name
		}
	}
	body := function.return_statement()!
	table := function.parameter_table()

	scope := conn.enter_view(function.name)
	conn.next_value_not_allowed = 'a function'
	nondeterministic_not_allowed := conn.nondeterministic_not_allowed
	conn.nondeterministic_not_allowed = if function.implicit_probe {
		implicit_deterministic_probe
	} else if function.is_deterministic {
		'a DETERMINISTIC function'
	} else {
		''
	}
	view_usage := conn.view_usage
	conn.view_usage = usage
	collect_columns := conn.collect_columns
	conn.collect_columns = false
	defer {
		conn.leave_view(scope)
		conn.nondeterministic_not_allowed = nondeterministic_not_allowed
		conn.view_usage = view_usage
		conn.collect_columns = collect_columns
	}

	mut c := Compiler{
		conn:      conn
		params:    map[string]Value{}
		tables:    {
			table.name.id(): conn.own(&Table{
				...table
			})
		}
		context:   table.name
		clause:    .routine_body
		null_type: function.return_type
		routine:   if at_definition {
			RoutineScope{
				name:       function.name
				parameters: function.parameters.map(it.name)
			}
		} else {
			RoutineScope{}
		}
	}
	result := if value := body.value {
		value.compile(mut c)!
	} else {
		NullSpecification{}.compile(mut c)!
	}
	compiled := c.with_assignment_cast(result, function.return_type)!
	check_no_aggregate(compiled.contains_agg, 'a function')!

	// ISO/IEC 9075-2:2023, 9.2, Store assignment, Syntax Rules, 3
	check_assignable(compiled.typ, function.return_type) or {
		return sqlstate_42804('in RETURN of ${function.name}', function.return_type.str(),
			compiled.typ.str())
	}

	return compiled
}

fn sql_function_object_key(name Identifier) []u8 {
	return 'K${name.storage_id()}'.bytes()
}

// find_sql_function returns the function with the name (and true), or false if
// the schema of the name does not have one.
fn (f &Storage) find_sql_function(name Identifier) !(SqlFunction, bool) {
	key := sql_function_object_key(name)
	for object in f.read_visible_objects(key, key)! {
		function := SqlFunction{
			...f.new_sql_function_from_bytes(object.value, object.tid, name.catalog_name)!
			properties: f.object_properties(key, object.tid)!
		}
		return function, true
	}

	return SqlFunction{}, false
}

// all_sql_functions returns the functions of the catalog, ordered by schema and
// name.
fn (f &Storage) all_sql_functions(catalog_name string) ![]SqlFunction {
	mut functions := []SqlFunction{}
	for object in f.read_visible_objects('K'.bytes(), 'L'.bytes())! {
		functions << SqlFunction{
			...f.new_sql_function_from_bytes(object.value, object.tid, catalog_name)!
			properties: f.object_properties(object.key, object.tid)!
		}
	}
	functions.sort_with_compare(fn (a &SqlFunction, b &SqlFunction) int {
		if a.name.schema_name != b.name.schema_name {
			return a.name.schema_name.compare(b.name.schema_name)
		}
		return a.name.entity_name.compare(b.name.entity_name)
	})

	return functions
}

// create_sql_function adds the function to the file.
fn (mut f Storage) create_sql_function(function SqlFunction) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// A function that a different active transaction created or dropped is not
	// visible (see check_concurrent_name).
	key := sql_function_object_key(function.name)
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on function ${function.name}')
	}

	if f.header.write_version < sql_function_file_format_version {
		f.header.write_version = sql_function_file_format_version
	}

	f.btree.add(new_page_object(key, f.transaction_id, 0, function.bytes()))!
	f.add_object_properties(key, function.properties)!
	f.schema_changed()!
}

fn (mut f Storage) delete_sql_function(function SqlFunction) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := sql_function_object_key(function.name)
	f.btree.expire(key, function.tid, f.transaction_id)!
	f.expire_object_properties(key, function.tid)!
	f.schema_changed()!
}

// resolve_function_identifier returns the full name of an SQL function, which can
// be temporary.
fn (mut conn Connection) resolve_function_identifier(name Identifier) !Identifier {
	return conn.temporary_object(`K`, name) or { conn.resolve_schema_identifier(name)! }
}

// find_sql_function_call returns the function in the schema (the current
// schema when schema_name is empty) that a call with the name and arguments
// uses. It is none when the schema does not have a function with the name,
// or when the arguments cannot be cast to its parameters (see function_cost).
fn (mut conn Connection) find_sql_function_call(schema_name string, func_name string, arg_types []Type) !(SqlFunction, bool) {
	called := Identifier{
		schema_name: schema_name
		entity_name: func_name
	}
	name := conn.resolve_function_identifier(called) or { return SqlFunction{}, false }
	if name.schema_name in system_schema_names {
		return SqlFunction{}, false
	}
	catalog := conn.catalog_for(name)
	function, found := catalog.storage.find_sql_function(name)!
	if !found {
		return SqlFunction{}, false
	}
	function_cost(function.func(), arg_types) or { return SqlFunction{}, false }

	return function, true
}

// sql_function_candidates returns the SQL function that a call with the name and
// number of arguments can use. The types of the arguments are not known (see
// Compiler.argument_types). A schema cannot have two SQL functions with the same
// name. Thus, there is one function at most. The VSQL schema and the
// INFORMATION_SCHEMA have no SQL functions.
fn (mut conn Connection) sql_function_candidates(schema_name string, func_name string, arguments int) ![]Func {
	name := conn.resolve_function_identifier(Identifier{
		schema_name: schema_name
		entity_name: func_name
	}) or { return [] }
	function, found := conn.catalog_for(name).storage.find_sql_function(name)!
	if found && function.func().arg_types.len == arguments {
		return [function.func()]
	}

	return []
}

// compile_sql_function_call compiles a call of an SQL function. The arguments
// are already compiled. vsql compiles the body of the function for each call,
// so the body uses the functions and types that exist now.
fn (mut c Compiler) compile_sql_function_call(e RoutineInvocation, found_func Func, function SqlFunction, args []BoundExpr, arg_types []Type) !BoundExpr {
	if e.distinct || e.filter != none {
		return sqlstate_42601('${e.function_name} is not an aggregate function')
	}
	if !isnil(c.conn.view_usage) {
		c.conn.view_usage.add_routine(function.name.schema_name, function.specific_name())
	}
	// A function without a <deterministic characteristic> is NOT DETERMINISTIC
	// (thus, a CHECK constraint cannot call it). But if its body is
	// deterministic, vsql optimizes it like a DETERMINISTIC function (see
	// compile_implicit). The body of such a function can call it too.
	implicit_body := function.compile_implicit(mut c.conn)
	is_implicit := implicit_body != none
	if !function.is_deterministic {
		if !is_implicit || c.conn.nondeterministic_not_allowed != implicit_deterministic_probe {
			c.check_deterministic('non-deterministic function ${e.function_name}')!
		}
		if !is_implicit {
			c.conn.nondeterministic_subqueries()
		}
	}
	is_deterministic := function.is_deterministic || is_implicit

	body := implicit_body or {
		function.compile(mut c.conn, function.name.catalog_name, unsafe { nil }, false)!
	}

	// Two calls of a DETERMINISTIC function with the same arguments are the
	// same expression (see same_expr). The op has the specific name, because
	// two schemas can have a function with the same name.
	op := if is_deterministic {
		'FUNCTION ${function.name.catalog_name}.${function.name.schema_name}.${function.specific_name()}(${arg_types.map(it.str()).join(', ')})'
	} else {
		''
	}

	// A call of a DETERMINISTIC function with constant arguments is a constant
	// expression, which vsql calculates one time (see fold and
	// custom_function_folds).
	return BoundExpr{
		...bound_expr(op, function.return_type, args, RoutineData{
			func:          &Func{
				...found_func
			}
			func_name:     e.function_name
			arg_types:     arg_types
			is_external:   true
			return_type:   function.return_type
			body:          c.conn.own(&BoundExpr{
				...body
			})
			sql_function:  c.conn.own(&SqlFunction{
				...function
			})
			// See FunctionResults.
			keeps_results: is_deterministic
				&& c.conn.optimization_enabled(optimization_function_results)
			is_implicit:   is_implicit
		}, eval_routine)
		constant: is_deterministic && args.all(it.constant) && c.conn.custom_function_folds()
	}.fold(mut c)
}

// custom_function_folds is true if a call of a DETERMINISTIC function that is
// not built-in can be a constant expression (Q101-08). When the optimization
// is off, the call is not a constant. Thus, an expression that contains it is
// not a constant, and vsql calls the function for each row. This is different
// from the other codes of Q101, because vsql cannot check the DETERMINISTIC of
// a function that create_function registered.
fn (conn &Connection) custom_function_folds() bool {
	return conn.optimization_enabled(optimization_constant_function)
}

// implicit_deterministic_probe is Connection.nondeterministic_not_allowed
// while vsql compiles a body in compile_implicit.
const implicit_deterministic_probe = 'a function that has a deterministic body'

// compile_implicit returns the compiled body of a function that has no
// <deterministic characteristic>, if the body has no potential source of
// non-determinism (optimization Q104-02). It is none for each other function.
//
// Such a function is NOT DETERMINISTIC, which is the default. But vsql finds
// that it always has the same result for the same arguments, with the same
// check as for DETERMINISTIC (see compile). Thus, vsql can optimize a call of
// it like a call of a DETERMINISTIC function. An explicit NOT DETERMINISTIC
// stops this.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.e
fn (f SqlFunction) compile_implicit(mut conn Connection) ?BoundExpr {
	if f.is_deterministic || f.is_not_deterministic
		|| !conn.optimization_enabled(optimization_implicit_deterministic) {
		return none
	}

	probe := SqlFunction{
		...f
		implicit_probe: true
	}
	return probe.compile(mut conn, f.name.catalog_name, unsafe { nil }, false) or { return none }
}
