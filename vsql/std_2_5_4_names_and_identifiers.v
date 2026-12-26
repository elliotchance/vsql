module vsql

// ISO/IEC 9075-2:2023, 5.4, Names and identifiers
//
// This file contains the names of objects, such as tables, columns and schemas.

// Identifier is the name of an object in a schema (such as a table), or of a
// part of an object (such as a column of a table). vsql makes an Identifier
// with the correct ``new_*_identifier()`` function, and
// ``Connection.resolve_schema_identifier()`` gives its fully qualified
// (canonical) form.
pub struct Identifier {
pub:
	// catalog_name is optional. If it is not given, vsql uses the
	// CURRENT_CATALOG.
	catalog_name string
	// schema_name is optional. If it is not given, vsql uses the
	// CURRENT_SCHEMA.
	schema_name string
	// entity_name is the name of something inside of a schema, such as a table
	// or sequence. It is case sensitive.
	entity_name string
	// sub_entity_name is the name of a part of the entity, such as a column.
	// It is case sensitive.
	sub_entity_name string
	// custom_id changes how vsql shows and stores the identifier. Only internal
	// identifiers use it.
	custom_id string
	// custom_typ is the type of an internal identifier (see custom_id), such as
	// the result of an aggregate function.
	custom_typ Type
}

// new_table_identifier is the correct way to make an Identifier for a table.
// It can have these forms:
//
//   foo                   => FOO
//   "foo"                 => foo
//   schema.Bar            => SCHEMA.BAR
//   "Schema".bar          => Schema.BAR
//   "Fully"."Qualified"   => Fully.Qualified
//
// If there is no schema, the schema is blank. Use
// Connection.resolve_schema_identifier() to add the schema.
//
// It returns an error if the identifier is not valid (vsql cannot parse it). A
// delimited identifier can contain a '.', such as "foo.bar".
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

// new_column_identifier is the correct way to make an Identifier for a column
// of a table. It can have these forms:
//
//   col                            => COL
//   "col"                          => col
//   tbl.Bar                        => TBL.BAR
//   "Table".bar                    => Table.BAR
//   schema.tbl.Bar                 => SCHEMA.TBL.BAR
//   "Schema"."Table".bar           => Schema.Table.BAR
//   "Fully"."Qualified"."Column"   => Fully.Qualified.Column
//
// If there is no schema, the schema is blank. Use
// Connection.resolve_schema_identifier() to add the schema.
//
// It returns an error if the identifier is not valid (vsql cannot parse it). A
// delimited identifier can contain a '.', such as "foo.bar".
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
			// More parts would be fields of a row type, which vsql does not
			// support.
			//
			// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 5
			return sqlstate_42601('invalid column reference: ${parts.map(requote_identifier(it)).join('.')}')
		}
	}
}

// check_schema_name returns an error for a schema name that is not permitted.
// The Definition Schema has this name (ISO/IEC 9075-11:2006, 4.1), so other
// schemas cannot have it.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 10
fn check_schema_name(name string) ! {
	if name == 'DEFINITION_SCHEMA' {
		return sqlstate_42601('DEFINITION_SCHEMA cannot be used as a schema name')
	}
}

// upper_case_identifier returns the case-normal form of an identifier, which
// is its upper case form (ISO/IEC 9075-2:2023, 5.2, <token> and <separator>,
// Syntax Rules, 25). Unlike to_upper(), it uses the Unicode case mappings of
// the whole character, which can make the string longer (such as ß to SS). The
// result is in NFC like the body of a delimited identifier (Syntax Rules, 28
// and 29).
fn upper_case_identifier(s string) string {
	if s.is_pure_ascii() {
		return s.to_upper_ascii()
	}

	return normalize_nfc(replace_case_mappings(s, upper_case_mappings))
}

