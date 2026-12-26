// v007_show.v contains the SHOW statements, which are not part of the standard.
// Each SHOW <subcommand> is a short way to write a query of the
// INFORMATION_SCHEMA (or VSQL schema). Each subcommand is its own extension
// (V007 to V011), but they have the same options (IN and LIKE).

module vsql

import strings

// ShowQuery is the query of a subcommand after SHOW (see show_statement). The
// query returns column, sorted, from the view.
struct ShowQuery {
	// feature is the Feature ID of the subcommand, and like_feature and
	// in_feature are the Feature IDs of its options. in_feature is empty if the
	// subcommand cannot have IN.
	feature      string
	like_feature string
	in_feature   string
	column       string
	// name_column is the column that LIKE matches, if it is not column.
	name_column string
	view        string
	// catalog_column is the column of the catalog name, if the view has one.
	// The query only returns the objects of the current catalog.
	catalog_column string
	// schema_column is the column of the schema name, if the objects are in a
	// schema. The query only returns the objects of one schema, which is the
	// current schema if there is no IN.
	schema_column string
	// condition is another condition of the query, if there is one.
	condition string
	// distinct is true if two rows of the view can have the same value.
	distinct bool
}

// show_functions_view has a prototype for each function, such as "GCD(A
// INTEGER, B INTEGER) RETURNS INTEGER". Each row of VSQL.FUNCTIONS is one
// function, or one overload of a function. A function that is part of the
// grammar (such as SUBSTRING) has no data type, thus its prototype is only its
// name.
//
// A join of the two views is slow, because they have no index. Thus, the rows
// of the two views are in one UNION ALL, which GROUP BY puts together for each
// function. The rows of the parameters have an empty NAME and RET, and the row
// of the function has POS 0. Thus MAX finds the name and data type, and the
// FILTER of LISTAGG only has the parameters. A value is never NULL, because
// an aggregate function that removes a NULL is a warning (01003).
//
// Some functions are part of the grammar, but are also in VSQL.FUNCTIONS with
// their parameters. Their prototypes are written as you call them, with the
// optional parts in brackets, as the docs show them:
//
// - POSITION has IN between its parameters, such as "POSITION(CHARACTER
//   VARYING IN CHARACTER VARYING [ USING { CHARACTERS | OCTETS } ]) RETURNS
//   INTEGER". Only the overloads of character strings can have USING.
// - CHAR_LENGTH and CHARACTER_LENGTH can have USING after the parameter.
// - COUNT(*) has no parameter, thus it is not in VSQL.FUNCTIONS, and its
//   prototype is another row.
//
// A CASE of two literals is a CHARACTER with the length of the longer one,
// which has spaces at the end. Thus, USING is a CAST to CHARACTER VARYING.
const show_functions_view = "(SELECT name, name || CASE WHEN ret = '' THEN '' ELSE '(' || " +
	"CASE WHEN name = 'POSITION' THEN REPLACE(params, ', ', ' IN ') ELSE params END || " +
	"CASE WHEN name IN ('POSITION', 'CHAR_LENGTH', 'CHARACTER_LENGTH') AND params LIKE 'CHARACTER%' " +
	"THEN CAST(' [ USING { CHARACTERS | OCTETS } ]' AS VARCHAR(34)) ELSE '' END || ') RETURNS ' || ret END AS prototype " +
	"FROM (SELECT MAX(name) AS name, MAX(ret) AS ret, COALESCE(LISTAGG(param, ', ') WITHIN GROUP (ORDER BY pos) FILTER (WHERE pos > 0), '') AS params " +
	"FROM (SELECT specific_name, routine_name AS name, COALESCE(data_type, '') AS ret, '' AS param, 0 AS pos FROM vsql.functions " +
	"UNION ALL SELECT specific_name, '', '', COALESCE(parameter_name || ' ', '') || data_type, ordinal_position FROM vsql.function_parameters) AS t " +
	"GROUP BY specific_name) AS g UNION ALL VALUES ('COUNT', 'COUNT(*) RETURNS INTEGER')) AS f"

