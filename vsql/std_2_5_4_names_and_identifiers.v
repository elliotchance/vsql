module vsql

// ISO/IEC 9075-2:2023, 5.4, Names and identifiers
//
// This file contains the names of objects, such as tables, columns and schemas.

// Identifier is used to describe an object within a schema (such as a table
// name) or a property of an object (like a column name of a table). Do not
// instantiate this directly. Instead, use the correct ``new_*_identifier()``
// function.
//
// If you need the fully qualified (canonical) form of an identifier, use
// ``Connection.resolve_schema_identifier()``.
pub struct Identifier {
pub:
	// catalog_name is optional. If it is not given, vsql uses the
	// CURRENT_CATALOG.
	catalog_name string
	// schema_name is optional. If not provided, it will use CURRENT_SCHEMA.
	schema_name string
	// entity_name is the name of something inside of a schema, such as a table
	// or sequence. It is case sensitive.
	entity_name string
	// sub_entity_name would represent a column name. It is case sensitive.
	sub_entity_name string
	// custom_id is a way to override how the identifier is shown and stored.
	// Only internal identifiers use it.
	custom_id string
	// custom_typ is the type of an internal identifier (see custom_id), such as
	// the result of an aggregate function.
	custom_typ Type
}

// new_table_identifier is the correct way to create a new Identifier that
// represents a table. It can take several forms:
//
//   foo                   => FOO
//   "foo"                 => foo
//   schema.Bar            => SCHEMA.BAR
//   "Schema".bar          => Schema.BAR
//   "Fully"."Qualified"   => Fully.Qualified
//
// It's important to note that when a schema is not provided it will be left
// blank. You will need to use Connection.resolve_schema_identifier() to fill in
// the missing schema.
//
// An error is returned if the identifer is not valid (cannot be parsed).
//
// Even though it's valid to have a '.' in an entity name (ie. "foo.bar"),
// new_table_identifier does not correct parse this yet.
fn new_table_identifier(s string) !Identifier {
	return new_identifier2(s)
}

fn new_function_identifier(s string) !Identifier {
	return new_identifier2(s)
}

fn new_schema_identifier(s string) !Identifier {
	return new_identifier1(s)
}

fn new_identifier1(s string) !Identifier {
	parts := split_identifier_parts(s)!

	match parts.len {
		1 {
			check_schema_name(parts[0])!
			return Identifier{
				schema_name: parts[0]
			}
		}
		2 {
			check_schema_name(parts[1])!
			return Identifier{
				catalog_name: parts[0]
				schema_name:  parts[1]
			}
		}
		else {
			return sqlstate_42602('invalid identifier: ${s}')
		}
	}
}

fn new_identifier2(s string) !Identifier {
	parts := split_identifier_parts(s)!

	match parts.len {
		1 {
			return Identifier{
				entity_name: parts[0]
			}
		}
		2 {
			check_schema_name(parts[0])!
			return Identifier{
				schema_name: parts[0]
				entity_name: parts[1]
			}
		}
		3 {
			check_schema_name(parts[1])!
			return Identifier{
				catalog_name: parts[0]
				schema_name:  parts[1]
				entity_name:  parts[2]
			}
		}
		else {
			return sqlstate_42602('invalid identifier: ${s}')
		}
	}
}

// new_column_identifier is the correct way to create a new Identifier that
// represents a table column. It can take several forms:
//
//   col                            => COL
//   "col"                          => col
//   tbl.Bar                        => TBL.BAR
//   "Table".bar                    => Table.BAR
//   schema.tbl.Bar                 => SCHEMA.TBL.BAR
//   "Schema"."Table".bar           => Schema.Table.BAR
//   "Fully"."Qualified"."Column"   => Fully.Qualified.Column
//
// It's important to note that when a schema is not provided it will be left
// blank. You will need to use Connection.resolve_schema_identifier() to fill in
// the missing schema.
//
// An error is returned if the identifer is not valid (cannot be parsed).
//
// Even though it's valid to have a '.' in an entity name (ie. "foo.bar"),
// new_column_identifier does not correct parse this yet.
fn new_column_identifier(s string) !Identifier {
	return new_identifier3(s)
}

