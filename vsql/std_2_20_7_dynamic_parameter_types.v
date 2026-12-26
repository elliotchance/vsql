module vsql

// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 4 and 5
//
// When vsql prepares a statement, the position of each dynamic parameter ("?")
// in the statement gives the data type of the parameter. For example, the type
// is the type of the column in "x = ?", or the target of "CAST(? AS INTEGER)".
// When vsql executes the statement, it casts the value of the parameter to that
// type. The value does not decide the type.
//
// vsql compiles the statement (and does not execute it) with each dynamic
// parameter as an untyped null value (see BoundExpr.untyped_parameter).
// Each expression that can give a type to a dynamic parameter gives it that
// type (see Compiler.with_type). Thus, a dynamic parameter that is untyped
// after the compilation is a syntax error, for example each "?" in "? + ?".
//
// vsql compiles only these statements, because a dynamic parameter is useful
// only in them:
//
// - Queries (also a DECLARE CURSOR).
// - INSERT, UPDATE and DELETE.
// - SET CATALOG, SET SCHEMA, SET NAMES and SET TIME ZONE.
//
// A dynamic parameter of a different statement has the type of its value. This
// is also true when vsql cannot compile the statement (for example, because
// the table does not exist yet).

// untyped_parameter_type is the type of a dynamic parameter until vsql knows
// its type. An expression that cannot give it a type leaves it untyped. Thus,
// this is never its type.
const untyped_parameter_type = Type{ typ: .is_varchar }

// position_parameter_type is the type of a dynamic parameter that is the start
// position or string length of a SUBSTRING or OVERLAY. It is the largest exact
// numeric with scale 0.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.vi and 5.a.viii.2
const position_parameter_type = Type{ typ: .is_numeric, size: max_numeric_precision }

// reset_parameter_types forgets the types of the dynamic parameters (see
// describe_parameters). It frees the old maps, because -autofree does not free
// the old value of a field that is assigned through a reference.
fn (mut conn Connection) reset_parameter_types() {
	$if autofree {
		// free also makes each map empty again.
		unsafe {
			conn.parameter_types.free()
			conn.compiled_parameters.free()
		}
		return
	}
	conn.parameter_types = map[string]Type{}
	conn.compiled_parameters = map[string]bool{}
}

// describe_parameters returns the data type that the statement gives to each
// dynamic parameter (by its name, such as "?1"):
//
// - If vsql cannot find the type of a dynamic parameter, it is a syntax error.
// - A dynamic parameter that is not in the result (because vsql cannot compile
//   the statement) has the type of its value.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.b
fn (mut conn Connection) describe_parameters(stmt &Stmt, params map[string]Value) !map[string]Type {
	conn.describing = true
	conn.reset_parameter_types()
	defer {
		conn.describing = false
		conn.reset_parameter_types()
	}

	// Release the closures that the compilation of the statement makes, as
	// when vsql executes a statement (see PreparedStmt.query).
	// A reference, because a copy in the field is not freed. The frame runs
	// before describe_parameters returns, thus stmt still exists.
	conn.frame_describe = stmt
	conn.set_frame_params(params)
	ran := conn.run_frame()
	conn.frame_describe = none
	mut described := true
	// The errors are not needed, and V never frees an error
	// (https://github.com/vlang/v/issues/33843).
	if ran {
		if err := conn.frame_err {
			described = false
			conn.frame_err = none
			drop_error(err)
		}
	} else {
		conn.describe_statement(*stmt, params) or {
			drop_error(err)
			described = false
		}
	}

	// If vsql cannot give a type to a dynamic parameter, this can also be the
	// cause of a compilation error, for example in "ABS(?)". The error is for
	// the first such dynamic parameter.
	mut undetermined := 0
	for name, _ in conn.compiled_parameters {
		position := name[1..].int()
		if name !in conn.parameter_types && (undetermined == 0 || position < undetermined) {
			undetermined = position
		}
	}
	if undetermined > 0 {
		return sqlstate_42601('the data type of ?${undetermined} cannot be determined')
	}

	if !described {
		return map[string]Type{}
	}

	return conn.parameter_types.clone()
}

