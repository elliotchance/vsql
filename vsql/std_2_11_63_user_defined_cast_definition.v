module vsql

import time

// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>
//
// This file contains CREATE CAST, and the user-defined cast that it creates.
//
// The source and target data type identify a user-defined cast. It has no name.
// Thus, it is in the catalog, not in a schema (the same as in PostgreSQL). See
// Storage.casts.

// casts_file_format_version is the Write Version of a file with a cast. An
// older version of vsql ignores the cast. Thus, it would check a CHECK that uses
// the cast with the built-in CAST (see "Compatibility" in the "File Format"
// docs).
const casts_file_format_version = u16(15)

// UserDefinedCast is a <user-defined cast descriptor>: a cast from source to
// target with the function that does it.
struct UserDefinedCast {
mut:
	// tid is the transaction ID that created this cast.
	tid u64
	// source is the data type of the value that is cast.
	source Type
	// target is the data type of the result.
	target Type
	// function_name is the <routine name> of the <cast function>. Its schema is
	// the schema of an SQL function, VSQL, or empty (see check_cast_function).
	function_name Identifier
	// catalog_name is the catalog that has the cast. The file does not have it.
	catalog_name string
	// is_assignment is AS ASSIGNMENT. A store assignment, such as an INSERT, also
	// uses the cast. Without it, only an explicit CAST uses the cast.
	is_assignment bool
}

// str is the CREATE CAST statement with a semicolon at the end, such as:
//
//   CREATE CAST (INTEGER AS CHARACTER VARYING) WITH FUNCTION "VSQL"."FOO";
fn (c UserDefinedCast) str() string {
	return c.sql() + ';'
}

// sql is the CREATE CAST statement without the semicolon, which the file has
// (see definition_bytes).
fn (c UserDefinedCast) sql() string {
	assignment := if c.is_assignment { ' AS ASSIGNMENT' } else { '' }

	return 'CREATE CAST (${cast_type_sql(c.source)} AS ${cast_type_sql(c.target)}) WITH FUNCTION ${c.function_name.storage_sql()}${assignment}'
}

// definition_bytes is how the cast is stored in the file: its CREATE CAST
// statement.
fn (c UserDefinedCast) definition_bytes() []u8 {
	return c.sql().bytes()
}

// new_user_defined_cast_from_bytes reads a cast from the file (see
// definition_bytes). It does not check the cast function again, because a
// function that create_function registered is not there when vsql reads the
// file. The distinct types must already be in f.
fn (f &Storage) new_user_defined_cast_from_bytes(definition_data []u8, tid u64, catalog_name string) !UserDefinedCast {
	stmt := parse_definition(definition_data)!
	if stmt is UserDefinedCastDefinition {
		return UserDefinedCast{
			source:        cast_type(f.routine_type(stmt.source.typ, stmt.source.type_name,
				catalog_name))
			target:        cast_type(f.routine_type(stmt.target.typ, stmt.target.type_name,
				catalog_name))
			function_name: stmt.function_name
			catalog_name:  catalog_name
			is_assignment: stmt.is_assignment
			tid:           tid
		}
	}

	return sqlstate_xx001('not a cast definition: ${definition_data.bytestr()}')
}

// cast_type is the data type of a cast without the parts that do not change
// which values it can cast. Those parts are NOT NULL, and the length or
// precision. Thus, a cast from CHARACTER VARYING can cast a CHARACTER. A
// function that takes a CHARACTER VARYING parameter can take a CHARACTER
// argument (see function_arg_type). An interval keeps its qualifier, because
// it changes the value. The name of a distinct type is enough to identify it.
fn cast_type(t Type) Type {
	if t.is_distinct() {
		return Type{
			typ:      function_arg_type(t)
			distinct: t.distinct
		}
	}
	if t.typ.is_interval() {
		return Type{
			typ:   t.typ
			size:  t.size
			scale: t.scale
		}
	}

	return Type{
		typ: function_arg_type(t)
	}
}

// cast_type_sql is a data type of a cast in a CREATE CAST. BINARY VARYING needs a
// length, which cast_type removes when vsql reads the definition.
fn cast_type_sql(t Type) string {
	return if t.typ == .is_varbinary && !t.is_distinct() {
		'BINARY VARYING(${max_binary_length})'
	} else {
		t.str()
	}
}