fn new_identifier3(s string) !Identifier {
	parts := split_identifier_parts(s)!

	match parts.len {
		1 {
			return Identifier{
				sub_entity_name: parts[0]
			}
		}
		2 {
			return Identifier{
				entity_name:     parts[0]
				sub_entity_name: parts[1]
			}
		}
		3 {
			check_schema_name(parts[0])!
			return Identifier{
				schema_name:     parts[0]
				entity_name:     parts[1]
				sub_entity_name: parts[2]
			}
		}
		4 {
			check_schema_name(parts[1])!
			return Identifier{
				catalog_name:    parts[0]
				schema_name:     parts[1]
				entity_name:     parts[2]
				sub_entity_name: parts[3]
			}
		}
		else {
			// More parts would be fields of a row type, which aren't supported.
			//
			// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 5
			return sqlstate_42601('invalid column reference: ${parts.map(requote_identifier(it)).join('.')}')
		}
	}
}

// check_schema_name returns an error for a schema name that can't be used. The
// Definition Schema has this name (ISO/IEC 9075-11:2006, 4.1), so nothing
// else can.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 10
fn check_schema_name(name string) ! {
	if name == 'DEFINITION_SCHEMA' {
		return sqlstate_42601('DEFINITION_SCHEMA cannot be used as a schema name')
	}
}

fn split_identifier_parts(s string) ![]string {
	if s == '' {
		return sqlstate_42602('cannot use empty string for identifier')
	}

	mut parts := []string{}
	mut s2 := s
	for s2 != '' {
		if s2[0] == `"` {
			// A doubled quote ("") is one quote character of the name.
			mut part := []u8{}
			mut i := 1
			for {
				if i >= s2.len {
					return sqlstate_42602('invalid identifier chain: ${s}')
				}
				if s2[i] == `"` {
					if i + 1 < s2.len && s2[i + 1] == `"` {
						part << `"`
						i += 2
						continue
					}
					break
				}
				part << s2[i]
				i++
			}
			parts << part.bytestr()
			s2 = s2[i + 1..]
		} else {
			// A regular identifier is its case-normal form, which is the same as
			// a delimited identifier in upper case (ISO/IEC 9075-2:2023, 5.2,
			// <token> and <separator>, Syntax Rules, 25 to 29).
			mut index := s2.index('.') or { -1 }
			if index < 0 {
				parts << s2.to_upper()
				break
			}
			if index > 0 {
				parts << s2[..index].to_upper()
			}
			s2 = s2[index + 1..]
		}
	}

	// The maximum length of an identifier is implementation-defined, but F391
	// (long identifiers) needs at least 128 characters (ISO/IEC 9075-2:2023,
	// 5.2, <token> and <separator>, Syntax Rules, 13 and 14). Some names (such as of a
	// schema or sequence) are in the keys of objects in the file, which must fit
	// in a page.
	for part in parts {
		if part.runes().len > max_identifier_length {
			return sqlstate_42601('identifier is longer than ${max_identifier_length} characters: ${part}')
		}
	}

	return parts
}

const max_identifier_length = 128

// delimit_identifier always quotes the name, like "foo" or "FOO". Use this
// (rather than requote_identifier) when the SQL needs to mean the same thing
// in every version of vsql, even if new reserved words are added.
//
// A quote in the name is doubled ("").
fn delimit_identifier(s string) string {
	return '"${s.replace('"', '""')}"'
}

// requote_identifier only quotes the name if it needs to be, so that the
// result can be parsed back into the same name.
fn requote_identifier(s string) string {
	// The names of subqueries (such as $1) aren't parsed, so they aren't quoted.
	if s.starts_with('$') || (s.to_upper() == s && is_regular_identifier(s)) {
		return s
	}

	return delimit_identifier(s)
}

// without_catalog_qualifiers returns a statement with the catalog name removed
// from each column reference, which is the only name that has four parts. The
// catalog of a stored definition is always the file (see
// Compiler.stored_definition), but a dump can be loaded into a file with any
// name.
fn without_catalog_qualifiers(stmt string) !string {
	return without_qualifiers(stmt, fn (parts []string) int {
		return if parts.len == 4 { 1 } else { 0 }
	})
}