// check_plan makes a plan of stmt only to find the types, and frees it.
fn check_plan(stmt Stmt, params map[string]Value, mut conn Connection) ! {
	mut plan := create_plan(stmt, params, mut conn)!
	plan.free()
}

// describe_statement compiles a statement, and does not execute it, to find the
// types of its dynamic parameters (see describe_parameters).
fn (mut conn Connection) describe_statement(stmt Stmt, params map[string]Value) ! {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	// Each plan is only made to find the types, so it is freed (see Plan.free).
	match stmt {
		DeleteStatementSearched, QueryExpression {
			check_plan(stmt, params, mut conn)!
		}
		UpdateStatementSearched {
			check_plan(stmt, params, mut conn)!
			stmt.describe_set_clauses(mut conn, params)!
		}
		DeclareCursor {
			check_plan(stmt.query, params, mut conn)!
		}
		UpdateStatementPositioned {
			UpdateStatementSearched{
				table_name:       stmt.table_name
				correlation_name: stmt.correlation_name
				set:              stmt.set
			}.describe_set_clauses(mut conn, params)!
		}
		InsertStatement {
			stmt.describe_values(mut conn, params)!
		}
		SetCatalogStatement {
			describe_session_name(mut conn, params, stmt.catalog_name)!
		}
		SetOptimizationsStatement {
			if codes := stmt.codes {
				describe_session_name(mut conn, params, codes)!
			}
		}
		SetSchemaStatement {
			describe_session_name(mut conn, params, stmt.schema_name)!
		}
		SetNamesStatement {
			describe_session_name(mut conn, params, stmt.value)!
		}
		SetSessionCollationStatement {
			if value := stmt.value {
				describe_session_name(mut conn, params, value)!
			}
		}
		SetCostsStatement {
			mut c := Compiler{
				conn:   conn
				params: params
			}
			for assignment in stmt.assignments {
				if value := assignment.value {
					// A local, because -autofree does not free the result of a
					// ! call that is a statement.
					compiled := c.compile_typed(value, new_type('DOUBLE PRECISION', 0, 0))!
					_ = compiled
				}
			}
		}
		SetLocalTimeZoneStatement {
			if value := stmt.value {
				mut c := Compiler{
					conn:   conn
					params: params
				}
				mut compiled := value.compile(mut c)!
				c.set_type(mut compiled, hour_to_minute_type)
			}
		}
		else {}
	}
}

// describe_session_name gives the type CHARACTER VARYING(ML) to a dynamic
// parameter that is the value of a SET CATALOG, SET SCHEMA or SET NAMES. vsql
// casts the value to this type.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxviii
fn describe_session_name(mut conn Connection, params map[string]Value, value ValueSpecification) ! {
	mut c := Compiler{
		conn:   conn
		params: params
	}
	mut compiled := value.compile(mut c)!
	c.set_type(mut compiled, character_type(untyped_parameter_type))
}

// describe_values gives the type of its column to each dynamic parameter that
// is a value of a VALUES of an INSERT. This is also true for a VALUES that the
// query of an INSERT simply contains. For example, the VALUES can be in
// parentheses or an operand of a UNION. It is not true for a VALUES in a
// subquery. For all other dynamic parameters, the query is the same as other
// queries.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xix.1.A
fn (stmt InsertStatement) describe_values(mut conn Connection, params map[string]Value) ! {
	table_name := conn.resolve_table_identifier(stmt.table_name, false)!
	mut catalog := conn.catalog_for(table_name)
	table := catalog.storage.table_named(table_name)
	columns := if stmt.columns.len > 0 { stmt.columns } else { table.columns.map(it.name) }
	mut rows := value_rows(stmt.values)
	if query := stmt.query {
		rows = contained_rows(query.body)
	}
	for row in rows {
		for i, element in row {
			if i >= columns.len {
				break
			}
			column := table.column(columns[i].sub_entity_name)!
			mut c := Compiler{
				conn:          conn
				params:        params
				null_type:     column.typ
				default_value: column.default_value
				identity:      identity_of(table, column)
			}
			mut compiled := element.compile(mut c)!
			c.set_type(mut compiled, column.typ)
		}
	}

	if query := stmt.query {
		// A local, because -autofree does not free an unused call result (it
		// frees the local plan).
		plan := create_plan(query, params, mut conn)!
		_ = plan
	}
}

