module vsql

// ISO/IEC 9075-2:2023, 14.15, <set clause list>
//
// This file contains the SET clause of an UPDATE.

type UpdateSource = AssignedRow | ContextuallyTypedValueSpecification | ValueExpression

// AssignedRow is the <assigned row> of a <multiple column assignment>: a <row
// value expression> or a <contextually typed row value expression>. Each
// element is the value of one column of the <set target list>, or a row
// subquery with one value for each of its columns.
struct AssignedRow {
	elements []ContextuallyTypedRowValueConstructorElement
}

// SetClause is a <set clause>: column_names are the <set target list> (one
// <object column> for a single assignment), and source is the <update source>.
struct SetClause {
	column_names []string
	source       UpdateSource
}

// is_default is true if the value for column i of the <set target list> is
// DEFAULT, which is the only value that a generated column can have.
fn (clause SetClause) is_default(i int) bool {
	match clause.source {
		ContextuallyTypedValueSpecification {
			return clause.source is DefaultSpecification
		}
		AssignedRow {
			if i >= clause.source.elements.len {
				return false
			}
			element := clause.source.elements[i]
			if element is ContextuallyTypedValueSpecification {
				return element is DefaultSpecification
			}

			return false
		}
		ValueExpression {
			return false
		}
	}
}

// compile compiles the source of a <set clause> for column_names, the columns
// of its target list (which are columns of table).
fn (clause SetClause) compile(mut c Compiler, table Table, column_names []string) ![]BoundExpr {
	mut columns := []Column{}
	for column_name in column_names {
		columns << table.column(column_name)!
	}

	return clause.source.compile_fields(mut c, columns, table)!
}

// set_column_context sets the context of the value of a <set clause> for a
// column: the type of an untyped NULL, its default, and its identity sequence.
//
// ISO/IEC 9075-2:2023, 15.14, Effect of replacing rows in base tables, General Rules, 7.a
fn set_column_context(mut c Compiler, column Column, table Table) {
	c.null_type = column.typ
	c.default_value = column.default_value
	c.identity = identity_of(table, column)
}

// compile_fields compiles the source of a <set clause> to one field for each
// column of its target list. columns are the columns of the target list, in
// order, and table is the table of the UPDATE (for the DEFAULT of a column).
//
// A row subquery has one field for each of its columns (see
// Subquery.compile_fields), so it must have the same degree as the target
// list.
//
// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 4
fn (e UpdateSource) compile_fields(mut c Compiler, columns []Column, table Table) ![]BoundExpr {
	mut fields := []BoundExpr{}
	match e {
		AssignedRow {
			// Only an <assigned row> that is just a row subquery (or a row)
			// has more than one value. An element of a row is a scalar
			// subquery, so it has one value.
			for element in e.elements {
				column := columns[fields.len] or {
					return sqlstate_42601('the row has more values than the ${columns.len} columns of the SET')
				}
				set_column_context(mut c, column, table)
				if e.elements.len == 1 && element is ValueExpression {
					row := match element {
						CommonValueExpression { RowValueConstructor(element) }
						BooleanValueExpression { RowValueConstructor(element) }
					}
					fields << row.compile_elements(mut c)!
				} else {
					fields << element.compile(mut c)!
				}
			}
		}
		ValueExpression {
			set_column_context(mut c, columns[0], table)
			fields << ValueExpression(e).compile(mut c)!
		}
		ContextuallyTypedValueSpecification {
			set_column_context(mut c, columns[0], table)
			fields << ContextuallyTypedValueSpecification(e).compile(mut c)!
		}
	}
	if fields.len != columns.len {
		return sqlstate_42601('the row has ${fields.len} ${pluralize(fields.len, 'value')} for the ${columns.len} columns of the SET')
	}
	for field in fields {
		check_no_aggregate(field.contains_agg, 'SET')!
	}

	return fields
}

// set_clause_list is a <set clause list>: <set clause>s separated by commas.
fn (mut p Parser) set_clause_list() ![]SetClause {
	mut clauses := []SetClause{}
	clauses << p.set_clause()!
	for p.accept(token_operator_comma) {
		clauses << p.set_clause()!
	}

	return clauses
}

// set_clause is a <set clause>: a column (an <object column>) or a list of
// columns (a <multiple column assignment>), and its <update source>.
fn (mut p Parser) set_clause() !SetClause {
	if p.peek() == token_operator_left_paren {
		return p.multiple_column_assignment()!
	}

	column_name := p.column_name()!.sub_entity_name
	p.expect(token_operator_equals)!

	return SetClause{[column_name], p.update_source()!}
}

// multiple_column_assignment is a <multiple column assignment>: a <set target
// list> and its <assigned row>.
fn (mut p Parser) multiple_column_assignment() !SetClause {
	p.flag('T641')
	p.expect(token_operator_left_paren)!
	mut columns := []string{}
	columns << p.column_name()!.sub_entity_name
	for p.accept(token_operator_comma) {
		columns << p.column_name()!.sub_entity_name
	}
	p.expect(token_operator_right_paren)!
	p.expect(token_operator_equals)!

	return SetClause{columns, UpdateSource(p.assigned_row()!)}
}

// assigned_row is an <assigned row>: a <row value expression> or a
// <contextually typed row value expression>. A row in parentheses can have
// NULL and DEFAULT, as in a row of VALUES.
fn (mut p Parser) assigned_row() !AssignedRow {
	if p.accept(token_row) {
		p.flag('T051')
		p.expect(token_operator_left_paren)!
		elements := p.contextually_typed_row_value_constructor_element_list()!
		p.expect(token_operator_right_paren)!
		return AssignedRow{elements}
	}

	if p.peek() == token_operator_left_paren {
		item := p.parenthesized(true)!
		if specification := item.specification {
			return AssignedRow{[ContextuallyTypedRowValueConstructorElement(specification)]}
		}
		if item.elements.len > 0 {
			return AssignedRow{item.elements}
		}
		primary := item.primary or { return unhandled() }
		return AssignedRow{[ContextuallyTypedRowValueConstructorElement(ValueExpression(CommonValueExpression(DatetimePrimary(primary))))]}
	}

	return AssignedRow{[ContextuallyTypedRowValueConstructorElement(ValueExpression(p.value_expression()!))]}
}

// update_source is an <update source>: a value_expression, NULL or DEFAULT.
fn (mut p Parser) update_source() !UpdateSource {
	if p.peek() in [token_null, token_default] {
		return UpdateSource(p.contextually_typed_value_specification())
	}

	return UpdateSource(p.value_expression()!)
}