// without_qualifiers returns a statement with the first parts of some of its
// names (identifier chains, such as S.T.X) removed. qualifiers is the number of
// parts to remove from a name, given the parts as they're stored (see
// name_part). The text is changed rather than the statement because a default
// or generation expression is kept as it was written, so a name can be in any
// case, have spaces or comments around its periods, or be in a comment or
// string that must not be changed. Those are found by the tokens.
fn without_qualifiers(stmt string, qualifiers fn ([]string) int) !string {
	tokens := tokenize(stmt)!
	mut result := []u8{cap: stmt.len}
	mut copied := 0
	mut i := 0
	for i < tokens.len {
		mut parts := []string{}
		mut j := i
		for j < tokens.len {
			parts << name_part(stmt, tokens[j]) or { break }
			j++
			if j + 1 >= tokens.len || tokens[j].token != token_operator_period {
				break
			}
			j++
		}
		n := qualifiers(parts)
		if n > 0 {
			result << stmt[copied..tokens[i].start].bytes()
			copied = tokens[i + 2 * n].start
		}
		i = if j > i { j } else { i + 1 }
	}
	result << stmt[copied..].bytes()

	return result.bytestr()
}

// name_part is a token that's a part of a name, as the name is stored: a
// regular identifier or a non-reserved word is upper case, and a delimited
// identifier is without its quotes. It's none if the token can't be a name.
fn name_part(text string, t Token) ?string {
	match t.token {
		token_literal_identifier {
			identifier := t.identifier(text)
			if identifier.starts_with('"') {
				return identifier#[1..-1].replace('""', '"')
			}

			return identifier.to_upper()
		}
		token_literal_string, token_literal_binary {}
		else {
			name := t.string_value()
			if keyword_token(name, 0, name.len) == t.token {
				return name
			}
		}
	}

	return none
}

// is_regular_identifier is true if s is read as a name without quotes. It must
// only contain identifier characters, and not be a token other than a
// non-reserved word (see tokenize and "non-reserved words" in grammar.y).
fn is_regular_identifier(s string) bool {
	for i, c in s.runes() {
		if !is_identifier_char(c, i > 0) {
			return false
		}
	}

	upper := s.to_upper()
	if upper == 'E' || upper == 'LIMIT' {
		return true
	}
	tok_number := token_numbers[upper] or { return true }

	// Only a non-reserved word can be a regular identifier.
	return tok_number >= token_a && tok_number <= token_zone
}

// token_numbers is the token of each name in token_labels, so that a name can be
// found without going through all of them.
const token_numbers = new_token_numbers()

fn new_token_numbers() map[string]int {
	mut tokens := map[string]int{}
	for tok_pos, tok_name in token_labels {
		tokens[tok_name] = tok_pos
	}

	return tokens
}

