module vsql

// ISO/IEC 9075-2:2023, 13.2, <module name clause>
//
// This file contains the MODULE clause, which gives the name of an SQL-client
// module.

// module_name_clause reads MODULE and the optional <SQL-client module name>.
// vsql does not use the name, because the C functions have the names of the
// procedures. vsql does not support a <module character set specification>
// (NAMES ARE, Feature F461, "Named character sets").
fn (mut t ModuleTokens) module_name_clause() ! {
	t.expect('MODULE')!
	if tok := t.peek() {
		if tok.kind == .delimited || tok.text.to_upper() != 'LANGUAGE' {
			t.identifier('SQL-client module name')!
		}
	}
}
