module vsql

import time

// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>
//
// This file contains CREATE CAST, and the user-defined cast that it creates.
//
// A user-defined cast is named by its source and target data type, not by an
// identifier. Thus, it is not in a schema: it is in the catalog (PostgreSQL is
// the same). The casts of a catalog are stored in the file, after the
// sequences (see Storage.user_defined_casts).

// casts_file_format_version is the Write Version of a file with a cast. An
// older version of vsql ignores the cast. It would keep a table whose CHECK
// uses the cast with the built-in CAST (see "Compatibility" in the "File
// Format" docs).
const casts_file_format_version = u16(14)

// CastOption is the <cast option> of a <user-defined cast definition>, which
// is how vsql can use the cast.
enum CastOption {
	// explicit is without a <cast option>: the cast is only for an explicit
	// CAST.
	explicit
	// assignment is AS ASSIGNMENT: the cast is also for a store assignment,
	// such as a value that is inserted into a column.
	assignment
	// implicit is AS IMPLICIT: the cast is also for each implicit cast, which
	// includes a store assignment.
	implicit
}

fn (o CastOption) str() string {
	return match o {
		.explicit { 'EXPLICIT' }
		.assignment { 'ASSIGNMENT' }
		.implicit { 'IMPLICIT' }
	}
}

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
	// function_name is the <routine name> of the <cast function>.
	function_name Identifier
	// option is the <cast option>, which is explicit without one.
	option CastOption
}

// str returns the CREATE CAST statement (with the semicolon at the end), like:
//
//   CREATE CAST (INTEGER AS CHARACTER VARYING(10)) WITH FUNCTION "VSQL"."FOO" AS IMPLICIT;
fn (c UserDefinedCast) str() string {
	return c.sql() + ';'
}

// sql is the CREATE CAST statement without the semicolon, which is how the
// cast is stored in the file (see definition_bytes).
fn (c UserDefinedCast) sql() string {
	mut s := 'CREATE CAST (${c.source} AS ${c.target}) WITH FUNCTION ${c.function_name.storage_sql()}'
	if c.option != .explicit {
		s += ' AS ${c.option}'
	}

	return s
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
			option:        stmt.cast.option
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

// same_cast_type is true if a cast from a can cast a value of type b (or the
// other way around).
fn same_cast_type(a Type, b Type) bool {
	return cast_type(a) == cast_type(b)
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
	if same_cast_type(cast.source, cast.target) {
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
	check_cast_function(mut conn, cast)!
	mut catalog := conn.catalog()
	_, found := catalog.storage.user_defined_cast(cast.source, cast.target)!
	if found {
		return sqlstate_42p07('cast', '${cast.source} AS ${cast.target}')
	}
	catalog.storage.create_user_defined_cast(cast)!
}

// find_specific_function finds the function of the VSQL schema with the
// specific name, such as GCD_1 (see vsql_routines).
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
// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Syntax Rules, 10
fn cast_function(mut conn Connection, cast UserDefinedCast) !Func {
	name := cast.function_name
	f, _, _ := conn.find_function_in(name.schema_name, name.entity_name, [cast.source])!
	if f.arg_types.len != 1
		|| function_arg_type(f.arg_types[0]) != function_arg_type(cast.source) {
		mut actual := 'no parameter'
		if f.arg_types.len > 0 {
			actual = f.arg_types.map(it.str()).join(', ')
		}
		return sqlstate_42804('for the parameter of cast function ${name}', cast.source.str(),
			actual)
	}
	if f.return_type.typ != cast.target.typ {
		return sqlstate_42804('for the result of cast function ${name}', cast.target.str(),
			f.return_type.str())
	}

	return f
}

// check_cast_function returns an error if the cast function of cast is not
// valid (see cast_function).
fn check_cast_function(mut conn Connection, cast UserDefinedCast) ! {
	f := cast_function(mut conn, cast)!
	// A cast function must be deterministic. It cannot access SQL-data: an
	// EXTERNAL function must be NO SQL (see create_function), and the built-in
	// functions do not access SQL-data.
	//
	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Syntax Rules, 10.d
	if !f.is_deterministic {
		return sqlstate_42601('the cast function ${cast.function_name} must be deterministic')
	}
}

fn (stmt UserDefinedCastDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE CAST')
}

// user_defined_cast_definition is a <user-defined cast definition>, which is
// flagged with S211.
fn (mut p Parser) user_defined_cast_definition() !Stmt {
	p.expect(token_create)!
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
		} else {
			p.flag(vsql_cast_function_shorthand)
		}
	}
	mut option := CastOption.explicit
	if p.accept(token_as) {
		if p.accept(token_assignment) {
			option = .assignment
		} else {
			p.expect(token_implicit)!
			p.flag(vsql_cast_implicit)
			option = .implicit
		}
	}
	// ISO/IEC 9075-2:2023, 11.63, <user-defined cast definition>, Conformance Rules, 1
	p.flag('S211')
	p.flag(vsql_create_cast)

	return Stmt(UserDefinedCastDefinition{
		cast:            UserDefinedCast{
			source:        source
			target:        target
			function_name: function_name
			option:        option
		}
		parameter_types: parameter_types
		specific:        specific
	})
}