fn (e Identifier) compile(mut c Compiler) !CompileResult {
	// A name in an ORDER BY is the column of the result with that name, if there
	// is one, even if it's also the name of a column of a table. That column is
	// already allowed by the select list, so the rules for a column that's in a
	// sort key (DISTINCT and grouping) don't apply. It isn't in the scope of the
	// argument of an aggregate function, or of a subquery (a subquery has its own
	// Compiler).
	//
	// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 9.a.i and 9.c
	if e.entity_name == '' && e.custom_id == '' && !c.in_aggregate {
		if exprs := c.result_columns[e.sub_entity_name] {
			if exprs.len > 1 {
				return sqlstate_42702(e.sub_entity_name)
			}

			mut select_list := Compiler{
				conn:   c.conn
				params: c.params
				tables: c.tables
			}
			result := exprs[0].compile(mut select_list)!
			if select_list.uses_next_value {
				c.next_value_sort_keys << exprs[0]
			}

			return result
		}
	}

	// The column must exist before it can be checked against the grouping
	// columns, otherwise an unknown column would be reported as not grouped.
	aggregated_columns := c.aggregated_columns.len
	outer_references := c.outer_references
	compiled := e.compile_column(mut c)!
	is_outer_reference := c.outer_references > outer_references
	c.flag_column_reference(e)
	if c.conn.recursive_queries.len > 0 && e.custom_id == '' {
		for _, table in c.tables {
			if e.is_column_of_table(c.conn, table) {
				if (table.column(e.sub_entity_name) or { Column{} }).recursive {
					c.recursive_refs++
				}
			}
		}
	}
	c.record_column_usage(e)

	// A sort key of a grouped query that references a column that isn't a
	// column of the result (one that isn't in the select list, including in an
	// aggregate function) needs F868.
	//
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Conformance Rules, 25
	if c.in_sort_key && e.custom_id == '' && c.grouping_columns != none {
		c.conn.flag('F868')
	}

	// A column of this query, rather than an outer reference (which is added by
	// compile_outer).
	if c.in_aggregate && e.custom_id == '' && c.aggregated_columns.len == aggregated_columns {
		c.aggregated_columns << AggregatedColumn{
			scope: -1
			name:  e.str()
		}
	}

	// A group-invariant column reference must be a grouping column, since there
	// are no functional dependencies (Feature T301). An outer reference isn't a
	// column of this query, so it has one value for each evaluation of it, and
	// compile_outer has already checked it against the grouping columns of its
	// own query.
	//
	// ISO/IEC 9075-2:2023, 6.7, <column reference>, Conformance Rules, 2
	// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 15
	//
	// A column of a derived table with a duplicated name (see
	// add_correlation_plan) is still a column reference, from "SELECT *".
	is_column_reference := e.custom_id == '' || e.is_position_key()
	if grouping_columns := c.grouping_columns {
		if is_column_reference && !c.in_aggregate && !is_outer_reference
			&& !e.is_grouping_column(grouping_columns) {
			return sqlstate_42803(e.column_str())
		}

		// A reference (even in an aggregate function) in the select list or
		// HAVING to a grouping column that's a character string or a datetime
		// with a time zone. Without functional dependencies (T301), a grouping
		// column is the only column that's functionally dependent on the
		// grouping columns. ORDER BY isn't included.
		//
		// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.ac
		if is_column_reference && !c.in_sort_key && is_nondeterministic_type(compiled.typ)
			&& e.is_grouping_column(grouping_columns) {
			c.conn.check_deterministic('GROUP BY of ${compiled.typ}')!
		}
	}

	if distinct_columns := c.distinct_columns {
		if is_column_reference && !e.is_grouping_column(distinct_columns) {
			return sqlstate_42p10(e.column_str())
		}
	}

	// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 17.d
	if c.check_column != '' && e.custom_id == '' && e.sub_entity_name != c.check_column {
		return sqlstate_42601('CHECK on column ${c.check_column} cannot use column ${e.sub_entity_name}')
	}
	if c.restricted != '' && e.custom_id == '' {
		c.check_columns[e.sub_entity_name] = true
	}

	// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 10.c
	if c.generation_column != '' && e.custom_id == '' {
		table := c.tables[c.context.id()] or { &Table{} }
		column := table.column(e.sub_entity_name) or { Column{} }
		if _ := column.generated {
			return sqlstate_42601('generation expression of ${c.generation_column} cannot use generated column ${e.sub_entity_name}')
		}
	}

	if c.conn.collect_columns && e.custom_id == '' {
		c.conn.collect_column(e, c.tables)
	}

	return compiled
}

// is_position_key is true for a column of a derived table that has the same
// name as another column of it, which is read with a key for its position (see
// add_correlation_plan).
fn (e Identifier) is_position_key() bool {
	return e.custom_id != '' && e.entity_name != '' && e.sub_entity_name != ''
}

// column_str is the name of a column reference in a message, which is the
// table and column name for a position key, rather than the key.
fn (e Identifier) column_str() string {
	return Identifier{
		...e
		custom_id: ''
	}.str()
}

// is_grouping_column is true if the column reference is one of the grouping
// columns. A qualified name must also match the table.
fn (e Identifier) is_grouping_column(grouping_columns []Column) bool {
	for column in grouping_columns {
		if e.sub_entity_name == column.name.sub_entity_name
			&& (e.entity_name == '' || e.entity_name == column.name.entity_name) {
			return true
		}
	}

	return false
}

