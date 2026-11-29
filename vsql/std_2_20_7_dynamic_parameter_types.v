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
// parameter as an untyped null value (see CompileResult.untyped_parameter).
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
const untyped_parameter_type = Type{.is_varchar, 0, 0, false, false}

// position_parameter_type is the type of a dynamic parameter that is the start
// position or string length of a SUBSTRING or OVERLAY. It is the largest exact
// numeric with scale 0.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.vi and 5.a.viii.2
const position_parameter_type = Type{.is_numeric, max_numeric_precision, 0, false, false}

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
		SetSchemaStatement {
			describe_session_name(mut conn, params, stmt.schema_name)!
		}
		SetNamesStatement {
			describe_session_name(mut conn, params, stmt.value)!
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
	c.with_type(value.compile(mut c)!, character_type(untyped_parameter_type))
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
		c.with_type(clause.source.compile(mut c)!, table_column.typ)
	}
}

// parameter_result returns a compiled dynamic parameter, for the search for
// its type (see describe_parameters). Its value is the null value, because
// vsql never executes it. untyped is its name if vsql does not know its type
// yet.
fn parameter_result(untyped string, typ Type) CompileResult {
	return CompileResult{
		run:               fn [typ] (mut conn Connection, data Row, params map[string]Value) !Value {
			return Value{
				typ:     typ
				is_null: true
			}
		}
		typ:               typ
		contains_agg:      false
		untyped_parameter: untyped
	}
}

// is_untyped is true if r is a dynamic parameter, and vsql does not know its
// type yet.
fn (c Compiler) is_untyped(r CompileResult) bool {
	return r.untyped_parameter != '' && r.untyped_parameter !in c.conn.parameter_types
}

// with_type returns r, if r is not a dynamic parameter without a known type.
// If r is such a parameter, its type becomes typ (without NOT NULL, because it
// can be the null value), and the result has that type.
fn (mut c Compiler) with_type(r CompileResult, typ Type) CompileResult {
	if !c.is_untyped(r) {
		return r
	}

	t := Type{typ.typ, typ.size, typ.scale, false, false}
	c.conn.parameter_types[r.untyped_parameter] = t

	return parameter_result('', t)
}

// with_types gives a type to the dynamic parameters in results that do not
// have a known type. The type is the combination of the types of the other
// results (9.5, Result of data type combinations), after derive. The
// parameters stay untyped if all of the results are dynamic parameters, or if
// vsql cannot combine the types of the other results.
fn (mut c Compiler) with_types(results []CompileResult, derive fn (Type) Type) []CompileResult {
	if !c.conn.describing {
		return results
	}

	mut combined := ?Type(none)
	for r in results {
		if c.is_untyped(r) {
			continue
		}
		if typ := combined {
			combined = combine_types(typ, r.typ) or { return results }
		} else {
			combined = r.typ
		}
	}

	typ := combined or { return results }
	return results.map(c.with_type(it, derive(typ)))
}

// with_boolean_type is with_type for an operand that must be a BOOLEAN, for
// example of AND, OR, NOT or IS TRUE, or a search condition. A dynamic
// parameter alone is also a <boolean value expression> (see
// common_value_expression), so it is not always a BOOLEAN.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xii
fn (mut c Compiler) with_boolean_type(r CompileResult) CompileResult {
	return c.with_type(r, Type{.is_boolean, 0, 0, false, false})
}

// with_pair_types is with_types for two operands, such as the sides of a
// comparison.
fn (mut c Compiler) with_pair_types(a CompileResult, b CompileResult, derive fn (Type) Type) (CompileResult, CompileResult) {
	typed := c.with_types([a, b], derive)

	return typed[0], typed[1]
}

// with_row_types is with_types for each position of rows that are compared
// with each other, such as "(a, b) = (?, ?)" or the values of an IN.
fn (mut c Compiler) with_row_types(rows [][]CompileResult) [][]CompileResult {
	if !c.conn.describing {
		return rows
	}

	mut typed := rows.map(it.clone())
	mut degree := 0
	for row in rows {
		if row.len > degree {
			degree = row.len
		}
	}
	for j in 0 .. degree {
		mut column := []CompileResult{}
		for row in typed {
			if j < row.len {
				column << row[j]
			}
		}
		column = c.with_types(column, same_type)
		mut k := 0
		for mut row in typed {
			if j < row.len {
				row[j] = column[k]
				k++
			}
		}
	}

	return typed
}

// with_field_types gives a type to each dynamic parameter in fields that does
// not have a known type. The type is the type in the same position of types,
// for example the columns of a subquery that vsql compares it with.
fn (mut c Compiler) with_field_types(fields []CompileResult, types []Type) []CompileResult {
	mut typed := fields.clone()
	for i, typ in types {
		if i < typed.len {
			typed[i] = c.with_type(typed[i], typ)
		}
	}

	return typed
}