// UserDefinedCastDefinition is a <user-defined cast definition>.
struct UserDefinedCastDefinition {
	// source and target are the data types. A distinct type has only its name.
	source        SqlParameterDeclaration
	target        SqlParameterDeclaration
	function_name Identifier
	is_assignment bool
	// parameters have the data types of the parameter list of WITH FUNCTION, if
	// it has one.
	parameters ?[]SqlParameterDeclaration
	// specific is true for WITH SPECIFIC FUNCTION, which names the function by
	// its specific name (see vsql_routines).
	specific bool
	// is_temporary is a CREATE TEMPORARY CAST (V121-02), see
	// v103_temporary_objects.v.
	is_temporary bool
}

fn (stmt UserDefinedCastDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	stmt.create(mut conn)!

	return new_result_msg('CREATE CAST 1', elapsed_parse, t.elapsed())
}

// create creates the cast. The caller must have the write connection open.
fn (stmt UserDefinedCastDefinition) create(mut conn Connection) ! {
	source := conn.cast_operand_type(stmt.source)!
	target := conn.cast_operand_type(stmt.target)!
	catalog_name := conn.catalog().catalog_name
	for typ in [source, target] {
		check_data_type(typ)!
		if !typ.is_distinct() {
			continue
		}
		if stmt.is_temporary {
			return sqlstate_42601('a temporary cast cannot use a distinct type: ${typ}')
		}
		if typ.distinct_name().catalog_name != catalog_name {
			return sqlstate_42601('a cast cannot use a type of a different catalog: ${typ.distinct_name()}')
		}
	}
	mut cast := UserDefinedCast{
		source:        cast_type(source)
		target:        cast_type(target)
		function_name: stmt.function_name
		catalog_name:  catalog_name
		is_assignment: stmt.is_assignment
	}
	// A cast from a type to itself would never be used (the value is already
	// of the target type).
	if cast.source == cast.target {
		return sqlstate_42601('the source and target data type of a cast must be different: ${source}')
	}

	// A permanent cast cannot use a temporary function.
	in_saved_definition := conn.in_saved_definition
	conn.in_saved_definition = !stmt.is_temporary
	defer {
		conn.in_saved_definition = in_saved_definition
	}
	if stmt.specific {
		// WITH SPECIFIC FUNCTION names the function by its specific name.
		cast.function_name = conn.specific_cast_function(cast)!
	} else if parameters := stmt.parameters {
		// WITH FUNCTION has the parameter list of the function, which must be
		// the one parameter of the source type (see cast_function).
		mut types := []Type{cap: parameters.len}
		for parameter in parameters {
			types << conn.cast_operand_type(parameter)!
		}
		if !same_function_arg_types(types, [cast.source]) {
			return sqlstate_42804('for the parameter of cast function ${stmt.function_name}',
				cast.source.str(), types.map(it.str()).join(', '))
		}
	}
	cast = check_cast_function(mut conn, cast)!
	// A cast is not in a schema, so its name has only the catalog.
	name := Identifier{
		catalog_name: if stmt.is_temporary {
			temporary_catalog_name(catalog_name)
		} else {
			catalog_name
		}
		entity_name:  cast_name(cast)
	}

	// CREATE TYPE already created the casts between a distinct type and its
	// source type.
	//
	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Syntax Rules, 3
	if is_distinct_type_cast(source, target) || conn.has_object(`Y`, name)! {
		return duplicate_object(`Y`, cast_name(cast))
	}
	conn.check_name_of_other_connections([`Y`], name)!

	mut catalog := conn.catalog_for(name)
	conn.check_cast_loop(mut catalog, cast)!

	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, General Rules, 1
	catalog.storage.create_user_defined_cast(cast)!
}

// cast_operand_type is the source or target data type of a cast. A name must be
// a distinct type, because a <data type> cannot be a domain.
fn (mut conn Connection) cast_operand_type(declaration SqlParameterDeclaration) !Type {
	name := declaration.type_name
	if name.entity_name == '' {
		return declaration.typ
	}
	distinct := conn.distinct_type(name) or {
		domain := conn.domain(name)!
		return sqlstate_42601('a cast cannot be from or to the domain ${domain.name}')
	}

	return distinct.data_type()
}

// is_distinct_type_cast is true for the two casts that CREATE TYPE creates for a
// distinct type (see check_distinct_cast).
//
// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, General Rules, 2.b
fn is_distinct_type_cast(source Type, target Type) bool {
	return source.is_distinct() != target.is_distinct()
		&& cast_type(source.source_type()) == cast_type(target.source_type())
}

// check_cast_loop returns an error if the function of a new cast uses the cast.
// It would call itself (see UserDefinedCast.routine). The function can also call
// a function, or use a different cast, that uses the new cast. The cast is in the
// catalog only while vsql compiles the function.
fn (mut conn Connection) check_cast_loop(mut catalog CatalogConnection, cast UserDefinedCast) ! {
	key := cast_key(cast.source, cast.target)
	catalog.storage.casts[key] = cast
	defer {
		catalog.storage.casts.delete(key)
	}
	cast.routine(mut conn)!
}

