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
	// VSQL or empty (see check_cast_function).
	function_name Identifier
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
// file.
fn new_user_defined_cast_from_bytes(definition_data []u8, tid u64) !UserDefinedCast {
	stmt := parse_definition(definition_data)!
	if stmt is UserDefinedCastDefinition {
		return UserDefinedCast{
			source:        cast_type(stmt.cast.source)
			target:        cast_type(stmt.cast.target)
			function_name: stmt.cast.function_name
			is_assignment: stmt.cast.is_assignment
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
// it changes the value.
fn cast_type(t Type) Type {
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
	return if t.typ == .is_varbinary { 'BINARY VARYING(${max_binary_length})' } else { t.str() }
}

// UserDefinedCastDefinition is a <user-defined cast definition>.
struct UserDefinedCastDefinition {
	cast UserDefinedCast
	// parameter_types are the data types of the parameter list of WITH
	// FUNCTION, if it has one.
	parameter_types ?[]Type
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
	check_data_type(stmt.cast.source)!
	check_data_type(stmt.cast.target)!
	mut cast := stmt.cast
	cast.source = cast_type(cast.source)
	cast.target = cast_type(cast.target)
	// A cast from a type to itself would never be used (the value is already
	// of the target type).
	if cast.source == cast.target {
		return sqlstate_42601('the source and target data type of a cast must be different: ${stmt.cast.source}')
	}
	if stmt.specific {
		// WITH SPECIFIC FUNCTION names the function by its specific name.
		f := conn.find_specific_function(cast.function_name.entity_name, cast.source)!
		cast.function_name = Identifier{
			...cast.function_name
			entity_name: f.name
		}
	} else if parameter_types := stmt.parameter_types {
		// WITH FUNCTION has the parameter list of the function, which must be
		// the one parameter of the source type (see cast_function).
		if parameter_types.len != 1
			|| function_arg_type(parameter_types[0]) != function_arg_type(cast.source) {
			return sqlstate_42804('for the parameter of cast function ${stmt.cast.function_name}',
				cast.source.str(), parameter_types.map(it.str()).join(', '))
		}
	}
	cast = check_cast_function(mut conn, cast)!
	// A cast is not in a schema, so its name has only the catalog.
	catalog_name := conn.catalog().catalog_name
	name := Identifier{
		catalog_name: if stmt.is_temporary {
			temporary_catalog_name(catalog_name)
		} else {
			catalog_name
		}
		entity_name:  cast_name(cast)
	}

	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Syntax Rules, 3
	if conn.has_object(`Y`, name)! {
		return duplicate_object(`Y`, cast_name(cast))
	}
	conn.check_name_of_other_connections([`Y`], name)!

	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, General Rules, 1
	mut catalog := conn.catalog_for(name)
	catalog.storage.create_user_defined_cast(cast)!
}

// find_specific_function finds the function with the specific name, such as
// GCD_1 (see vsql_routines). Its parameter must be the source type.
fn (conn Connection) find_specific_function(specific_name string, source Type) !Func {
	for f in conn.funcs {
		if conn.vsql_routine_specific_name(f) == specific_name && f.arg_types.len == 1
			&& function_arg_type(f.arg_types[0]) == function_arg_type(source) {
			return f
		}
	}

	return sqlstate_42704('function', specific_name)
}

// cast_function finds the function of a cast. It must have exactly one
// parameter of the source type, and its result must be the target type.
//
// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Syntax Rules, 10, 10.a and 10.b
fn cast_function(mut conn Connection, cast UserDefinedCast) !Func {
	name := cast.function_name
	f, _, is_sql_function := conn.find_function_in(name.schema_name, name.entity_name, [
		cast.source,
	])!
	// The body of an SQL function can have a CAST that uses this same cast.
	// Then the function would call itself.
	if is_sql_function {
		return sqlstate_0a000('the SQL function ${name} cannot be a cast function')
	}
	if f.arg_types.len != 1
		|| function_arg_type(f.arg_types[0]) != function_arg_type(cast.source) {
		return sqlstate_42804('for the parameter of cast function ${name}', cast.source.str(),
			f.arg_types.map(it.str()).join(', '))
	}
	if function_arg_type(f.return_type) != function_arg_type(cast.target) {
		return sqlstate_42804('for the result of cast function ${name}', cast.target.str(),
			f.return_type.str())
	}

	return f
}

// check_cast_function returns the cast with the full name of its function, or an
// error if the function is not valid (see cast_function). The full name of a
// routine of the VSQL schema has the schema. Thus, an SQL function that has the
// same name, and that is created after the cast, does not replace it.
fn check_cast_function(mut conn Connection, cast UserDefinedCast) !UserDefinedCast {
	f := cast_function(mut conn, cast)!
	// A cast function must be deterministic. It also cannot read or change
	// SQL-data. An EXTERNAL function must be NO SQL (see create_function), and
	// the built-in functions do not use SQL-data.
	//
	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Syntax Rules, 10.d, 10.e and 10.f
	if !f.is_deterministic {
		return sqlstate_42601('the cast function ${cast.function_name} must be deterministic')
	}

	return UserDefinedCast{
		...cast
		function_name: Identifier{
			schema_name: if f.is_vsql_routine() { vsql_schema_name } else { '' }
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
	source := p.data_type()!
	p.expect(token_as)!
	target := p.data_type()!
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
	mut parameter_types := ?[]Type(none)
	if !specific {
		if p.accept(token_operator_left_paren) {
			mut types := []Type{}
			types << p.data_type()!
			for p.accept(token_operator_comma) {
				types << p.data_type()!
			}
			p.expect(token_operator_right_paren)!
			parameter_types = types
		}
	}
	is_assignment := p.accept(token_as)
	if is_assignment {
		p.expect(token_assignment)!
	}
	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Conformance Rules, 1
	p.flag('S211')
	p.flag(vsql_create_cast)

	return Stmt(UserDefinedCastDefinition{
		cast:            UserDefinedCast{
			source:        source
			target:        target
			function_name: function_name
			is_assignment: is_assignment
		}
		parameter_types: parameter_types
		specific:        specific
		is_temporary:    is_temporary
	})
}

// UserDefinedCastData is the BoundData of a CAST that uses a user-defined cast.
struct UserDefinedCastData {
	cast UserDefinedCast
	func &Func
	// target is the target of the CAST, which can have a length or precision
	// (the target of the cast does not).
	target Type
}

// cast_name identifies a cast in an error, and in ViewUsage.casts.
fn cast_name(cast UserDefinedCast) string {
	return '${cast.source} AS ${cast.target}'
}

// user_defined_cast returns the user-defined cast from source to target in the
// current catalog, if there is one. It can be a temporary cast, except in the
// definition of a permanent object. A distinct type has only the casts that CREATE
// TYPE creates (see check_distinct_cast). It does not use the casts of its source
// type.
fn (conn &Connection) user_defined_cast(source Type, target Type) ?UserDefinedCast {
	if source.is_distinct() || target.is_distinct() {
		return none
	}
	if temporary := conn.temporary_catalog(Identifier{}) {
		if cast := temporary.storage.user_defined_cast(source, target) {
			return cast
		}
	}
	catalog := conn.catalogs[conn.current_catalog] or { return none }

	return catalog.storage.user_defined_cast(source, target)
}

fn (f &Storage) user_defined_cast(source Type, target Type) ?UserDefinedCast {
	// Most catalogs have no casts.
	if f.casts.len == 0 {
		return none
	}

	return f.casts[cast_key(cast_type(source), cast_type(target))] or { return none }
}

// assignment_cast returns the user-defined cast that a store assignment from
// source to target can use, if there is one.
fn (conn &Connection) assignment_cast(source Type, target Type) ?UserDefinedCast {
	cast := conn.user_defined_cast(source, target)?

	return if cast.is_assignment { cast } else { none }
}

// compile compiles a CAST of operand to target that uses the cast. operand has
// the source type of the cast.
fn (cast UserDefinedCast) compile(mut c Compiler, operand BoundExpr, target Type) !BoundExpr {
	f := cast_function(mut c.conn, cast)!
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
		data:         UserDefinedCastData{cast, &Func{
			...f
		}, target}
		typ:          target
		contains_agg: operand.contains_agg
		reads_box:    operand.reads_box
	}
}

fn eval_user_defined_cast(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as UserDefinedCastData)
	value := e.args[0].eval(mut conn, data, params)!

	return d.cast.call(mut conn, d.func, value, d.target)!
}

// apply casts v to target, for a store assignment.
fn (cast UserDefinedCast) apply(mut conn Connection, v Value, target Type) !Value {
	f := cast_function(mut conn, cast)!

	return cast.call(mut conn, f, v, target)!
}

// call returns the result of the cast function f for v, as a value of type
// target. vsql does not call the function for a null value.
fn (c UserDefinedCast) call(mut conn Connection, f Func, v Value, target Type) !Value {
	if v.is_null {
		return Value{
			typ:     target
			is_null: true
		}
	}

	arg := cast(mut conn, 'for the parameter of cast function ${c.function_name}', v, f.arg_types[0])!
	result := f.func(FunctionContext{ conn: conn }, [arg])!
	// A custom function can return infinity or NaN, which are not SQL values
	// (see check_finite).
	check_finite(result)!

	return cast(mut conn, 'for the result of cast function ${c.function_name}', result,
		target)!
}