// with_pattern_types gives a type to the dynamic parameters of a LIKE or
// SIMILAR TO (the value, the pattern and the escape character, if there is
// one). The type is the combined type of the other operands, as a character
// string. If all of the operands are dynamic parameters, they are all
// character strings.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxv
fn (mut c Compiler) with_pattern_types(value CompileResult, pattern CompileResult, escape CompileResult, has_escape bool) (CompileResult, CompileResult, CompileResult) {
	mut operands := [value, pattern]
	if has_escape {
		operands << escape
	}

	operands = if operands.all(c.is_untyped(it)) {
		operands.map(c.with_type(it, character_type(untyped_parameter_type)))
	} else {
		c.with_types(operands, character_type)
	}

	return operands[0], operands[1], if has_escape { operands[2] } else { escape }
}

// with_similar_substring_types gives types to the dynamic parameters of a
// SUBSTRING ... SIMILAR, if one of the other operands is a character string.
// The value and the pattern are a CHARACTER VARYING(ML), and the escape
// character is a CHARACTER(1). If all of the operands are dynamic parameters,
// they stay untyped.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.vii, 5.a.vii.1.A-D, 5.a.vii.2, 5.a.vii.2.A and 5.a.vii.2.B
fn (mut c Compiler) with_similar_substring_types(value CompileResult, pattern CompileResult, escape CompileResult) (CompileResult, CompileResult, CompileResult) {
	if ![value, pattern, escape].any(!c.is_untyped(it) && it.typ.typ.is_string()) {
		return value, pattern, escape
	}

	typ := character_type(untyped_parameter_type)

	return c.with_type(value, typ), c.with_type(pattern, typ), c.with_type(escape, Type{.is_character, 1, 0, false, false})
}

// with_argument_types gives types to the dynamic parameters that are arguments
// of a function:
//
// - CHAR_LENGTH, LENGTH, OCTET_LENGTH, REVERSE, UPPER, LOWER, LEFT, RIGHT,
//   POSITION, STARTS_WITH, ENDS_WITH, MOD, GCD and LCM have their own rules.
// - vsql uses the rules of an SQL-invoked routine for a different function. An
//   argument gets the type of its parameter (a character string becomes a
//   CHARACTER VARYING(ML)). This is true only if there is one function with
//   that name and number of arguments. If not, the type is ambiguous (for
//   example, for ABS).
// - The argument of an aggregate function cannot be a dynamic parameter.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.iii, 5.a.iv and 5.a.v
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxx.1 and 5.a.xxx
fn (mut c Compiler) with_argument_types(function_name string, args []CompileResult) []CompileResult {
	return match function_name {
		// UPPER and LOWER also have a CHARACTER LARGE OBJECT form, but a dynamic
		// parameter is a CHARACTER VARYING, like all other character strings.
		'CHAR_LENGTH', 'LENGTH', 'OCTET_LENGTH', 'REVERSE', 'UPPER', 'LOWER' {
			args.map(c.with_type(it, character_type(untyped_parameter_type)))
		}
		// LEFT and RIGHT (V404-16 and V404-17) also accept a binary string. For
		// a dynamic parameter, vsql uses the character string form. Thus, the
		// string is a CHARACTER VARYING, and n is a BIGINT.
		'LEFT', 'RIGHT' {
			if args.len == 2 {
				[c.with_type(args[0], character_type(untyped_parameter_type)),
					c.with_type(args[1], Type{.is_bigint, 0, 0, false, false})]
			} else {
				args
			}
		}
		'POSITION', 'STARTS_WITH', 'ENDS_WITH' {
			c.with_types(args, character_type)
		}
		'MOD', 'GCD', 'LCM' {
			c.with_types(args, same_type)
		}
		else {
			candidates := c.conn.funcs.filter(it.name == function_name
				&& it.arg_types.len == args.len && !it.is_agg)
			if candidates.len == 1 {
				c.with_field_types(args, candidates[0].arg_types.map(character_type(it)))
			} else {
				args
			}
		}
	}
}

// same_type is the derive of with_types for a dynamic parameter that has the
// same type as the other operands.
fn same_type(typ Type) Type {
	return typ
}

// character_type is the derive of with_types for a dynamic parameter of an
// operation on character strings. A character string becomes a CHARACTER
// VARYING of the maximum length (ML, which the standard lets each
// implementation decide). A different type stays the same.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5
fn character_type(typ Type) Type {
	if typ.typ.is_string() {
		return Type{.is_varchar, max_character_length, 0, false, false}
	}

	return typ
}