fn (e Identifier) compile_column(mut c Compiler) !CompileResult {
	// There are lots of ways to reoslve an identifer...
	//
	// The id is only made once, rather than for each row.
	id := e.id()

	// 1. custom_id is used as a hack to wrap aggregate functions. This should be
	// removed in the future.
	if e.custom_id != '' {
		return CompileResult{
			run:          fn [e, id] (mut conn Connection, data Row, params map[string]Value) !Value {
				return data.data.get(id) or { return sqlstate_42703_reference('${e}', Identifier{}, e.sub_entity_name) }
			}
			typ:          e.custom_typ
			contains_agg: false
		}
	}

	// A column of a query that contains this subquery (an outer reference),
	// unless it's a column of this query.
	if c.conn.subquery_scopes.len > 0 && !e.is_column_of(c.conn, c.tables, c.context) {
		for i := c.conn.subquery_scopes.len - 1; i >= 0; i-- {
			scope := c.conn.subquery_scopes[i]
			if e.is_column_of(c.conn, scope.tables, scope.context) {
				if e.is_ambiguous_in(c.conn, scope.tables) {
					return sqlstate_42702(e.sub_entity_name)
				}
				return e.compile_outer(mut c, i)
			}
		}
	}

	// A column must be in one of the tables in the FROM clause.
	if c.tables.len > 0 && c.context.entity_name == ''
		&& !e.is_column_of(c.conn, c.tables, c.context) {
		return sqlstate_42703_reference(c.conn.resolve_identifier(e).str(),
			e.qualifying_table(c), e.sub_entity_name)
	}

	if e.is_ambiguous_in(c.conn, c.tables) {
		return sqlstate_42702(e.sub_entity_name)
	}

	// 2. A qualified field in a subquery table.
	if table := c.tables[e.entity_name] {
		column := table.column(e.sub_entity_name) or { Column{} }
		if column.name.sub_entity_name == e.sub_entity_name {
			return CompileResult{
				run:          fn [e, id] (mut conn Connection, data Row, params map[string]Value) !Value {
					return data.data.get(id) or { return sqlstate_42703_reference('${e}', Identifier{}, e.sub_entity_name) }
				}
				typ:          column.typ
				contains_agg: false
			}
		}
	}

	// 3. Try to use the context, which is the table of an UPDATE. Only that
	// table is in scope, so a column qualified with another table isn't a column
	// of it.
	if c.context.entity_name != '' && e.entity_name != '' {
		qualifier := if c.stored_definition {
			c.context
		} else {
			c.conn.resolve_identifier(Identifier{
				catalog_name: e.catalog_name
				schema_name:  e.schema_name
				entity_name:  e.entity_name
			})
		}
		if qualifier.catalog_name != c.context.catalog_name
			|| qualifier.schema_name != c.context.schema_name
			|| qualifier.entity_name != c.context.entity_name {
			return sqlstate_42p01_table(qualifier)
		}

		// The table of a CHECK constraint doesn't exist yet when the CREATE TABLE
		// is checked (see CheckConstraintDefinition.compile).
		if table := c.tables[qualifier.id()] {
			if column := table.column(e.sub_entity_name) {
				column_id := column.name.id()
				return CompileResult{
					run:          fn [column, column_id] (mut conn Connection, data Row, params map[string]Value) !Value {
						return data.data.get(column_id) or {
							return sqlstate_42703_reference('${column.name}', Identifier{}, column.name.sub_entity_name)
						}
					}
					typ:          column.typ
					contains_agg: false
				}
			}
		}
	}

	mut ident := c.conn.resolve_identifier(Identifier{
		catalog_name:    if c.context.catalog_name != '' {
			c.context.catalog_name
		} else {
			e.catalog_name
		}
		schema_name:     if c.context.schema_name != '' {
			c.context.schema_name
		} else {
			e.schema_name
		}
		entity_name:     if c.context.entity_name != '' {
			c.context.entity_name
		} else {
			e.entity_name
		}
		sub_entity_name: e.sub_entity_name
	})
	mut catalog := c.conn.catalogs[ident.catalog_name] or {
		return sqlstate_42703_reference('${ident}', Identifier{}, ident.sub_entity_name)
	}
	// The table is looked up by name, rather than going through every table,
	// since getting the Table of a virtual table copies all of its columns.
	table_id := Identifier{
		schema_name: ident.schema_name
		entity_name: ident.entity_name
	}.storage_id()
	// A view is only a table in the FROM clause (see create_view_plan), and its
	// columns don't have the catalog in their names.
	if table_id in catalog.storage.views {
		if table := c.tables[Identifier{
			schema_name: ident.schema_name
			entity_name: ident.entity_name
		}.id()]
		{
			if column := table.column(ident.sub_entity_name) {
				column_id := column.name.id()
				return CompileResult{
					run:          fn [column, column_id] (mut conn Connection, data Row, params map[string]Value) !Value {
						return data.data.get(column_id) or {
							return sqlstate_42703_reference('${column.name}', Identifier{}, column.name.sub_entity_name)
						}
					}
					typ:          column.typ
					contains_agg: false
				}
			}
		}
	}

	mut found := ?Table(none)
	if table := catalog.storage.tables[table_id] {
		found = table
	} else if virtual_table := catalog.virtual_tables[table_id] {
		found = virtual_table.table()
	}
	if table := found {
		column := table.column(ident.sub_entity_name) or { Column{} }
		if column.name.sub_entity_name == ident.sub_entity_name {
			ident_id := ident.id()
			return CompileResult{
				run:          fn [ident, ident_id] (mut conn Connection, data Row, params map[string]Value) !Value {
					return data.data.get(ident_id) or {
						return sqlstate_42703_reference('${ident}', Identifier{}, ident.sub_entity_name)
					}
				}
				typ:          column.typ
				contains_agg: false
			}
		}
	}

	// An unqualified column name must only be in one of the tables.
	//
	// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 9.c
	if e.entity_name == '' {
		mut tables_with_column := map[string]bool{}
		for _, table in c.tables {
			if _ := table.column(e.sub_entity_name) {
				tables_with_column[table.name.id()] = true
			}
		}
		if tables_with_column.len > 1 {
			return sqlstate_42702(e.sub_entity_name)
		}
	}

	// 3. An bare field in a subquery tables.
	ident = c.conn.resolve_identifier(e)
	for _, table in c.tables {
		column := table.column(e.sub_entity_name) or { Column{} }
		if e.entity_name == '' && column.name.sub_entity_name == e.sub_entity_name {
			ident = column.name

			ident_id := ident.id()
			return CompileResult{
				run:          fn [ident, ident_id] (mut conn Connection, data Row, params map[string]Value) !Value {
					return data.data.get(ident_id) or {
						return sqlstate_42703_reference('${ident}', Identifier{}, ident.sub_entity_name)
					}
				}
				typ:          column.typ
				contains_agg: false
			}
		}
	}

	return sqlstate_42703_reference('${ident}', Identifier{}, ident.sub_entity_name)
}

