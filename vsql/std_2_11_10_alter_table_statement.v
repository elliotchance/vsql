module vsql

import time

// ISO/IEC 9075-2:2023, 11.10, <alter table statement>
//
// This file contains ALTER TABLE, which changes the definition of a table.

// ADD COLUMN, ALTER COLUMN, DROP COLUMN, ADD CONSTRAINT and DROP CONSTRAINT
// are the only <alter table action>s that are supported.
type AlterTableAction = AddColumnDefinition
	| AddTableConstraintDefinition
	| AlterColumnDefinition
	| DropColumnDefinition
	| DropTableConstraintDefinition

struct AlterTableStatement {
	table_name Identifier
	action     AlterTableAction
}

fn (stmt AlterTableStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// The table must exist, and be a base table (not a table of the
	// INFORMATION_SCHEMA).
	//
	// ISO/IEC 9075-2:2023, 11.10, <alter table statement>, Syntax Rules, 2 and 4
	table_name := conn.resolve_table_identifier(stmt.table_name, false)!
	mut catalog := conn.catalog_for(table_name)
	table := catalog.storage.table(table_name.storage_id())

	// ISO/IEC 9075-2:2023, 11.10, <alter table statement>, General Rules, 1 and 2
	match stmt.action {
		AddColumnDefinition { stmt.action.execute(mut conn, mut catalog, table, params)! }
		AddTableConstraintDefinition { stmt.action.execute(mut conn, mut catalog, table)! }
		AlterColumnDefinition { stmt.action.execute(mut conn, mut catalog, table)! }
		DropColumnDefinition { stmt.action.execute(mut conn, mut catalog, table)! }
		DropTableConstraintDefinition { stmt.action.execute(mut conn, mut catalog, table)! }
	}

	return new_result_msg('ALTER TABLE 1', elapsed_parse, t.elapsed())
}

fn (stmt AlterTableStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN ALTER TABLE')
}

// alter_table_statement is an <alter table statement>.
fn (mut p Parser) alter_table_statement() !Stmt {
	p.expect(token_alter)!
	p.expect(token_table)!
	table_name := p.table_name()!
	action := match p.peek() {
		token_add {
			p.pos++
			if p.peek() in [token_constraint, token_unique, token_primary, token_foreign, token_check] {
				// ISO/IEC 9075-2:2023, 11.24, <add table constraint definition>
				element := p.table_constraint_definition()!
				p.flag('F388')
				AlterTableAction(AddTableConstraintDefinition{element})
			} else {
				// ISO/IEC 9075-2:2023, 11.11, <add column definition>
				p.accept(token_column)
				AlterTableAction(AddColumnDefinition{p.column_definition()!})
			}
		}
		token_alter {
			AlterTableAction(p.alter_column_definition()!)
		}
		token_drop {
			p.pos++
			if p.accept(token_constraint) {
				// ISO/IEC 9075-2:2023, 11.26, <drop table constraint definition>
				name := p.constraint_name()!
				p.flag('F388')
				behavior := p.optional_drop_behavior() or {
					p.flag(vsql_drop_constraint_behavior)
					'RESTRICT'
				}
				AlterTableAction(DropTableConstraintDefinition{name, behavior})
			} else {
				// ISO/IEC 9075-2:2023, 11.23, <drop column definition>
				p.accept(token_column)
				name := p.column_name()!
				p.flag('F033')
				behavior := p.optional_drop_behavior() or {
					p.flag(vsql_drop_column_behavior)
					'RESTRICT'
				}
				AlterTableAction(DropColumnDefinition{name, behavior})
			}
		}
		else {
			return unhandled()
		}
	}

	return Stmt(AlterTableStatement{table_name, action})
}