// specific_cast_function is the name of the function with the specific name,
// such as GCD_1. An SQL function is in the schema of the name, or in the current
// schema. A routine of the VSQL schema (see vsql_routines) must have the source
// type as its parameter, because it can have overloads.
fn (mut conn Connection) specific_cast_function(cast UserDefinedCast) !Identifier {
	name := cast.function_name
	specific_name := name.entity_name
	if name.schema_name != vsql_schema_name {
		resolved := conn.resolve_schema_identifier(name)!
		for function in conn.catalog().storage.all_sql_functions(cast.catalog_name)! {
			if function.name.schema_name == resolved.schema_name
				&& function.specific_name() == specific_name {
				return function.name
			}
		}
	}
	for f in conn.funcs {
		if conn.vsql_routine_specific_name(f) == specific_name
			&& same_function_arg_types(f.arg_types, [cast.source]) {
			return Identifier{
				...name
				entity_name: f.name
			}
		}
	}

	return sqlstate_42704('function', specific_name)
}

// cast_function finds the function of a cast, and the SQL function if it is one
// (see Connection.find_function_in). It must have exactly one parameter of the
// source type, and its result must be the target type. The names are in the
// catalog of the cast.
//
// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Syntax Rules, 10, 10.a and 10.b
fn cast_function(mut conn Connection, cast UserDefinedCast) !(Func, SqlFunction, bool) {
	name := cast.function_name
	current_catalog := conn.current_catalog
	conn.current_catalog = permanent_catalog_name(cast.catalog_name)
	defer {
		conn.current_catalog = current_catalog
	}
	f, function, is_sql_function := conn.find_function_in(name.schema_name, name.entity_name,
		[cast.source])!
	if !same_function_arg_types(f.arg_types, [cast.source]) {
		return sqlstate_42804('for the parameter of cast function ${name}', cast.source.str(),
			f.arg_types.map(it.str()).join(', '))
	}
	if !same_function_arg_types([f.return_type], [cast.target]) {
		return sqlstate_42804('for the result of cast function ${name}', cast.target.str(),
			f.return_type.str())
	}

	return f, function, is_sql_function
}

// check_cast_function returns the cast with the full name of its function, or an
// error if the function is not valid (see cast_function). The full name of an SQL
// function or a routine of the VSQL schema has the schema. Thus, a function that
// has the same name, and that is created after the cast, does not replace it.
fn check_cast_function(mut conn Connection, cast UserDefinedCast) !UserDefinedCast {
	f, function, is_sql_function := cast_function(mut conn, cast)!
	// A cast function must be deterministic. It also cannot read or change
	// SQL-data. An EXTERNAL function must be NO SQL (see create_function), an SQL
	// function is CONTAINS SQL (see new_sql_function), and the built-in functions
	// do not use SQL-data.
	//
	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Syntax Rules, 10.d, 10.e and 10.f
	if !f.is_deterministic {
		return sqlstate_42601('the cast function ${cast.function_name} must be deterministic')
	}

	return UserDefinedCast{
		...cast
		function_name: Identifier{
			schema_name: if is_sql_function {
				function.name.schema_name
			} else if f.is_vsql_routine() {
				vsql_schema_name
			} else {
				''
			}
			entity_name: f.name
		}
	}
}

fn (stmt UserDefinedCastDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE CAST')
}

// user_defined_cast_definition is a <user-defined cast definition>, which is
// flagged with S211.
fn (mut p Parser) user_defined_cast_definition() !Stmt {
	p.expect(token_create)!
	is_temporary := p.accept(token_temporary)
	if is_temporary {
		p.flag(vsql_create_temporary_cast)
	}
	p.expect(token_cast)!
	p.expect(token_operator_left_paren)!
	source := p.sql_parameter_type()!
	p.expect(token_as)!
	target := p.sql_parameter_type()!
	p.expect(token_operator_right_paren)!
	p.expect(token_with)!
	// A <member name> can have a parameter list, and a <specific routine
	// designator> can be SPECIFIC.
	mut specific := false
	if p.accept(token_specific) {
		specific = true
	}
	p.expect(token_function)!
	function_name := new_function_identifier(p.routine_name()!)!
	mut parameters := ?[]SqlParameterDeclaration(none)
	if !specific {
		if p.accept(token_operator_left_paren) {
			mut types := []SqlParameterDeclaration{}
			types << p.sql_parameter_type()!
			for p.accept(token_operator_comma) {
				types << p.sql_parameter_type()!
			}
			p.expect(token_operator_right_paren)!
			parameters = types
		}
	}
	is_assignment := p.accept(token_as)
	if is_assignment {
		p.expect(token_assignment)!
	}
	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Conformance Rules, 1
	p.flag('S211')
	// One of the types must be a user-defined type.
	//
	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Syntax Rules, 4
	if source.type_name.entity_name == '' && target.type_name.entity_name == '' {
		p.flag(vsql_create_cast)
	}

	return Stmt(UserDefinedCastDefinition{
		source:        source
		target:        target
		function_name: function_name
		is_assignment: is_assignment
		parameters:    parameters
		specific:      specific
		is_temporary:  is_temporary
	})
}

