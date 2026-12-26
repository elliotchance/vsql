// v022_set_extensions.v contains SET EXTENSIONS, which is not part of the
// standard. It enables an extension (see v021_show_extensions.v) on the
// connection:
//
//   SET EXTENSIONS ENABLE <value specification>
//
// The value is a character string, which is the name of the extension. The
// extension stays enabled until the connection closes. Thus, there is no
// DISABLE: a new connection is the way to have a connection without it.
module vsql

import time

struct SetExtensionsStatement {
	name ValueSpecification
}

// execute does not enable the extension. PreparedStmt.query_frame does it
// after the statement ends (see enable_pending_extension).
fn (stmt SetExtensionsStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()
	name := stmt.name.setting_string(mut conn, params, 'SET EXTENSIONS')!
	conn.extension_index(name)!
	conn.pending_extension = name

	return new_result_msg('SET EXTENSIONS 1', elapsed_parse, t.elapsed())
}

fn (stmt SetExtensionsStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SET EXTENSIONS')
}

// extension_index is the position in extensions of the extension with the name.
fn (conn &Connection) extension_index(name string) !int {
	for i, extension in conn.extensions {
		if extension.name == name {
			return i
		}
	}

	return sqlstate_22023('unknown extension: ${name}')
}

// enable_pending_extension enables the extension of the SET EXTENSIONS that
// just ended. It must be after the frame of the statement (see
// Connection.lifetime), because vsql releases the closures of the frame when
// the frame ends. The functions that the extension registers are closures that
// must stay for the life of the connection. When a different statement runs the
// SET EXTENSIONS, the extension waits until that statement ends.
fn (mut conn Connection) enable_pending_extension() ! {
	name := conn.pending_extension or { return }
	if conn.frame_active {
		return
	}
	conn.pending_extension = none
	conn.enable_extension(name)!
}

// enable_extension enables an extension of the connection (see add_extension),
// the same as SET EXTENSIONS ENABLE. It does nothing if the extension is enabled
// already. If the extension fails, the connection does not keep the functions
// and virtual tables that the extension registered before it failed.
pub fn (mut conn Connection) enable_extension(name string) ! {
	index := conn.extension_index(name)!
	if conn.extensions[index].is_enabled {
		return
	}

	// It is enabled while it runs. Thus, an extension that enables itself does
	// not run again.
	conn.extensions[index].is_enabled = true
	enable := conn.extensions[index].enable
	if enable == unsafe { nil } {
		return
	}

	funcs := conn.funcs.len
	external_functions := conn.external_functions.len
	mut tables := map[string][]string{}
	for catalog_name, catalog in conn.catalogs {
		tables[catalog_name] = catalog.virtual_tables.keys()
	}
	enable(mut conn, name) or {
		conn.extensions[index].is_enabled = false
		conn.funcs.trim(funcs)
		conn.external_functions.trim(external_functions)
		for catalog_name, mut catalog in conn.catalogs {
			for id in catalog.virtual_tables.keys() {
				if id !in tables[catalog_name] {
					catalog.virtual_tables.delete(id)
				}
			}
		}
		conn.plan_cache.epoch++

		return err
	}
}

// set_extensions_statement is SET EXTENSIONS, which is flagged with V022-01.
// EXTENSIONS, ENABLE and DISABLE are not key words.
fn (mut p Parser) set_extensions_statement() !Stmt {
	p.expect(token_set)!
	p.pos++
	p.flag(vsql_set_extensions)

	if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'DISABLE') {
		return sqlstate_0a000('SET EXTENSIONS DISABLE (open a new connection)')
	}
	if p.pos >= p.tokens.len || !p.tokens[p.pos].is_word(p.text, 'ENABLE') {
		return sqlstate_42601('SET EXTENSIONS must be followed by ENABLE')
	}
	p.pos++

	return Stmt(SetExtensionsStatement{
		name: p.value_specification()!
	})
}
