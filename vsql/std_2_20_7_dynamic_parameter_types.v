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

// describe_parameters returns the data type that the statement gives to each
// dynamic parameter (by its name, such as "?1"):
//
// - If vsql cannot find the type of a dynamic parameter, it is a syntax error.
// - A dynamic parameter that is not in the result (because vsql cannot compile
//   the statement) has the type of its value.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.b
fn (mut conn Connection) describe_parameters(stmt Stmt, params map[string]Value) !map[string]Type {
	conn.describing = true
	conn.parameter_types = map[string]Type{}
	conn.compiled_parameters = map[string]bool{}
	defer {
		conn.describing = false
		conn.parameter_types = map[string]Type{}
		conn.compiled_parameters = map[string]bool{}
	}

	// Release the closures that the compilation of the statement makes, as
	// when vsql executes a statement (see PreparedStmt.query).
	conn.frame_describe = stmt
	conn.frame_params = params
	ran := conn.run_frame()
	conn.frame_describe = none
	mut described := true
	if ran {
		described = conn.frame_err is none
	} else {
		conn.describe_statement(stmt, params) or { described = false }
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

// describe_statement compiles a statement, and does not execute it, to find the
// types of its dynamic parameters (see describe_parameters).
fn (mut conn Connection) describe_statement(stmt Stmt, params map[string]Value) ! {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	match stmt {
		DeleteStatementSearched, QueryExpression {
			create_plan(stmt, params, mut conn)!
		}
		UpdateStatementSearched {
			create_plan(stmt, params, mut conn)!
			stmt.describe_set_clauses(mut conn, params)!
		}
		DeclareCursor {
			create_plan(stmt.query, params, mut conn)!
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
		SetExtensionsStatement {
			describe_session_name(mut conn, params, stmt.name)!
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
					c.with_type(value.compile(mut c)!, new_type('DOUBLE PRECISION', 0, 0))
				}
			}
		}
		SetLocalTimeZoneStatement {
			if value := stmt.value {
				mut c := Compiler{
					conn:   conn
					params: params
				}
				c.with_type(value.compile(mut c)!, hour_to_minute_type)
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
	table := catalog.storage.table(table_name.storage_id())
	columns := if stmt.columns.len > 0 { stmt.columns } else { table.columns.map(it.name) }
	mut rows := stmt.values.map(row_elements(it))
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
			c.with_type(element.compile(mut c)!, column.typ)
		}
	}

	if query := stmt.query {
		create_plan(query, params, mut conn)!
	}

	// A dynamic parameter in the DO UPDATE of an ON CONFLICT is the type of its
	// column, like an UPDATE.
	if on_conflict := stmt.on_conflict {
		mut c := Compiler{
			conn:   conn
			params: params
			tables: on_conflict.tables(table_name, table)
		}
		for clause in on_conflict.set {
			table_column := table.column(clause.column_name)!
			c.null_type = table_column.typ
			c.default_value = table_column.default_value
			c.identity = identity_of(table, table_column)
			c.with_type(clause.source.compile(mut c)!, table_column.typ)
		}
		if condition := on_conflict.condition {
			condition.compile(mut c)!
		}
	}
}

// contained_rows returns the elements of each row of each VALUES that body
// simply contains. This can be through parentheses and set operators, but not
// through a subquery.
fn contained_rows(body SimpleTable) [][]ContextuallyTypedRowValueConstructorElement {
	return match body {
		[]RowValueConstructor {
			body.map(table_value_constructor_row(it))
		}
		ParenthesizedQueryExpression {
			contained_rows(body.expr.body)
		}
		SetOperation {
			mut rows := contained_rows(body.left.body)
			rows << contained_rows(body.right.body)
			rows
		}
		QuerySpecification {
			[][]ContextuallyTypedRowValueConstructorElement{}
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
	table := catalog.storage.table(table_name.storage_id())

	// A correlation name is the only name of the table (see execute).
	mut tables := map[string]&Table{}
	if stmt.correlation_name.sub_entity_name != '' {
		tables[stmt.correlation_name.id()] = &Table{
			name:    stmt.correlation_name
			columns: conn.plan(create_update_plan(stmt, params, mut conn)!).columns()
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
		c.with_type(clause.source.compile(mut c)!, table_column.typ)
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

// with_type returns r, if r is not a dynamic parameter without a known type.
// If r is such a parameter, its type becomes typ (without NOT NULL, because it
// can be the null value), and the result has that type.
fn (mut c Compiler) with_type(r BoundExpr, typ Type) BoundExpr {
	if !c.is_untyped(&r) {
		return r
	}

	return parameter_result('', c.set_parameter_type(r.untyped_parameter, typ))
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
	t := Type{ typ: typ.typ, size: typ.size, scale: typ.scale, distinct: typ.distinct }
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

// with_boolean_type is with_type for an operand that must be a BOOLEAN, for
// example of AND, OR, NOT or IS TRUE, or a search condition. A dynamic
// parameter alone is also a <boolean value expression> (see
// common_value_expression), so it is not always a BOOLEAN.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xii
fn (mut c Compiler) with_boolean_type(r BoundExpr) BoundExpr {
	return c.with_type(r, Type{ typ: .is_boolean })
}

// with_pair_types is set_types for two operands, such as the sides of a
// comparison.
fn (mut c Compiler) with_pair_types(a BoundExpr, b BoundExpr, derive fn (Type) Type) (BoundExpr, BoundExpr) {
	if !c.conn.describing {
		return a, b
	}

	typ := c.combined_type([&a, &b]) or { return a, b }
	return c.with_type(a, derive(typ)), c.with_type(b, derive(typ))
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

// with_pattern_types gives a type to the dynamic parameters of a LIKE, SIMILAR
// TO or LIKE_REGEX (the value, the pattern, and the escape or flag character,
// if there is one). The type is the combined type of the other operands, as a
// character string. If all of the operands are dynamic parameters, they are
// all character strings.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxv
fn (mut c Compiler) with_pattern_types(value BoundExpr, pattern BoundExpr, escape BoundExpr, has_escape bool) (BoundExpr, BoundExpr, BoundExpr) {
	operands := if has_escape { [&value, &pattern, &escape] } else { [&value, &pattern] }

	mut typ := character_type(untyped_parameter_type)
	if !operands.all(c.is_untyped(it)) {
		if !c.conn.describing {
			return value, pattern, escape
		}
		typ = character_type(c.combined_type(operands) or { return value, pattern, escape })
	}

	return c.with_type(value, typ), c.with_type(pattern, typ), if has_escape {
		c.with_type(escape, typ)
	} else {
		escape
	}
}

// with_similar_substring_types gives types to the dynamic parameters of a
// SUBSTRING ... SIMILAR, if one of the other operands is a character string.
// The value and the pattern are a CHARACTER VARYING(ML), and the escape
// character is a CHARACTER(1). If all of the operands are dynamic parameters,
// they stay untyped.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.vii, 5.a.vii.1.A-D, 5.a.vii.2, 5.a.vii.2.A and 5.a.vii.2.B
fn (mut c Compiler) with_similar_substring_types(value BoundExpr, pattern BoundExpr, escape BoundExpr) (BoundExpr, BoundExpr, BoundExpr) {
	if ![&value, &pattern, &escape].any(!c.is_untyped(it) && it.typ.typ.is_string()) {
		return value, pattern, escape
	}

	typ := character_type(untyped_parameter_type)

	return c.with_type(value, typ), c.with_type(pattern, typ), c.with_type(escape, Type{ typ: .is_character, size: 1 })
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
fn (mut c Compiler) argument_types(schema_name string, function_name string, args []BoundExpr) ![]Type {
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
			mut candidates := c.conn.funcs.filter(it.name == function_name
				&& it.arg_types.len == args.len && !it.is_agg)
			if candidates.len == 0 {
				candidates = c.conn.sql_function_candidates(schema_name, function_name, args.len)!
			}
			if candidates.len == 1 {
				for i, typ in candidates[0].arg_types {
					types[i] = c.parameter_type(&args[i], character_type(typ))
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
		types[i] = c.parameter_type(&args[i], derive(typ))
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