// contained_rows returns the elements of each row of each VALUES that body
// simply contains. This can be through parentheses and set operators, but not
// through a subquery.
fn contained_rows(body SimpleTable) [][]ContextuallyTypedRowValueConstructorElement {
	// Each case has its own return, because -autofree frees a local that is the
	// value of a match branch before the function returns it.
	match body {
		[]RowValueConstructor {
			// A loop, because -autofree does not free the results of map.
			mut rows := [][]ContextuallyTypedRowValueConstructorElement{cap: body.len}
			for i in 0 .. body.len {
				rows << table_value_constructor_row(body[i])
			}
			return rows
		}
		ParenthesizedQueryExpression {
			return contained_rows(body.expr.body)
		}
		SetOperation {
			mut rows := contained_rows(body.left.body)
			// A local and a loop, because -autofree does not free a call result
			// that is appended.
			right := contained_rows(body.right.body)
			for i in 0 .. right.len {
				rows << right[i]
			}
			return rows
		}
		QuerySpecification {
			return [][]ContextuallyTypedRowValueConstructorElement{}
		}
	}
}

// table_value_constructor_row returns the elements of a row of a VALUES. These
// are the values of a ROW (or a list in parentheses), or the value itself.
fn table_value_constructor_row(row RowValueConstructor) []ContextuallyTypedRowValueConstructorElement {
	return match row {
		ExplicitRowValueConstructor {
			row.exprs.map(ContextuallyTypedRowValueConstructorElement(it))
		}
		CommonValueExpression {
			[ContextuallyTypedRowValueConstructorElement(ValueExpression(row))]
		}
		BooleanValueExpression {
			[ContextuallyTypedRowValueConstructorElement(ValueExpression(row))]
		}
	}
}

// describe_set_clauses gives the type of its column to each dynamic parameter
// that is the value of a <set clause>.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxvi
fn (stmt UpdateStatementSearched) describe_set_clauses(mut conn Connection, params map[string]Value) ! {
	table_name := conn.resolve_table_identifier(stmt.table_name, false)!
	mut catalog := conn.catalog_for(table_name)
	table := catalog.storage.table_named(table_name)

	// A correlation name is the only name of the table (see execute).
	mut tables := map[string]&Table{}
	if stmt.correlation_name.sub_entity_name != '' {
		tables[stmt.correlation_name.id()] = &Table{
			name:    stmt.correlation_name
			columns: create_update_plan(stmt, params, mut conn)!.columns()
		}
	}
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
	}
	for clause in stmt.set {
		table_column := table.column(clause.column_name)!
		if tables.len == 0 {
			c.context = Identifier{
				catalog_name: table_column.name.catalog_name
				schema_name:  table_column.name.schema_name
				entity_name:  table.name.entity_name
			}
		}
		c.null_type = table_column.typ
		c.default_value = table_column.default_value
		c.identity = identity_of(table, table_column)
		mut compiled := clause.source.compile(mut c)!
		c.set_type(mut compiled, table_column.typ)
	}
}

// parameter_result returns a compiled dynamic parameter, for the search for
// its type (see describe_parameters). Its value is the null value, because
// vsql never executes it. untyped is its name if vsql does not know its type
// yet.
fn parameter_result(untyped string, typ Type) BoundExpr {
	return BoundExpr{
		eval_fn:           eval_parameter_result
		data:              typ
		typ:               typ
		contains_agg:      false
		untyped_parameter: untyped
	}
}

fn eval_parameter_result(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return Value{
		typ:     e.data as Type
		is_null: true
	}
}

