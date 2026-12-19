module vsql

import time

// ISO/IEC 9075-2:2023, 19.5, <set catalog statement>
//
// This file contains SET CATALOG, which sets the default catalog of the
// SQL-session for a <schema name> without a catalog.
//
// ISO/IEC 9075-1:2023, 4.4.9.1, Catalogs

struct SetCatalogStatement {
	catalog_name ValueSpecification
}

fn (stmt SetCatalogStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// This does not need to hold a write connection with the file.

	mut c := Compiler{
		conn:   conn
		params: params
	}

	// ISO/IEC 9075-2:2023, 19.5, <set catalog statement>, Syntax Rules, 1
	// ISO/IEC 9075-2:2023, 19.5, <set catalog statement>, General Rules, 1
	value := session_name_value(mut conn, mut c, stmt.catalog_name, 'SET CATALOG')!

	// ISO/IEC 9075-2:2023, 19.5, <set catalog statement>, General Rules, 2
	new_catalog := conn.catalog_named(value) or {
		return sqlstate_3d000(value) // catalog does not exist
	}

	// ISO/IEC 9075-2:2023, 19.5, <set catalog statement>, General Rules, 3
	conn.set_current_names(new_catalog, conn.current_schema)

	return new_result_msg('SET CATALOG 1', elapsed_parse, t.elapsed())
}

fn (stmt SetCatalogStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SET CATALOG')
}

// session_name_value is the value of a statement that sets a name for the
// SQL-session. It must be a character string, and the result does not have the
// spaces at the start and end. NULL is the empty string, which is not a
// name.
fn session_name_value(mut conn Connection, mut c Compiler, value ValueSpecification, statement string) !string {
	compiled_expr := value.compile(mut c)!
	// A local, because -autofree does not always free a map literal that
	// is an argument (as_table_elements leaked it).
	no_params := map[string]Value{}
	v := compiled_expr.eval(mut conn, Row{}, no_params)!
	if !v.typ.typ.is_string() {
		return sqlstate_42804('for ${statement}', 'character string', v.typ.str())
	}
	if v.is_null {
		return ''
	}

	// A local, because -autofree does not free a call result that is the
	// receiver of a call.
	s := v.string_value()
	return s.trim(' ')
}

// catalog_named is the catalog of a <catalog name>. The name of a catalog comes
// from a file path, so it is frequently not an identifier, such as ":memory:"
// or a lower case name. Thus a value that is exactly the name of a catalog is
// that catalog. If not, the value is an identifier.
fn (conn Connection) catalog_named(value string) ?string {
	if value in conn.catalogs {
		return value
	}

	name := normalize_identifier(value) or { return none }
	if name in conn.catalogs {
		return name
	}

	return none
}

// set_catalog_statement is a <set catalog statement>, which is flagged with
// F651 and F761.
fn (mut p Parser) set_catalog_statement() !Stmt {
	p.expect(token_set)!
	p.expect(token_catalog)!
	p.flag('F651')
	p.flag('F761')

	return Stmt(SetCatalogStatement{p.value_specification()!})
}
