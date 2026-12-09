module vsql

import os

// read_docs_file is the text of a file in docs/. The path is relative, like the
// other tests, because the tests run from the root of the repository. An error
// has the path of the file.
fn read_docs_file(name string) !string {
	path := 'docs/${name}'
	return os.read_file(path) or { error('${path}: ${err}') }
}

// docs_optimizations are the codes and descriptions in the tables of the docs
// of the query optimizations (docs/query-optimizations-q*.rst). A row of a
// table is a "* - ``QXXX-YY``" line, then a "- description" line, which can
// continue on more lines. The `` marks of the description are removed.
fn docs_optimizations() !map[string]string {
	mut docs := map[string]string{}
	for group in 1 .. 6 {
		lines := read_docs_file('query-optimizations-q${group}xx.rst')!.split_into_lines()
		for i, line in lines {
			if !line.starts_with('   * - ``Q') {
				continue
			}
			code := line.all_after('``').all_before('``')
			mut description := lines[i + 1].trim_space().trim_left('- ')
			for j := i + 2; j < lines.len && lines[j].starts_with('       '); j++ {
				description += ' ' + lines[j].trim_space()
			}
			docs[code] = description.replace('``', '')
		}
	}

	return docs
}

// Each code of query_optimizations must be in the table of its page of the
// docs, with the same description. Each code of the docs must be in
// query_optimizations. A code of the docs must also have its own rules (a
// "**QXXX-YY**:" paragraph) and an example in a test.
fn test_query_optimizations_docs() ! {
	docs := docs_optimizations()!
	mut codes := []string{}
	for optimization in query_optimizations {
		codes << optimization.code
		description := docs[optimization.code] or {
			assert false, '${optimization.code} is not in docs/query-optimizations-q*.rst'
			continue
		}
		assert description == optimization.description, optimization.code
	}
	for code, _ in docs {
		assert code in codes, '${code} of the docs is not in query_optimizations'
	}

	tests := os.read_file('tests/impl_query_optimizations_explain.sql') or {
		return error('tests/impl_query_optimizations_explain.sql: ${err}')
	}
	for code in codes {
		if !code.contains('-') {
			continue
		}
		page := read_docs_file('query-optimizations-${code[..2].to_lower()}xx.rst')!
		assert page.contains('**${code}**:'), '${code} has no rules'
		assert tests.contains(code), '${code} has no test in impl_query_optimizations_explain.sql'
	}

	// The codes must be in order, so that SHOW OPTIMIZATIONS is in the same
	// order as the docs.
	mut sorted := codes.clone()
	sorted.sort()
	assert codes == sorted
}