// qualifying_table is the table in the FROM clause that a qualified column
// reference is qualified with, or empty if there isn't one.
fn (e Identifier) qualifying_table(c &Compiler) Identifier {
	if e.entity_name == '' {
		return Identifier{}
	}

	qualifier := c.conn.resolve_identifier(Identifier{
		catalog_name: e.catalog_name
		schema_name:  e.schema_name
		entity_name:  e.entity_name
	})
	for _, table in c.tables {
		if table.name.schema_name == qualifier.schema_name
			&& table.name.entity_name == qualifier.entity_name {
			return table.name
		}
	}

	return Identifier{}
}

// is_column_of is true if the column reference is a column of one of the
// tables, or of the table of the context (such as the table of an UPDATE).
fn (e Identifier) is_column_of(conn &Connection, tables map[string]&Table, context Identifier) bool {
	for _, table in tables {
		if e.is_column_of_table(conn, table) {
			return true
		}
	}

	if context.entity_name != '' {
		table_name := conn.resolve_identifier(context)
		if catalog := conn.catalogs[table_name.catalog_name] {
			if table := catalog.storage.tables[table_name.storage_id()] {
				return e.is_column_of_table(conn, table)
			}
		}
	}

	return false
}

// is_ambiguous_in is true if a table that the column could be a column of has
// more than one column with that name. Only a derived table can, such as
// "(SELECT 1 AS a, 2 AS a) AS d".
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 9.c
// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 12.b.ii.3.B
fn (e Identifier) is_ambiguous_in(conn &Connection, tables map[string]&Table) bool {
	for _, table in tables {
		if !e.is_column_of_table(conn, table) {
			continue
		}

		mut found := 0
		for column in table.columns {
			if column.name.sub_entity_name == e.sub_entity_name {
				found++
			}
		}
		if found > 1 {
			return true
		}
	}

	return false
}