fn split_identifier_parts(s string) ![]string {
	if s == '' {
		return sqlstate_42602('cannot use empty string for identifier')
	}

	// start is the position where the next part begins. It is an offset into
	// s, not a copy of the rest of s. The reason is that -autofree frees a
	// copy of a parameter: https://github.com/vlang/v/issues/32453
	mut parts := []string{}
	mut start := 0
	for start < s.len {
		if s[start] == `"` {
			// A doubled quote ("") is one quote character of the name.
			mut part := []u8{}
			mut i := start + 1
			for {
				if i >= s.len {
					return sqlstate_42602('invalid identifier chain: ${s}')
				}
				if s[i] == `"` {
					if i + 1 < s.len && s[i + 1] == `"` {
						part << `"`
						i += 2
						continue
					}
					break
				}
				part << s[i]
				i++
			}
			delimited := part.bytestr()
			check_identifier_part(delimited)!
			parts << delimited
			start = i + 1
		} else {
			// A regular identifier is its case-normal form, which is the same as
			// a delimited identifier in upper case (ISO/IEC 9075-2:2023, 5.2,
			// <token> and <separator>, Syntax Rules, 25 to 29).
			index := s.index_after('.', start) or { -1 }
			end := if index < 0 { s.len } else { index }
			if end > start {
				// A local, because -autofree does not free a slice that the code
				// calls a method of.
				written := s[start..end]
				// The case mapping can make the name longer (such as ß to SS). The
				// regular identifier and the delimited identifier that is its
				// case-normal form must both have 128 or fewer characters
				// (Syntax Rules, 13 and 25). The error shows the name as written.
				check_identifier_part(written)!
				upper := upper_case_identifier(written)
				// len_utf8, and not runes().len, because -autofree does not free
				// a call result that is a receiver.
				if upper.len_utf8() > max_identifier_length {
					return sqlstate_42601('identifier is longer than ${max_identifier_length} characters: ${written}')
				}
				parts << upper
			}
			if index < 0 {
				break
			}
			start = index + 1
		}
	}

	return parts
}

// check_identifier_part checks the length of a part of an identifier as it is
// written. An identifier can have 128 or fewer characters (ISO/IEC 9075-2:2023,
// 5.2, <token> and <separator>, Syntax Rules, 13 and 14). Without F391, it can
// have 18 or fewer characters (see is_long_identifier). Some names (such as of
// a schema or sequence) are in the keys of objects in the file, which must fit
// in a page.
fn check_identifier_part(part string) ! {
	if part.runes().len > max_identifier_length {
		return sqlstate_42601('identifier is longer than ${max_identifier_length} characters: ${part}')
	}
}

const max_identifier_length = 128

// delimit_identifier always quotes the name, such as "foo" or "FOO". When the
// SQL must mean the same thing in all versions of vsql (also if a version adds
// reserved words), use this function, not requote_identifier.
//
// A quote in the name is doubled ("").
fn delimit_identifier(s string) string {
	// A local, because -autofree does not free a call result in an
	// interpolation.
	escaped := s.replace('"', '""')
	return '"${escaped}"'
}

// delimit_identifiers is the names, each delimited (see delimit_identifier)
// and separated by commas. Use it instead of a map() and join(), because
// -autofree does not free the array of a map() that is a receiver. It is
// manualfree, so it frees the parts.
@[manualfree]
fn delimit_identifiers(names []string) string {
	mut parts := []string{cap: names.len}
	for i in 0 .. names.len {
		parts << delimit_identifier(names[i])
	}
	s := parts.join(', ')
	$if autofree {
		unsafe { parts.free() }
	}

	return s
}

// requote_identifier quotes the name only if it must, so that the parser reads
// the result as the same name.
fn requote_identifier(s string) string {
	// vsql does not parse the names of subqueries (such as $1), so it does not
	// quote them.
	if s.starts_with('$') || (upper_case_identifier(s) == s && is_regular_identifier(s)) {
		return s
	}

	return delimit_identifier(s)
}

// without_catalog_qualifiers returns a statement with the catalog name removed
// from each column reference, which is the only name that has four parts. The
// catalog of a stored definition is always the file (see
// Compiler.stored_definition), but you can load a dump into a file with any
// name.
fn without_catalog_qualifiers(stmt string) !string {
	return without_qualifiers(stmt, fn (parts []string) int {
		return if parts.len == 4 { 1 } else { 0 }
	})
}

// without_qualifiers returns a statement without the first parts of some of
// its names (identifier chains, such as S.T.X). qualifiers returns the number
// of parts to remove from a name, from the parts as vsql stores them (see
// name_part). It changes the text and not the statement, because vsql keeps a
// default or generation expression as it was written. Thus, a name can be in
// lower or upper case, and can have spaces or comments around its periods.
// Also, a comment or a string that must not change can contain a name. The
// tokens find these.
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