// show_queries is the query of each subcommand after SHOW, sorted by name.
const show_queries = {
	'FUNCTIONS': ShowQuery{
		feature:      vsql_show_functions
		like_feature: vsql_show_functions_like
		column:       'prototype'
		name_column:  'name'
		view:         show_functions_view
		distinct:     true
	}
	'SCHEMAS':   ShowQuery{
		feature:        vsql_show_schemas
		like_feature:   vsql_show_schemas_like
		column:         'schema_name'
		view:           'information_schema.schemata'
		catalog_column: 'catalog_name'
	}
	'SEQUENCES': ShowQuery{
		feature:        vsql_show_sequences
		like_feature:   vsql_show_sequences_like
		in_feature:     vsql_show_sequences_in
		column:         'sequence_name'
		view:           'information_schema.sequences'
		catalog_column: 'sequence_catalog'
		schema_column:  'sequence_schema'
	}
	'TABLES':    ShowQuery{
		feature:        vsql_show_tables
		like_feature:   vsql_show_tables_like
		in_feature:     vsql_show_tables_in
		column:         'table_name'
		view:           'information_schema.tables'
		catalog_column: 'table_catalog'
		schema_column:  'table_schema'
		condition:      "table_type = 'BASE TABLE'"
	}
	'VIEWS':     ShowQuery{
		feature:        vsql_show_views
		like_feature:   vsql_show_views_like
		in_feature:     vsql_show_views_in
		column:         'table_name'
		view:           'information_schema.tables'
		catalog_column: 'table_catalog'
		schema_column:  'table_schema'
		condition:      "table_type = 'VIEW'"
	}
}

// show_statement is a SHOW, which has a subcommand and options, in any order:
//
//   SHOW <subcommand> [ IN { CURRENT_SCHEMA | <schema name> } ] [ LIKE <pattern> ]
//
// Each subcommand has its own Feature IDs (see show_queries):
// - VXXX-01 is the subcommand, such as V010-01 for SHOW TABLES.
// - VXXX-02 is LIKE, which only returns the names that match the pattern (for
//   FUNCTIONS, the name and not the prototype). The pattern is a
//   <character string literal>. It does not use the case of the letters (like
//   ILIKE), thus 'artists%' matches ARTISTS.
// - VXXX-03 is IN, which changes the schema. Only a subcommand of the objects
//   of a schema can have IN.
//
// Each option can only be there one time. The statement is the query of the
// subcommand (see ShowQuery), thus it returns the same rows as that query. Only
// the features of SHOW are flagged, because the statement does not have the
// query in it (see QueryExpression.show).
fn (mut p Parser) show_statement() !Stmt {
	p.expect(token_show)!
	if p.peek() == token_create {
		return p.show_create_statement()!
	}
	if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'STORAGE') {
		return p.show_storage_statement()!
	}
	if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'EXPLAIN') {
		p.pos++
		return p.show_explain()
	}
	if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'COSTS') {
		p.pos++
		return p.show_costs()
	}
	if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'OPTIMIZATIONS') {
		p.pos++
		return p.show_optimizations()
	}
	// The subcommand is a word in any case, such as "tables" for TABLES.
	mut show := ShowQuery{}
	for name, query in show_queries {
		if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, name) {
			show = query
			p.pos++
			break
		}
	}
	if show.column == '' {
		return sqlstate_42601('SHOW must be followed by one of: ${show_queries.keys().join(', ')}')
	}
	p.flag(show.feature)

	mut schema := ''
	mut pattern := ''
	for {
		if show.in_feature != '' && schema == '' && p.accept(token_in) {
			p.flag(show.in_feature)
			schema = 'CURRENT_SCHEMA'
			if !p.accept(token_current_schema) {
				name := new_schema_identifier(p.identifier()!.identifier)!.schema_name
				schema = "'" + name.replace("'", "''") + "'"
			}
		} else if pattern == '' && p.accept(token_like) {
			p.flag(show.like_feature)
			if p.peek() != token_literal_string {
				return unhandled()
			}
			token := p.tokens[p.pos]
			p.pos++
			pattern = p.text[token.start..token.end]
		} else {
			break
		}
	}

	// A builder, because -autofree does not free an interpolation or a call
	// result that is added to a string or an array.
	mut b := strings.new_builder(128)
	defer {
		$if autofree {
			unsafe { b.free() }
		}
	}
	b.write_string('SELECT ')
	if show.distinct {
		b.write_string('DISTINCT ')
	}
	b.write_string(show.column)
	b.write_string(' FROM ')
	b.write_string(show.view)
	mut conditions := 0
	if show.catalog_column != '' {
		b.write_string(where_or_and(conditions))
		b.write_string(show.catalog_column)
		b.write_string(' = CURRENT_CATALOG')
		conditions++
	}
	if show.schema_column != '' {
		b.write_string(where_or_and(conditions))
		b.write_string(show.schema_column)
		b.write_string(' = ')
		if schema == '' {
			b.write_string('CURRENT_SCHEMA')
		} else {
			b.write_string(schema)
		}
		conditions++
	}
	if show.condition != '' {
		b.write_string(where_or_and(conditions))
		b.write_string(show.condition)
		conditions++
	}
	if pattern != '' {
		b.write_string(where_or_and(conditions))
		if show.name_column == '' {
			b.write_string(show.column)
		} else {
			b.write_string(show.name_column)
		}
		b.write_string(' ILIKE ')
		b.write_string(pattern)
		conditions++
	}
	b.write_string(' ORDER BY ')
	b.write_string(show.column)
	text := b.str()
	// The statement of SHOW owns the nodes of the query.
	query := parse_text_boxes(text, p.ast_boxes)! as QueryExpression

	// A local, because -autofree frees query after a spread only when the
	// spread is not returned.
	retyped := QueryExpression{
		...query
		show: true
	}
	return retyped
}