fn (e Identifier) is_column_of_table(conn &Connection, table Table) bool {
	table.column(e.sub_entity_name) or { return false }

	if e.entity_name == '' {
		return true
	}

	// A derived table, or a table with a correlation name, is only known by that
	// name.
	if table.name.schema_name == '' {
		return e.schema_name == '' && e.catalog_name == '' && table.name.id() == e.entity_name
	}

	qualifier := conn.resolve_identifier(Identifier{
		catalog_name: e.catalog_name
		schema_name:  e.schema_name
		entity_name:  e.entity_name
	})

	return table.name.schema_name == qualifier.schema_name
		&& table.name.entity_name == qualifier.entity_name
		&& table.name.catalog_name in ['', qualifier.catalog_name]
}

// compile_outer compiles a reference to a column of the query of
// conn.subquery_scopes[i], which contains the subquery being compiled. It's the
// value of the column in the row of that query that the subquery is being
// evaluated for.
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 8
fn (e Identifier) compile_outer(mut c Compiler, i int) !CompileResult {
	scope := c.conn.subquery_scopes[i]
	c.outer_references++

	// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 15
	// ISO/IEC 9075-2:2023, 7.14, <having clause>, Syntax Rules, 4
	mut ungrouped := false
	if grouping_columns := scope.grouping_columns {
		ungrouped = !e.is_grouping_column(grouping_columns)
	}

	// In the argument of an aggregate function it might not need to be grouped,
	// because the aggregate function may be of the outer query (see
	// Compiler.aggregation_scope).
	if c.in_aggregate {
		c.aggregated_columns << AggregatedColumn{i, e.str(), ungrouped}
	} else if ungrouped {
		return sqlstate_42803(e.str())
	}

	// It's compiled like it is in that query, which can only see the queries that
	// contain it.
	mut outer := Compiler{
		conn:    c.conn
		params:  c.params
		tables:  scope.tables
		context: scope.context
	}
	scopes := c.conn.subquery_scopes.clone()
	c.conn.subquery_scopes = scopes[..i].clone()
	compiled := e.compile_column(mut outer) or {
		c.conn.subquery_scopes = scopes
		return err
	}
	c.conn.subquery_scopes = scopes
	c.conn.vary_subqueries(i)

	return CompileResult{
		run:          fn [i, compiled] (mut conn Connection, data Row, params map[string]Value) !Value {
			return compiled.run(mut conn, conn.subquery_scopes[i].row, params)!
		}
		typ:          compiled.typ
		contains_agg: false
	}
}

// id is the internal canonical name. How it is represented in memory during
// processing. As opposed to str() which is the human readable form.
fn (e Identifier) id() string {
	if e.custom_id != '' {
		return e.custom_id
	}

	// This is called for every name that's compiled, so it doesn't build an
	// array of the parts to join them.
	return join_name_part(join_name_part(join_name_part(e.catalog_name, e.schema_name),
		e.entity_name), e.sub_entity_name)
}

// join_name_part puts part after name with a '.', unless either is empty.
fn join_name_part(name string, part string) string {
	if part == '' {
		return name
	}

	if name == '' {
		return part
	}

	return '${name}.${part}'
}