// is_untyped is true if r is a dynamic parameter, and vsql does not know its
// type yet.
fn (c Compiler) is_untyped(r &BoundExpr) bool {
	return r.untyped_parameter != '' && r.untyped_parameter !in c.conn.parameter_types
}

// The functions below give types to the dynamic parameters of an expression
// when vsql describes it (see describe_parameters). They change the operands
// in place, or move them (see with_type), so that vsql does not copy the
// compiled operands.

// with_type is for a dynamic parameter r without a known type (see
// is_untyped). Its type becomes typ (without NOT NULL, because it
// can be the null value), and the result has that type.
fn (mut c Compiler) with_type(r BoundExpr, typ Type) BoundExpr {
	return parameter_result('', c.set_parameter_type(r.untyped_parameter, typ))
}

// compile_typed is with_type for an expression that is not compiled yet. It has
// a local, because -autofree does not free a call result that is an argument.
fn (mut c Compiler) compile_typed[T](e T, typ Type) !BoundExpr {
	mut compiled := e.compile(mut c)!
	c.set_type(mut compiled, typ)

	return compiled
}

// set_type is with_type for r in place.
fn (mut c Compiler) set_type(mut r BoundExpr, typ Type) {
	if c.is_untyped(r) {
		new_typ := c.set_parameter_type(r.untyped_parameter, typ)
		r = parameter_result('', new_typ)
	}
}

// set_parameter_type gives the dynamic parameter (named name) the type typ,
// without NOT NULL, and returns that type.
fn (mut c Compiler) set_parameter_type(name string, typ Type) Type {
	t := Type{ typ: typ.typ, size: typ.size, scale: typ.scale }
	c.conn.parameter_types[name] = t
	return t
}

// parameter_type is the type of r after with_type(r, typ).
fn (mut c Compiler) parameter_type(r &BoundExpr, typ Type) Type {
	if !c.is_untyped(r) {
		return r.typ
	}

	return c.set_parameter_type(r.untyped_parameter, typ)
}

// combined_type is the combination of the types of the operands that are not
// dynamic parameters without a known type (9.5, Result of data type
// combinations). It is none if all of the operands are such parameters, or if
// vsql cannot combine the types.
fn (c Compiler) combined_type(operands []&BoundExpr) ?Type {
	mut combined := ?Type(none)
	for r in operands {
		if c.is_untyped(r) {
			continue
		}
		if typ := combined {
			combined = combine_types(typ, r.typ)?
		} else {
			combined = r.typ
		}
	}

	return combined
}

// set_types gives a type to the dynamic parameters in results that do not
// have a known type. The type is the combined type of the other results (see
// combined_type), after derive. The parameters stay untyped if all of the
// results are dynamic parameters, or if vsql cannot combine the types of the
// other results.
fn (mut c Compiler) set_types(mut results []BoundExpr, derive fn (Type) Type) {
	if !c.conn.describing {
		return
	}

	mut operands := []&BoundExpr{cap: results.len}
	for i in 0 .. results.len {
		operands << unsafe { &results[i] }
	}
	typ := c.combined_type(operands) or { return }
	for mut r in results {
		c.set_type(mut r, derive(typ))
	}
}

// set_boolean_type is set_type for a BOOLEAN. A caller compiles r into a local
// and then calls it, and does not pass a compiled result to
// with_boolean_type. -autofree does not free the result of a call with "!"
// that is an argument, and with_boolean_type copies it.
fn (mut c Compiler) set_boolean_type(mut r BoundExpr) {
	c.set_type(mut r, Type{ typ: .is_boolean })
}

// set_pair_types is set_types for two operands in place, such as the sides of
// a comparison. It changes the operands, and does not return them, because V
// does not permit a multi-return of values that might be the parameters.
fn (mut c Compiler) set_pair_types(mut a BoundExpr, mut b BoundExpr, derive fn (Type) Type) {
	if !c.conn.describing {
		return
	}

	// A local, because -autofree does not free an array literal that is an
	// argument.
	pair := [&a, &b]
	typ := c.combined_type(pair) or { return }
	c.set_type(mut a, derive(typ))
	c.set_type(mut b, derive(typ))
}