// UserDefinedCastData is the BoundData of a CAST that uses a user-defined cast.
struct UserDefinedCastData {
	routine &RoutineData
	// target is the target of the CAST, which can have a length or precision
	// (the target of the cast does not).
	target Type
}

// cast_name identifies a cast in an error, and in ViewUsage.casts.
fn cast_name(cast UserDefinedCast) string {
	return '${cast.source} AS ${cast.target}'
}

// uses_type is true if the source or the target of the cast is the distinct type.
fn (c UserDefinedCast) uses_type(distinct u32) bool {
	return distinct in [c.source.distinct, c.target.distinct]
}

// routine_id is SqlFunction.routine_id of the function of the cast. It is not the
// id of any SQL function if the function is not one.
fn (c UserDefinedCast) routine_id() string {
	return SqlFunction{
		name: c.function_name
	}.routine_id()
}

// is_function is true if the cast uses the function f of the schema. A function
// that is not in a schema has an empty name or VSQL as its schema.
fn (c UserDefinedCast) is_function(schema_name string, f Func) bool {
	name := c.function_name
	no_schema := ['', vsql_schema_name]

	return (name.schema_name == schema_name
		|| (name.schema_name in no_schema && schema_name in no_schema))
		&& name.entity_name == f.name && same_function_arg_types([c.source], f.arg_types)
}

// user_defined_cast returns the user-defined cast that a CAST from source to
// target uses, if there is one. With is_assignment, the cast must be AS
// ASSIGNMENT. It is none if the CAST uses a cast that CREATE TYPE created (see
// check_distinct_cast).
//
// A cast with a distinct type is in the catalog of the type. Each other cast is
// in the current catalog. It can be a temporary cast, except in the definition of
// a permanent object.
fn (conn &Connection) user_defined_cast(source Type, target Type, is_assignment bool) ?UserDefinedCast {
	if source.is_distinct() || target.is_distinct() {
		source_catalog := source.distinct_name().catalog_name
		target_catalog := target.distinct_name().catalog_name
		if source.distinct == target.distinct
			|| (source.is_distinct() && target.is_distinct() && source_catalog != target_catalog) {
			return none
		}
		name := if source.is_distinct() { source_catalog } else { target_catalog }
		catalog := conn.catalogs[name] or { return none }

		return catalog.storage.user_defined_cast(source, target, is_assignment)
	}
	if temporary := conn.temporary_catalog(Identifier{}) {
		if cast := temporary.storage.user_defined_cast(source, target, is_assignment) {
			return cast
		}
	}
	catalog := conn.catalogs[conn.current_catalog] or { return none }

	return catalog.storage.user_defined_cast(source, target, is_assignment)
}

// user_defined_cast finds the cast with exactly the source type. If the target is
// a distinct type, the cast can also be from a type in the type precedence list of
// the source. For example, a SMALLINT can use a cast from INTEGER. The first type
// in the list wins, also over the source type of the distinct type.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 12.a, 12.b and 12.c
fn (f &Storage) user_defined_cast(source Type, target Type, is_assignment bool) ?UserDefinedCast {
	// Most catalogs have no casts.
	if f.casts.len == 0 {
		return none
	}
	if cast := f.casts[cast_key(cast_type(source), cast_type(target))] {
		if cast.is_assignment || !is_assignment {
			return cast
		}
	}
	if source.is_distinct() || !target.is_distinct() {
		return none
	}

	from := function_arg_type(source)
	mut found := ?UserDefinedCast(none)
	mut first := target.typ
	mut is_possible := is_in_precedence_list(target.typ, source.typ)
	// The casts are in order, so two types with the same precedence always give
	// the same cast.
	mut keys := f.casts.keys()
	keys.sort()
	for key in keys {
		cast := f.casts[key]
		typ := cast.source.typ
		if cast.target.distinct != target.distinct || cast.source.is_distinct()
			|| (is_assignment && !cast.is_assignment) || !is_in_precedence_list(typ, from) {
			continue
		}
		if !is_possible || (is_in_precedence_list(first, typ) && !is_in_precedence_list(typ, first)) {
			found = cast
			first = typ
			is_possible = true
		}
	}

	return found
}