// storage_id is the internal canonical name for disk storage, as opposed to
// str() which is the human readable form.
fn (e Identifier) storage_id() string {
	// Note: The catalog name is not included here because its registered
	// virtually on the connection to the storage.
	return join_name_part(join_name_part(storage_id_part(e.schema_name), storage_id_part(e.entity_name)),
		storage_id_part(e.sub_entity_name))
}

// storage_id_part is a part of a storage_id. A name that contains a '.' is
// quoted, otherwise "A.B".C and A."B.C" would be the same. So is a name with a
// quote, so that it can't be mistaken for a quoted name.
fn storage_id_part(part string) string {
	if part.contains('.') || part.contains('"') {
		return delimit_identifier(part)
	}

	return part
}

// storage_sql is the name as it is written in the definition of an object in
// the file, like "PUBLIC"."foo". The catalog name is not included (just like
// storage_id) because the catalog is the file itself.
pub fn (e Identifier) storage_sql() string {
	mut parts := []string{}

	if e.schema_name != '' {
		parts << delimit_identifier(e.schema_name)
	}

	if e.entity_name != '' {
		parts << delimit_identifier(e.entity_name)
	}

	if e.sub_entity_name != '' {
		parts << delimit_identifier(e.sub_entity_name)
	}

	return parts.join('.')
}

fn (e Identifier) pstr(_ map[string]Value) string {
	return e.str()
}

// str returns the identifier as it is written in SQL. Each part (catalog,
// schema, name and column) that is set is delimited if it needs to be, such as
// ``PUBLIC."foo"``.
pub fn (e Identifier) str() string {
	if e.custom_id != '' {
		return e.custom_id
	}

	mut parts := []string{}

	if e.catalog_name != '' {
		parts << requote_identifier(e.catalog_name)
	}

	if e.schema_name != '' {
		parts << requote_identifier(e.schema_name)
	}

	if e.entity_name != '' {
		parts << requote_identifier(e.entity_name)
	}

	if e.sub_entity_name != '' {
		parts << requote_identifier(e.sub_entity_name)
	}

	return parts.join('.')
}

// table_name is a <table name>: a local_or_schema_qualified_name.
fn (mut p Parser) table_name() !Identifier {
	return new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!
}

// local_or_schema_qualified_name is a <local or schema qualified name>: an
// identifier that can be qualified by a schema, and a catalog (F651).
fn (mut p Parser) local_or_schema_qualified_name() !IdentifierChain {
	mut parts := []string{}
	parts << p.identifier()!.identifier
	for parts.len < 3 && p.accept(token_operator_period) {
		parts << p.identifier()!.identifier
	}
	if parts.len == 3 {
		p.flag('F651')
	}

	return IdentifierChain{parts.join('.')}
}

// column_name is a <column name>.
fn (mut p Parser) column_name() !Identifier {
	return new_column_identifier(p.identifier()!.identifier)!
}

// correlation_name is a <correlation name>.
fn (mut p Parser) correlation_name() !Identifier {
	return new_column_identifier(p.identifier()!.identifier)!
}

// schema_name is a <schema name>, which can be qualified by a catalog (F651).
fn (mut p Parser) schema_name() !Identifier {
	name := p.identifier()!.identifier
	if !p.accept(token_operator_period) {
		return new_schema_identifier(name)!
	}
	p.flag('F651')

	return new_schema_identifier(name + '.' + p.identifier()!.identifier)!
}

// constraint_name is a <constraint name>. Every one needs F491, which includes
// the one in a <constraint name definition>.
//
// ISO/IEC 9075-2:2023, 10.8, <constraint name definition> and <constraint characteristics>, Conformance Rules, 2
fn (mut p Parser) constraint_name() !Identifier {
	name := p.local_or_schema_qualified_name()!
	p.flag('F491')

	return new_table_identifier(name.identifier)!
}

// sequence_generator_name is a <sequence generator name>.
fn (mut p Parser) sequence_generator_name() !Identifier {
	return new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!
}

// cursor_name is a <cursor name>.
fn (mut p Parser) cursor_name() !string {
	return new_column_identifier(p.identifier()!.identifier)!.sub_entity_name
}