// set_row_types is set_types for each position of rows that are compared
// with each other, such as "(a, b) = (?, ?)" or the values of an IN.
fn (mut c Compiler) set_row_types(mut rows [][]BoundExpr) {
	if !c.conn.describing {
		return
	}

	mut degree := 0
	for i in 0 .. rows.len {
		if rows[i].len > degree {
			degree = rows[i].len
		}
	}
	for j in 0 .. degree {
		mut column := []&BoundExpr{cap: rows.len}
		for i in 0 .. rows.len {
			if j < rows[i].len {
				column << unsafe { &rows[i][j] }
			}
		}
		typ := c.combined_type(column) or { continue }
		for mut row in rows {
			if j < row.len {
				c.set_type(mut row[j], typ)
			}
		}
	}
}

// set_field_types gives a type to each dynamic parameter in fields that does
// not have a known type. The type is the type in the same position of types,
// for example the columns of a subquery that vsql compares it with.
fn (mut c Compiler) set_field_types(mut fields []BoundExpr, types []Type) {
	for i, typ in types {
		if i < fields.len {
			c.set_type(mut fields[i], typ)
		}
	}
}

// set_pattern_types gives a type to the dynamic parameters of a LIKE, SIMILAR
// TO or LIKE_REGEX (the value, the pattern, and the escape or flag character,
// if there is one) in place. The type is the combined type of the other
// operands, as a character string. If all of the operands are dynamic
// parameters, they are all character strings.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxv
fn (mut c Compiler) set_pattern_types(mut value BoundExpr, mut pattern BoundExpr, mut escape BoundExpr, has_escape bool) {
	mut refs := []&BoundExpr{cap: 3}
	refs << &value
	refs << &pattern
	if has_escape {
		refs << &escape
	}

	mut typ := character_type(untyped_parameter_type)
	if !refs.all(c.is_untyped(it)) {
		if !c.conn.describing {
			return
		}
		typ = character_type(c.combined_type(refs) or { return })
	}

	c.set_type(mut value, typ)
	c.set_type(mut pattern, typ)
	if has_escape {
		c.set_type(mut escape, typ)
	}
}

// set_similar_substring_types gives types to the dynamic parameters of a
// SUBSTRING ... SIMILAR, if one of the other operands is a character string.
// The value and the pattern are a CHARACTER VARYING(ML), and the escape
// character is a CHARACTER(1). If all of the operands are dynamic parameters,
// they stay untyped.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.vii, 5.a.vii.1.A-D, 5.a.vii.2, 5.a.vii.2.A and 5.a.vii.2.B
fn (mut c Compiler) set_similar_substring_types(mut value BoundExpr, mut pattern BoundExpr, mut escape BoundExpr) {
	if !(c.is_string_operand(value) || c.is_string_operand(pattern) || c.is_string_operand(escape)) {
		return
	}

	typ := character_type(untyped_parameter_type)
	c.set_type(mut value, typ)
	c.set_type(mut pattern, typ)
	c.set_type(mut escape, Type{ typ: .is_character, size: 1 })
}

// is_string_operand is true if r is a character string that is not an untyped
// dynamic parameter (see set_similar_substring_types).
fn (c Compiler) is_string_operand(r &BoundExpr) bool {
	return !c.is_untyped(r) && r.typ.typ.is_string()
}