// assignment_cast returns the user-defined cast that a store assignment from
// source to target uses, if there is one. A cast between predefined types never
// changes an assignment that is possible without it.
//
// ISO/IEC 9075-2:2023, 9.2, Store assignment, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 9.2, Store assignment, General Rules, 2
fn (conn &Connection) assignment_cast(source Type, target Type) ?UserDefinedCast {
	if source.distinct == target.distinct {
		check_assignable(source, target) or { return conn.user_defined_cast(source, target, true) }

		return none
	}

	return conn.user_defined_cast(source, target, true)
}

// with_assignment_cast returns expr with the user-defined cast that a store
// assignment to target uses, if there is one.
fn (mut c Compiler) with_assignment_cast(expr BoundExpr, target Type) !BoundExpr {
	scope := c.enter_definition_schema()
	found := c.conn.assignment_cast(expr.typ, target)
	c.leave_definition_schema(scope)
	cast := found or { return expr }

	return cast.compile(mut c, expr, target)
}

// compile compiles a CAST of operand to target that uses the cast. operand has
// the source type of the cast.
fn (cast UserDefinedCast) compile(mut c Compiler, operand BoundExpr, target Type) !BoundExpr {
	routine := cast.routine(mut c.conn)!
	// DROP CAST finds the objects that use the cast.
	if !isnil(c.conn.view_usage) {
		c.conn.view_usage.add_cast(cast_name(cast))
	}

	// A conversion to a string can add a warning, so it has no op (see
	// CastSpecification.compile).
	op := if target.typ.is_string() { '' } else { 'USER CAST ${cast_name(cast)} AS ${target}' }

	return BoundExpr{
		eval_fn:      eval_user_defined_cast
		op:           op
		args:         [operand]
		data:         UserDefinedCastData{routine, target}
		typ:          target
		contains_agg: operand.contains_agg
		reads_box:    operand.reads_box
	}
}

// routine is the function of the cast, with the compiled body of an SQL function
// (see call_routine). It is an error if the body uses the same cast, because the
// function would call itself.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 3.b.i
fn (cast UserDefinedCast) routine(mut conn Connection) !&RoutineData {
	name := cast_name(cast)
	if name in conn.compiling_casts {
		return sqlstate_0a000('the function of the cast ${name} cannot use the cast')
	}
	conn.compiling_casts << name
	defer {
		conn.compiling_casts.delete_last()
	}

	f, function, is_sql_function := cast_function(mut conn, cast)!
	routine := &RoutineData{
		func:        &Func{
			...f
		}
		func_name:   f.name
		return_type: f.return_type
	}
	if !is_sql_function {
		return routine
	}
	body := function.compile(mut conn, function.name.catalog_name, unsafe { nil }, false)!

	return &RoutineData{
		...*routine
		body:         &BoundExpr{
			...body
		}
		sql_function: &SqlFunction{
			...function
		}
	}
}

// eval_user_defined_cast evaluates a CAST that uses a user-defined cast. The result
// of the function is cast to the target, such as to a CHARACTER VARYING(10).
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 3.b.iii, 3.b.iii.1 and 3.b.iii.2
fn eval_user_defined_cast(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as UserDefinedCastData)
	value := e.args[0].eval(mut conn, data, params)!
	result := call_cast(mut conn, d.routine, value)!

	return cast_specification(mut conn, result, d.target)!
}

// apply casts v to target, for a store assignment. Unlike in a CAST, a string that
// is too long for target is an error.
fn (c UserDefinedCast) apply(mut conn Connection, v Value, target Type) !Value {
	routine := c.routine(mut conn)!
	result := call_cast(mut conn, routine, v)!

	return cast(mut conn, 'for the result of cast function ${routine.func_name}', result,
		target)!
}

// call_cast returns the result of the function of a cast for v. vsql does not call
// the function for a null value.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 3.b.ii
fn call_cast(mut conn Connection, routine &RoutineData, v Value) !Value {
	if v.is_null {
		return Value{
			typ:     routine.return_type
			is_null: true
		}
	}

	arg := cast(mut conn, 'for the parameter of cast function ${routine.func_name}', v, routine.func.arg_types[0])!

	return call_routine(mut conn, routine, [arg])!
}
