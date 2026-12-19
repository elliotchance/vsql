module vsql

// ISO/IEC 9075-2:2023, 11.12, <alter column definition>
//
// This file contains ALTER COLUMN, which changes a column of a table.

// SET DEFAULT, DROP DEFAULT, SET NOT NULL, DROP NOT NULL, SET DATA TYPE, DROP
// IDENTITY, DROP EXPRESSION and the <alter identity column specification> are
// the only <alter column action>s that are supported.
type AlterColumnAction = AlterColumnDataTypeClause
	| AlterIdentityColumnSpecification
	| DropColumnDefaultClause
	| DropColumnGenerationExpressionClause
	| DropColumnNotNullClause
	| DropIdentityPropertyClause
	| SetColumnDefaultClause
	| SetColumnNotNullClause

struct AlterColumnDefinition {
	column_name Identifier
	action      AlterColumnAction
}

// execute changes the descriptor of the column, which must be a column of the
// table. Usually, only the definition of the table changes, and the rows keep
// their values. But if the data type or NOT NULL changes, vsql writes all of
// the rows again (and checks a new NOT NULL).
//
// ISO/IEC 9075-2:2023, 11.12, <alter column definition>, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 11.12, <alter column definition>, General Rules, 1
fn (d AlterColumnDefinition) execute(mut conn Connection, mut catalog CatalogConnection, table Table) ! {
	column := table.column(d.column_name.sub_entity_name)!

	// An identity column is not a generated column, so
	// DropColumnGenerationExpressionClause checks DROP EXPRESSION (Syntax
	// Rules, 8).
	//
	// ISO/IEC 9075-2:2023, 11.12, <alter column definition>, Syntax Rules, 6 and 7
	is_identity := column.identity != none
	if d.action !is DropColumnGenerationExpressionClause
		&& is_identity != (d.action is AlterIdentityColumnSpecification
			|| d.action is DropIdentityPropertyClause) {
		// A local, because -autofree does not free an "if" expression that is
		// an argument.
		msg := if is_identity {
			'cannot change the ${match d.action {
				AlterColumnDataTypeClause { 'data type' }
				DropColumnNotNullClause, SetColumnNotNullClause { 'NOT NULL' }
				else { 'default' }
			}} of identity column ${column.name.sub_entity_name}'
		} else {
			'column ${column.name.sub_entity_name} is not an identity column'
		}
		return sqlstate_42601(msg)
	}

	// ISO/IEC 9075-2:2023, 11.12, <alter column definition>, Syntax Rules, 9
	if column.generated != none && d.action is SetColumnDefaultClause {
		return sqlstate_42601('cannot set the default of generated column ${column.name.sub_entity_name}')
	}

	// Not an option, because -autofree does not free the value of an option
	// local.
	mut sequence := Sequence{}
	mut has_sequence := false
	new_column := match d.action {
		AlterColumnDataTypeClause {
			d.action.execute(mut conn, table, column)!
		}
		AlterIdentityColumnSpecification {
			// sequence is a mut argument, because -autofree does not free the
			// values of a multiple return.
			has_sequence = true
			d.action.execute(mut conn, table, column, mut sequence)!
		}
		DropColumnDefaultClause {
			d.action.execute(column)!
		}
		DropColumnGenerationExpressionClause {
			d.action.execute(column)!
		}
		DropColumnNotNullClause {
			d.action.execute(table, column)!
		}
		DropIdentityPropertyClause {
			d.action.execute(column)
		}
		SetColumnDefaultClause {
			mut boxes := catalog.storage.table_definition_boxes()
			d.action.execute(mut conn, mut boxes, column)!
		}
		SetColumnNotNullClause {
			d.action.execute(column)
		}
	}

	mut columns := []Column{cap: table.columns.len}
	for i in 0 .. table.columns.len {
		if table.columns[i].name.sub_entity_name == column.name.sub_entity_name {
			// A copy, because -autofree frees new_column too.
			columns << new_column.clone()
		} else {
			// A copy, because new_table owns its columns.
			columns << table.columns[i].clone()
		}
	}
	mut new_table := table.clone()
	// The assignment does not free the columns of the clone.
	$if autofree {
		unsafe { new_table.columns.free() }
	}
	new_table.columns = columns
	if new_column.not_null != column.not_null {
		// The constraint of a new NOT NULL gets a name, and a dropped one loses
		// its name.
		//
		// ISO/IEC 9075-2:2023, 11.15, <set column not null clause>, General Rules, 1.b, 1.c and 1.d
		// ISO/IEC 9075-2:2023, 11.16, <drop column not null clause>, General Rules, 1.b and 1.c
		new_table.not_null_names = table.not_null_names.clone()
		new_table.not_null_names.delete(column.name.sub_entity_name)
		new_table.name_constraints(catalog.storage.schema_constraint_names(table.name),
			catalog.storage.schema_index_names(table.name)!)!
	}
	if new_column.typ != column.typ || new_column.not_null != column.not_null {
		replace_table_definition(mut conn, mut catalog, table, new_table)!
	} else {
		catalog.storage.update_table(new_table)!
	}
	if has_sequence {
		catalog.storage.update_identity(table.id, sequence)!
	}

	// ISO/IEC 9075-2:2023, 11.21, <drop identity property clause>, General Rules, 3
	if d.action is DropIdentityPropertyClause {
		catalog.storage.delete_identity(table.id)!
	}
}