// argument_types returns the type of each argument of a function, after it
// gives types to the dynamic parameters that are arguments:
//
// - CHAR_LENGTH, LENGTH, OCTET_LENGTH, REVERSE, UPPER, LOWER, SOUNDEX, LEFT,
//   RIGHT, LEVENSHTEIN, POSITION, STARTS_WITH, ENDS_WITH, MOD, GCD and LCM have
//   their own rules.
// - vsql uses the rules of an SQL-invoked routine for a different function. An
//   argument gets the type of its parameter (a character string becomes a
//   CHARACTER VARYING(ML)). This is true only if there is one function with
//   that name and number of arguments. If not, the type is ambiguous (for
//   example, for ABS).
// - The argument of an aggregate function cannot be a dynamic parameter.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.iii, 5.a.iv and 5.a.v
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxx.1 and 5.a.xxx
fn (mut c Compiler) argument_types(function_name string, args []BoundExpr) []Type {
	mut types := args.map(it.typ)
	match function_name {
		// UPPER and LOWER also have a CHARACTER LARGE OBJECT form, but a dynamic
		// parameter is a CHARACTER VARYING, like all other character strings.
		// So does SOUNDEX (V404-27).
		'CHAR_LENGTH', 'LENGTH', 'OCTET_LENGTH', 'REVERSE', 'UPPER', 'LOWER', 'SOUNDEX' {
			for i in 0 .. args.len {
				types[i] = c.parameter_type(&args[i], character_type(untyped_parameter_type))
			}
		}
		// LEFT and RIGHT (V404-16 and V404-17) also accept a binary string. For
		// a dynamic parameter, vsql uses the character string form. Thus, the
		// string is a CHARACTER VARYING, and n is a BIGINT.
		'LEFT', 'RIGHT' {
			if args.len == 2 {
				types[0] = c.parameter_type(&args[0], character_type(untyped_parameter_type))
				types[1] = c.parameter_type(&args[1], Type{ typ: .is_bigint })
			}
		}
		// LEVENSHTEIN (V404-26) also has a CHARACTER LARGE OBJECT form. For a
		// dynamic parameter, vsql uses the CHARACTER VARYING form. The maximum
		// distance is a BIGINT.
		'LEVENSHTEIN' {
			for i in 0 .. args.len {
				types[i] = c.parameter_type(&args[i], if i < 2 {
					character_type(untyped_parameter_type)
				} else {
					Type{ typ: .is_bigint }
				})
			}
		}
		'POSITION', 'STARTS_WITH', 'ENDS_WITH' {
			c.set_argument_types(args, character_type, mut types)
		}
		'MOD', 'GCD', 'LCM' {
			c.set_argument_types(args, same_type, mut types)
		}
		else {
			// Only an untyped parameter gets the type of the function. The
			// search of all of the functions is slow (because it copies them),
			// and an expression can compile each time that it runs.
			if !args.any(c.is_untyped(&it)) {
				return types
			}
			// A loop and not a filter: -autofree does not free an array of
			// references that filter returns.
			mut found := -1
			mut count := 0
			for i in 0 .. c.conn.funcs.len {
				f := c.conn.funcs[i]
				if f.name == function_name && f.arg_types.len == args.len && !f.is_agg {
					found = i
					count++
				}
			}
			if count == 1 {
				candidate := c.conn.funcs[found]
				for i in 0 .. candidate.arg_types.len {
					types[i] = c.parameter_type(&args[i], character_type(candidate.arg_types[i]))
				}
			}
		}
	}

	return types
}

// set_argument_types is set_types for the arguments of a function, which
// changes the types (see argument_types), not the arguments.
fn (mut c Compiler) set_argument_types(args []BoundExpr, derive fn (Type) Type, mut types []Type) {
	if !c.conn.describing {
		return
	}

	mut operands := []&BoundExpr{cap: args.len}
	for i in 0 .. args.len {
		operands << &args[i]
	}
	typ := c.combined_type(operands) or { return }
	for i in 0 .. args.len {
		// unsafe, because -autofree passes the mut array as a pointer.
		unsafe {
			types[i] = c.parameter_type(&args[i], derive(typ))
		}
	}
}

// same_type is the derive of set_types for a dynamic parameter that has the
// same type as the other operands.
fn same_type(typ Type) Type {
	return typ
}

// character_type is the derive of set_types for a dynamic parameter of an
// operation on character strings. A character string becomes a CHARACTER
// VARYING of the maximum length (ML, which the standard lets each
// implementation decide). A different type stays the same.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5
fn character_type(typ Type) Type {
	if typ.typ.is_string() {
		return Type{ typ: .is_varchar, size: max_character_length }
	}

	return typ
}