// where_or_and is the text before a condition of the query of SHOW, when it
// already has n conditions.
fn where_or_and(n int) string {
	return if n == 0 { ' WHERE ' } else { ' AND ' }
}

// show_explain_query is the query of SHOW EXPLAIN (V015-01). It has the steps
// of the plan of the statement before it, and what happened when they ran
// (see LastExplain). It has no options.
const show_explain_query = 'SELECT step, description, optimizations, actual_rows, actual_loops, actual_time FROM vsql.last_explain ORDER BY step'

fn (mut p Parser) show_explain() !Stmt {
	p.flag(vsql_show_explain)
	return show_fixed_query(show_explain_query, p.ast_boxes)
}

// show_optimizations_query is the query of SHOW OPTIMIZATIONS (V016-01). It has
// the code and description of each query optimization (see
// query_optimizations.v), and if it is on (see SET OPTIMIZATIONS). It has no
// options.
const show_optimizations_query = 'SELECT code, description, is_enabled FROM vsql.optimizations ORDER BY code'

fn (mut p Parser) show_optimizations() !Stmt {
	p.flag(vsql_show_optimizations)
	return show_fixed_query(show_optimizations_query, p.ast_boxes)
}

// show_fixed_query is the statement of a SHOW that is always the same query.
// The statement owns the nodes of the query (see boxes).
fn show_fixed_query(text string, boxes &AstBoxes) !Stmt {
	query := parse_text_boxes(text, boxes)! as QueryExpression

	return QueryExpression{
		...query
		show: true
	}
}

// show_costs_query is the query of SHOW COSTS (V019-01). It has the weights of
// the costs of the current catalog (see v018_set_costs.v). It has no options.
const show_costs_query = 'SELECT name, weight, source FROM vsql.costs ORDER BY name'

fn (mut p Parser) show_costs() !Stmt {
	p.flag(vsql_show_costs)
	query := parse_text_boxes(show_costs_query, p.ast_boxes)! as QueryExpression

	// A local, because -autofree frees query after a spread only when the
	// spread is not returned.
	retyped := QueryExpression{
		...query
		show: true
	}
	return retyped
}