// alter_column_definition is an <alter column definition>, which is flagged
// with F387 (and its action with the feature of that action).
fn (mut p Parser) alter_column_definition() !AlterColumnDefinition {
	p.expect(token_alter)!
	p.accept(token_column)
	name := p.column_name()!
	p.flag('F387')

	// A local, because -autofree does not free the fields of a struct when a
	// later field fails.
	action := p.alter_column_action()!

	return AlterColumnDefinition{name, action}
}

// alter_column_action is an <alter column action>.
fn (mut p Parser) alter_column_action() !AlterColumnAction {
	if p.accept(token_drop) {
		token := p.peek()
		p.pos++
		match token {
			token_default {
				// ISO/IEC 9075-2:2023, 11.14, <drop column default clause>
				p.flag('F387')
				return AlterColumnAction(DropColumnDefaultClause{})
			}
			token_not {
				// ISO/IEC 9075-2:2023, 11.16, <drop column not null clause>
				p.expect(token_null)!
				p.flag('F383')
				return AlterColumnAction(DropColumnNotNullClause{})
			}
			token_identity {
				// ISO/IEC 9075-2:2023, 11.21, <drop identity property clause>
				p.flag('F384')
				return AlterColumnAction(DropIdentityPropertyClause{})
			}
			token_expression {
				// ISO/IEC 9075-2:2023, 11.22, <drop column generation expression clause>
				p.flag('F385')
				return AlterColumnAction(DropColumnGenerationExpressionClause{})
			}
			else {
				return unhandled()
			}
		}
	}

	if p.peek() == token_set {
		match p.peek_at(1) {
			token_default {
				// ISO/IEC 9075-2:2023, 11.13, <set column default clause>
				p.pos++
				clause := p.default_clause()!
				p.flag('F387')
				return AlterColumnAction(SetColumnDefaultClause{clause})
			}
			token_not {
				// ISO/IEC 9075-2:2023, 11.15, <set column not null clause>
				p.pos += 2
				p.expect(token_null)!
				p.flag('F383')
				return AlterColumnAction(SetColumnNotNullClause{})
			}
			token_data {
				// ISO/IEC 9075-2:2023, 11.19, <alter column data type clause>
				p.pos += 2
				p.expect(token_type)!
				typ := p.collated_data_type(true)!
				p.flag('F382')
				return AlterColumnAction(AlterColumnDataTypeClause{typ})
			}
			else {}
		}
	}

	return AlterColumnAction(p.alter_identity_column_specification()!)
}