// name_part returns a token that is a part of a name, as vsql stores the name.
// A regular identifier or a non-reserved word is upper case, and a delimited
// identifier is without its quotes. It returns none if the token cannot be a
// name.
fn name_part(text string, t Token) ?string {
	match t.token {
		token_literal_identifier {
			identifier := t.identifier(text)
			if identifier.starts_with('"') {
				return identifier#[1..-1].replace('""', '"')
			}

			return upper_case_identifier(identifier)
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

// is_regular_identifier is true if the lexer reads s as a name without quotes.
// s must contain only identifier characters. It must not be a token other than
// a non-reserved word (see non_reserved_word_names), E or LIMIT (see
// word_token).
fn is_regular_identifier(s string) bool {
	for i, c in s.runes() {
		if !is_identifier_char(c, i > 0) {
			return false
		}
	}

	upper := upper_case_identifier(s)
	if upper == 'E' || upper == 'LIMIT' {
		return true
	}
	tok_number := token_numbers[upper] or { return true }

	// Only a non-reserved word can be a regular identifier.
	return tok_number >= token_a && tok_number <= token_zone
}

// token_numbers is the token of each name in token_labels. Thus, vsql can find
// the token of a name without a search of all of the names.
const token_numbers = new_token_numbers()

fn new_token_numbers() map[string]int {
	mut tokens := map[string]int{}
	for tok_pos, tok_name in token_labels {
		tokens[tok_name] = tok_pos
	}

	return tokens
}

fn (e Identifier) compile(mut c Compiler) !BoundExpr {
	check_qualified_parameter(mut c, e)

	// A name in an ORDER BY is the column of the result with that name, if
	// there is one. This is also true if a table has a column with that name.
	// The select list already permits that column, so the rules for a column in
	// a sort key (DISTINCT and grouping) do not apply. It is not in the scope
	// of the argument of an aggregate function, or of a subquery (a subquery
	// has its own Compiler).
	//
	// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 9.a.i and 9.c
	if e.entity_name == '' && e.custom_id == '' && !c.in_aggregate {
		if exprs := c.result_columns[e.sub_entity_name] {
			if exprs.len > 1 {
				return sqlstate_42702(e.sub_entity_name)
			}

			// In push_down_order, the select list item has the restrictions
			// of the sort key.
			mut select_list := Compiler{
				conn:   c.conn
				params: c.params
				tables: c.tables
				clause: if c.only_result_columns { c.clause } else { .unrestricted }
			}
			result := exprs[0].compile(mut select_list)!
			if select_list.uses_next_value {
				c.next_value_sort_keys << exprs[0]
			}

			return result
		}
	}
	if c.only_result_columns {
		return sqlstate_42703(Identifier{}, e.str())
	}

	// The column must exist before vsql compares it with the grouping columns.
	// If not, vsql would report an unknown column as a column that is not
	// grouped.
	aggregated_columns := c.aggregated_columns.len
	outer_references := c.outer_references
	compiled := e.compile_column(mut c)!
	is_outer_reference := c.outer_references > outer_references
	c.flag_column_reference(e)
	if c.conn.recursive_queries.len > 0 && e.custom_id == '' {
		for _, table in c.tables {
			if e.is_column_of_table(c.conn, table) {
				// A local, because -autofree does not free a call result in
				// parentheses that is a receiver.
				column := table.column(e.sub_entity_name) or { Column{} }
				if column.recursive {
					c.recursive_refs++
				}
			}
		}
	}
	c.record_column_usage(e)

	// A sort key of a grouped query needs F868 if it references a column that
	// is not a column of the result (a column that is not in the select list).
	// This is also true for a reference in an aggregate function.
	//
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Conformance Rules, 25
	if c.clause == .order_by && e.custom_id == '' && c.grouping_columns != none {
		c.conn.flag('F868')
	}

	// A column of this query, not an outer reference (compile_outer adds an
	// outer reference).
	if c.in_aggregate && e.custom_id == '' && c.aggregated_columns.len == aggregated_columns {
		c.aggregated_columns << AggregatedColumn{
			scope: -1
			name:  e.str()
		}
	}

	// A group-invariant column reference must be a grouping column, because
	// vsql does not support functional dependencies (Feature T301). An outer
	// reference is not a column of this query, so it has one value for each
	// evaluation of this query. compile_outer compared it with the grouping
	// columns of its own query.
	//
	// ISO/IEC 9075-2:2023, 6.7, <column reference>, Conformance Rules, 2
	// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 15
	//
	// A column of a derived table with a duplicated name (see
	// add_correlation_plan) is still a column reference, from "SELECT *".
	is_column_reference := e.custom_id == '' || e.is_position_key()
	if grouping_columns := c.grouping_columns {
		if is_column_reference && !c.in_aggregate && !c.in_unevaluated_argument
			&& !is_outer_reference && !e.is_grouping_column(grouping_columns) {
			return sqlstate_42803(e.column_str())
		}

		// A reference (also in an aggregate function) in the select list or
		// HAVING to a grouping column that is a character string or a
		// datetime with a time zone. Without functional dependencies (T301), a
		// grouping column is the only column that is functionally dependent on
		// the grouping columns. ORDER BY is not included.
		//
		// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.ac
		if is_column_reference && c.clause != .order_by && is_nondeterministic_type(compiled.typ)
			&& e.is_grouping_column(grouping_columns) {
			c.conn.check_deterministic('GROUP BY of ${compiled.typ}')!
		}
	}

	if c.has_distinct_columns && is_column_reference && !e.is_grouping_column(c.distinct_columns) {
		return sqlstate_42p10(e.column_str())
	}

	// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 17.d
	if c.check_column != '' && e.custom_id == '' && e.sub_entity_name != c.check_column {
		return sqlstate_42601('CHECK on column ${c.check_column} cannot use column ${e.sub_entity_name}')
	}
	if c.clause.restriction() != '' && e.custom_id == '' {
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
// name as a different column of the table. vsql reads this column with a key
// for its position (see add_correlation_plan).
fn (e Identifier) is_position_key() bool {
	return e.custom_id != '' && e.entity_name != '' && e.sub_entity_name != ''
}

// column_str returns the name of a column reference for a message. For a
// position key, it is the table and column name, not the key.
fn (e Identifier) column_str() string {
	// A local, because -autofree does not free a struct literal that is a
	// receiver.
	name := Identifier{
		...e
		custom_id: ''
	}
	return name.str()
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

fn (e Identifier) compile_column(mut c Compiler) !BoundExpr {
	// vsql can find the column of an identifier in many ways.
	//
	// vsql makes the id only one time, not for each row.
	id := e.id()

	// 1. custom_id is a workaround that wraps aggregate functions. A future
	// change should remove it.
	if e.custom_id != '' {
		return column_ref(id, e, e.custom_typ)
	}

	// A column of a query that contains this subquery (an outer reference),
	// unless it is a column of this query.
	if i := c.outer_scope(e) {
		if e.is_ambiguous_in(c.conn, c.conn.subquery_scopes[i].tables) {
			return sqlstate_42702(e.sub_entity_name)
		}
		return e.compile_outer(mut c, i)
	}

	// A column must be in one of the tables in the FROM clause.
	if c.tables.len > 0 && c.context.entity_name == ''
		&& !e.is_column_of(c.conn, c.tables, c.context) {
		// Locals, because -autofree does not free a call result that is an
		// argument or a receiver.
		resolved := c.conn.resolve_identifier(e)
		text := resolved.str()
		table := e.qualifying_table(c)
		return sqlstate_42703_reference(text, table, e.sub_entity_name)
	}

	if e.is_ambiguous_in(c.conn, c.tables) {
		return sqlstate_42702(e.sub_entity_name)
	}

	// 2. A qualified field in a subquery table.
	if table := c.tables[e.entity_name] {
		column := table.column(e.sub_entity_name) or { Column{} }
		if column.name.sub_entity_name == e.sub_entity_name {
			return column_ref(id, e, column.typ)
		}
	}

	// 3. Use the context, which is the table of an UPDATE. Only that table is
	// in scope, so a column that is qualified with a different table is not a
	// column of it.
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

		// The table of a CHECK constraint does not exist yet when vsql checks
		// the CREATE TABLE (see CheckConstraintDefinition.compile). The key is
		// a local, because -autofree does not free a call result that is a map
		// index.
		qualifier_id := qualifier.id()
		if table := c.tables[qualifier_id] {
			if column := table.find_column(e.sub_entity_name) {
				column_id := column.name.id()
				return column_ref(column_id, column.name, column.typ)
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
	// vsql finds the table by its name, and does not look at each table. When
	// vsql gets the Table of a virtual table, it copies all of the columns.
	// A local, because -autofree does not free a struct literal that
	// is a receiver.
	table_id_literal := Identifier{
		schema_name: ident.schema_name
		entity_name: ident.entity_name
	}
	table_id := table_id_literal.storage_id()
	// A view is a table only in the FROM clause (see create_view_plan), and
	// its columns do not have the catalog in their names.
	if catalog.storage.is_view(table_id)! {
		// A local, because -autofree does not free a struct literal that
		// is a receiver.
		view_id_literal := Identifier{
			schema_name: ident.schema_name
			entity_name: ident.entity_name
		}
		view_id := view_id_literal.id()
		if table := c.tables[view_id] {
			if column := table.find_column(ident.sub_entity_name) {
				column_id := column.name.id()
				return column_ref(column_id, column.name, column.typ)
			}
		}
	}

	mut found := ?Table(none)
	if table := catalog.storage.find_table(table_id) {
		found = table
	} else if virtual_table := catalog.virtual_tables[table_id] {
		found = virtual_table.table()
	}
	if table := found {
		column := table.column(ident.sub_entity_name) or {
			drop_error(err)
			Column{}
		}
		if column.name.sub_entity_name == ident.sub_entity_name {
			ident_id := ident.id()
			return column_ref(ident_id, ident, column.typ)
		}
	}

	// An unqualified column name must only be in one of the tables.
	//
	// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 9.c
	if e.entity_name == '' {
		mut tables_with_column := map[string]bool{}
		for _, table in c.tables {
			if table.has_column(e.sub_entity_name) {
				tables_with_column[table.name.id()] = true
			}
		}
		if tables_with_column.len > 1 {
			return sqlstate_42702(e.sub_entity_name)
		}
	}

	// 4. An unqualified column of a table in c.tables.
	ident = c.conn.resolve_identifier(e)
	for _, table in c.tables {
		column := table.column(e.sub_entity_name) or {
			drop_error(err)
			Column{}
		}
		if e.entity_name == '' && column.name.sub_entity_name == e.sub_entity_name {
			// With -autofree, V frees column at the end of the loop. There is no
			// small example of this problem yet.
			ident = column.name.clone()

			ident_id := ident.id()
			return column_ref(ident_id, ident, column.typ)
		}
	}

	// A local, because -autofree does not free a call result that is an argument.
	text := ident.str()
	return sqlstate_42703_reference(text, Identifier{}, ident.sub_entity_name)
}

// qualifying_table is the table in the FROM clause that a qualified column
// reference is qualified with, or empty if there is not one.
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
			if table := catalog.storage.find_table(table_name.storage_id()) {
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
	if !table.has_column(e.sub_entity_name) {
		return false
	}

	if e.entity_name == '' {
		return true
	}

	// vsql knows a derived table, or a table with a correlation name, only by
	// that name.
	if table.name.schema_name == '' {
		// A local, because -autofree does not free a call result that is an
		// operand of ==.
		table_id := table.name.id()
		return e.schema_name == '' && e.catalog_name == '' && table_id == e.entity_name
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
// conn.subquery_scopes[i], which contains the subquery that vsql compiles now.
// Its value is the value of the column in the row of that query for which
// vsql evaluates the subquery.
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 8
fn (e Identifier) compile_outer(mut c Compiler, i int) !BoundExpr {
	// The scope is a reference, because a copy frees its aggregates (see
	// SubqueryScope.free). vsql uses it only before it moves the scopes.
	scope := &c.conn.subquery_scopes[i]
	c.outer_references++
	c.outer_columns << e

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
	} else if ungrouped && !c.in_unevaluated_argument {
		return sqlstate_42803(e.str())
	}

	// vsql compiles it as in that query, which can see only the queries that
	// contain it.
	mut outer := Compiler{
		conn:    c.conn
		params:  c.params
		tables:  scope.tables
		context: scope.context
	}
	// While vsql compiles that query, it moves the scopes of the queries in it
	// aside. Then it puts them back (see push_subquery_scope).
	inner := c.conn.subquery_scopes.len - i
	moved := unsafe { malloc(inner * int(sizeof(SubqueryScope))) }
	unsafe {
		vmemcpy(moved, &c.conn.subquery_scopes[i], inner * int(sizeof(SubqueryScope)))
	}
	c.conn.cut_subquery_scopes(i)
	compiled := e.compile_column(mut outer) or {
		c.conn.restore_subquery_scopes(i, moved, inner)
		return err
	}
	c.conn.restore_subquery_scopes(i, moved, inner)
	// A local, because -autofree does not free a call result that is an
	// argument.
	name := e.str()
	c.conn.add_outer_key(i, name, compiled)

	return BoundExpr{
		eval_fn:      eval_outer_reference
		op:           'OUTER ${i}'
		args:         [compiled]
		data:         OuterReference{i}
		typ:          compiled.typ
		contains_agg: false
	}
}

// OuterReference is the BoundData of an outer reference (see compile_outer).
// scope is the subquery scope of its query. Its only operand is the column
// reference in that query.
struct OuterReference {
	scope int
}

fn eval_outer_reference(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	scope := (e.data as OuterReference).scope
	return e.args[0].eval(mut conn, conn.subquery_scopes[scope].row, params)!
}

// A ColumnRef is the BoundData of a column reference. id is the name of the
// column in the row (see RowData), and name is the name that an error shows.
struct ColumnRef {
	id   string
	name Identifier
mut:
	// slot is where vsql found id in the keys of the last row. The rows of a
	// step have the same keys (see RowData). Thus, vsql usually finds the
	// column there, and does not compare it with the other keys.
	slot int
}

// column_ref returns the expression of a column reference (see ColumnRef).
fn column_ref(id string, name Identifier, typ Type) BoundExpr {
	return BoundExpr{
		eval_fn:      eval_column_ref
		op:           'COLUMN ${id}'
		data:         ColumnRef{
			id:   id
			name: name
		}
		typ:          typ
		contains_agg: false
	}
}

fn eval_column_ref(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	mut ref := unsafe { &(e.data as ColumnRef) }
	keys := data.data.keys
	if ref.slot < keys.names.len && keys.names[ref.slot] == ref.id {
		return data.data.values[ref.slot]
	}

	i := data.data.index(ref.id)
	if i < 0 {
		// A local, because -autofree does not free a call result that is an
		// argument.
		text := ref.name.str()
		return sqlstate_42703_reference(text, Identifier{}, ref.name.sub_entity_name)
	}
	ref.slot = i
	return data.data.values[i]
}

// restore_subquery_scopes puts back the scopes that Identifier.compile_outer
// moved aside, on top of the first len. moved is from malloc, not C.malloc, so
// that a garbage collector sees the scopes in it.
fn (mut conn Connection) restore_subquery_scopes(len int, moved voidptr, inner int) {
	conn.cut_subquery_scopes(len)
	unsafe {
		conn.subquery_scopes.push_many(moved, inner)
		free(moved)
	}
}

// take_subquery_scopes moves the scopes out of the connection, which then has
// none (see put_subquery_scopes). An assignment would copy them, and
// -autofree would not free the scopes that the assignment replaces.
fn (mut conn Connection) take_subquery_scopes() []SubqueryScope {
	mut moved := []SubqueryScope{}
	unsafe {
		vmemcpy(&moved, &conn.subquery_scopes, int(sizeof([]SubqueryScope)))
		// A copy of the bytes of an empty array, and not an assignment,
		// because -autofree frees the scopes that an assignment replaces
		// (they are in moved now).
		empty := []SubqueryScope{}
		vmemcpy(&conn.subquery_scopes, &empty, int(sizeof([]SubqueryScope)))
	}
	return moved
}

// put_subquery_scopes moves scopes (from take_subquery_scopes) back into the
// connection, and leaves scopes empty. The connection has no scopes before.
fn (mut conn Connection) put_subquery_scopes(mut scopes []SubqueryScope) {
	unsafe {
		$if autofree {
			conn.subquery_scopes.free()
		}
		vmemcpy(&conn.subquery_scopes, &scopes, int(sizeof([]SubqueryScope)))
		// Not an assignment (see take_subquery_scopes).
		empty := []SubqueryScope{}
		vmemcpy(&scopes, &empty, int(sizeof([]SubqueryScope)))
	}
}

// cut_subquery_scopes removes the scopes from len, but does not free them,
// because the caller moved them aside (see restore_subquery_scopes). With
// -autofree, trim frees the scopes that it removes (see SubqueryScope.free).
fn (mut conn Connection) cut_subquery_scopes(len int) {
	unsafe {
		conn.subquery_scopes.len = len
	}
}

// id returns the internal canonical name, which vsql uses in memory. str
// returns the form that people read.
//
// The result is always a new string (also a custom id), so that each caller
// can free it.
fn (e Identifier) id() string {
	if e.custom_id != '' {
		return own_string(e.custom_id)
	}

	return join_name_parts(e.catalog_name, e.schema_name, e.entity_name, e.sub_entity_name)
}

// join_name_parts puts a '.' between the parts that are not empty. It is one
// interpolation, and not one join at a time. -autofree does not free the old
// string of a variable that gets a new value
// (https://github.com/vlang/v/issues/33541). Its string is not made in a
// buffer, because then callers do not free it
// (https://github.com/vlang/v/issues/33869).
fn join_name_parts(catalog string, schema string, entity string, sub_entity string) string {
	after_catalog := if catalog != '' && (schema != '' || entity != '' || sub_entity != '') {
		'.'
	} else {
		''
	}
	after_schema := if schema != '' && (entity != '' || sub_entity != '') { '.' } else { '' }
	after_entity := if entity != '' && sub_entity != '' { '.' } else { '' }

	return '${catalog}${after_catalog}${schema}${after_schema}${entity}${after_entity}${sub_entity}'
}

// storage_id is the internal canonical name for disk storage, as opposed to
// str() which is the human readable form.
fn (e Identifier) storage_id() string {
	// Note: The catalog name is not included, because the connection registers
	// the catalog for the storage.
	//
	// Locals, because -autofree does not free a call result that is an
	// argument.
	schema := storage_id_part(e.schema_name)
	entity := storage_id_part(e.entity_name)
	sub_entity := storage_id_part(e.sub_entity_name)
	return join_name_parts('', schema, entity, sub_entity)
}

// storage_id_part returns a part of a storage_id. vsql quotes a name that
// contains a '.', because if not, "A.B".C and A."B.C" would be the same. vsql
// also quotes a name with a quote, so that it is not the same as a quoted
// name.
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
	// A copy, so that each result is new. -autofree does not free the result
	// of a function that can return a field of its receiver.
	if e.custom_id != '' {
		return e.custom_id.clone()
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
// identifier, with an optional schema, and catalog (F651), before it.
fn (mut p Parser) local_or_schema_qualified_name() !IdentifierChain {
	mut parts := []string{}
	parts << p.identifier_name()!
	for parts.len < 3 && p.accept(token_operator_period) {
		parts << p.identifier_name()!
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

// schema_name is a <schema name>, with an optional catalog (F651) before it.
fn (mut p Parser) schema_name() !Identifier {
	name := p.identifier_name()!
	if !p.accept(token_operator_period) {
		return new_schema_identifier(name)!
	}
	p.flag('F651')
	// The schema name is a local. -autofree does not free the left operand of
	// the concatenation when the right operand is a call that can fail.
	schema := p.identifier_name()!
	// A local, because -autofree does not free a concatenation that is an
	// argument of a call with "!".
	qualified := name + '.' + schema

	return new_schema_identifier(qualified)!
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
	return p.column_name_part()!
}

// column_name_part is the name of a <column name>. It is a copy from a local.
// -autofree does not free the other parts of an identifier that is the receiver
// of a field access.
fn (mut p Parser) column_name_part() !string {
	name := p.column_name()!
	return name.sub_entity_name.clone()
}

// clone returns a copy of the identifier that has its own strings (for
// -autofree).
pub fn (i Identifier) clone() Identifier {
	return Identifier{
		catalog_name:    i.catalog_name.clone()
		schema_name:     i.schema_name.clone()
		entity_name:     i.entity_name.clone()
		sub_entity_name: i.sub_entity_name.clone()
		custom_id:       i.custom_id.clone()
		custom_typ:      own_value(i.custom_typ)
	}
}

// The with_ functions are a copy of i with a different part. They are not a
// struct update ("...i"), because with -autofree the copy shares the other
// parts of i, and both free them.

fn (i Identifier) with_catalog_name(catalog_name string) Identifier {
	mut copy := i.clone()
	unsafe {
		copy.catalog_name = catalog_name.clone()
	}
	return copy
}

fn (i Identifier) with_schema_name(schema_name string) Identifier {
	mut copy := i.clone()
	unsafe {
		copy.schema_name = schema_name.clone()
	}
	return copy
}