// UserDefinedCastData is the function of a CAST that uses a user-defined cast.
struct UserDefinedCastData {
	cast UserDefinedCast
	func &Func
	// target is the target of the CAST expression, which can be more specific
	// than the target of the cast (such as CHARACTER VARYING(10) for a cast to
	// CHARACTER VARYING).
	target Type
}

// cast_name identifies a cast in the usage records of a view or a CHECK
// constraint (see ViewUsage.casts and Compiler.used_casts).
fn cast_name(cast UserDefinedCast) string {
	return '${cast.source} AS ${cast.target}'
}

// record_cast_usage records a user-defined cast that the expression uses, so
// that DROP CAST finds the views and CHECK constraints that depend on it.
fn (mut c Compiler) record_cast_usage(cast UserDefinedCast) {
	name := cast_name(cast)
	if !isnil(c.conn.view_usage) {
		c.conn.view_usage.add_cast(name)
	}
	if name !in c.used_casts {
		c.used_casts << name
	}
}

// compile_user_defined_cast compiles a CAST that uses a user-defined cast.
// The operand is already of the source type of the cast (see
// CastSpecification.compile).
fn compile_user_defined_cast(mut c Compiler, operand BoundExpr, cast UserDefinedCast, target Type) !BoundExpr {
	f := cast_function(mut c.conn, cast)!

	// The op is empty, because the cast function is called like a routine.
	return BoundExpr{
		eval_fn:      eval_user_defined_cast
		op:           ''
		args:         [operand]
		data:         UserDefinedCastData{cast, &Func{ ...f }, target}
		typ:          target
		contains_agg: operand.contains_agg
		reads_box:    operand.reads_box
	}
}

fn eval_user_defined_cast(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as UserDefinedCastData)
	value := e.args[0].eval(mut conn, data, params)!

	return invoke_user_defined_cast(mut conn, d.cast, d.func, d.target, value)!
}

// apply_user_defined_cast casts v with a user-defined cast (S211). target is
// the type of the value after the cast.
fn apply_user_defined_cast(mut conn Connection, cast UserDefinedCast, target Type, v Value) !Value {
	f := cast_function(mut conn, cast)!

	return invoke_user_defined_cast(mut conn, cast, f, target, v)!
}

// invoke_user_defined_cast calls the function of a cast and converts its
// result to target.
fn invoke_user_defined_cast(mut conn Connection, cast UserDefinedCast, f Func, target Type, v Value) !Value {
	if v.is_null {
		return Value{
			typ:     target
			is_null: true
		}
	}
	// The argument of the function is of its parameter type, as in a routine
	// invocation.
	arg := cast_builtin(mut conn, 'for the parameter of cast function ${cast.function_name}',
		v, f.arg_types[0])!
	result := f.func(FunctionContext{ conn: conn }, [arg])!
	// A custom function can return infinity or NaN, which are not SQL values
	// (see check_finite).
	check_finite(result)!

	return cast_builtin(mut conn, 'for the result of cast function ${cast.function_name}',
		result, target)!
}
