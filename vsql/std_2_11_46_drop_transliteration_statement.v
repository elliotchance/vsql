module vsql

import time

// ISO/IEC 9075-2:2023, 11.46, <drop transliteration statement>
//
// This file contains DROP TRANSLATION.

struct DropTransliterationStatement {
	name Identifier
}

fn (stmt DropTransliterationStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// ISO/IEC 9075-2:2023, 11.46, <drop transliteration statement>, Syntax Rules, 1 and 3
	name := conn.temporary_object(`U`, stmt.name) or {
		conn.resolve_schema_identifier(stmt.name)!
	}
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	translation := catalog.storage.translation(name)!
	drop_translation(mut catalog, translation)!

	return new_result_msg('DROP TRANSLATION 1', elapsed_parse, t.elapsed())
}

// drop_translation drops a translation that nothing uses. The SQL of a table, a
// domain, a view, an SQL function or a procedure can have the name of the
// translation. Another translation has the routine of the translation, not its
// name. There are no
// triggers or collations in the file. There are no privileges (#732), so there
// is no USAGE to revoke.
//
// ISO/IEC 9075-2:2023, 11.46, <drop transliteration statement>, Syntax Rules, 4, 4.b, 4.c, 4.e and 4.f
// ISO/IEC 9075-2:2023, 11.46, <drop transliteration statement>, General Rules, 1 and 2
fn drop_translation(mut catalog CatalogConnection, translation Translation) ! {
	name := Identifier{
		catalog_name: permanent_catalog_name(catalog.catalog_name)
		schema_name:  translation.name.schema_name
		entity_name:  translation.name.entity_name
	}
	for _, table in catalog.storage.tables {
		if references_translation(table.bytes().bytestr(), name) {
			return sqlstate_2bp01('translation ${name}: table ${table.name}')
		}
	}
	for _, domain in catalog.storage.domains {
		if references_translation(domain.bytes().bytestr(), name) {
			return sqlstate_2bp01('translation ${name}: domain ${domain.name}')
		}
	}
	for _, view in catalog.storage.all_views()! {
		if references_translation(view.query, name) {
			return sqlstate_2bp01('translation ${name}: view ${view.name}')
		}
	}
	for function in catalog.storage.all_sql_functions(catalog.catalog_name)! {
		if references_translation(function.bytes().bytestr(), name) {
			return sqlstate_2bp01('translation ${name}: function ${function.name}')
		}
	}
	for procedure in catalog.storage.all_sql_procedures(catalog.catalog_name)! {
		if references_translation(procedure.body, name) {
			return sqlstate_2bp01('translation ${name}: procedure ${procedure.name}')
		}
	}

	catalog.storage.delete_translation(translation)!
}

// name_part_text is a part of a name, as it is written: a delimited
// identifier has its quotes. A keyword can also be a name part.
fn name_part_text(text string, token Token) string {
	if token.token == token_literal_identifier {
		return token.identifier(text)
	}

	return token_labels[token.token] or { '' }
}

// references_translation is true if the SQL has the name of the translation
// after the USING of a TRANSLATE. The SQL is the definition of an object in
// the file, so it can be tokenized. opened has the depth of the parenthesis
// of each TRANSLATE that the SQL is in.
fn references_translation(text string, name Identifier) bool {
	tokens := tokenize(text) or { return false }
	mut depth := 0
	mut opened := []int{}
	for i, token in tokens {
		match token.token {
			token_operator_left_paren {
				depth++
				if i > 0 && tokens[i - 1].token == token_translate {
					opened << depth
				}
			}
			token_operator_right_paren {
				if opened.len > 0 && opened.last() == depth {
					opened.pop()
				}
				depth--
			}
			token_using {
				if opened.len == 0 || opened.last() != depth {
					continue
				}
				mut parts := []string{}
				mut j := i + 1
				for j < tokens.len && parts.len < 3 {
					parts << name_part_text(text, tokens[j])
					if j + 1 >= tokens.len || tokens[j + 1].token != token_operator_period {
						break
					}
					j += 2
				}
				found := new_table_identifier(parts.join('.')) or { continue }
				if found.schema_name == name.schema_name && found.entity_name == name.entity_name
					&& found.catalog_name in ['', name.catalog_name] {
					return true
				}
			}
			else {}
		}
	}

	return false
}

fn (stmt DropTransliterationStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP TRANSLATION')
}

// drop_transliteration_statement is a <drop transliteration statement>,
// which is flagged with F695.
//
// ISO/IEC 9075-2:2023, 11.46, <drop transliteration statement>, Conformance Rules, 1
fn (mut p Parser) drop_transliteration_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_translation)!

	return DropTransliterationStatement{
		name: p.transliteration_name(true)!
	}
}
