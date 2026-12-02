module app

// docs_link is a small link (an info icon) to the docs about what. The link
// opens in a new tab. Each call has the full url, so that
// scripts/check-docs-links.vsh can make sure that its page and section exist.
fn docs_link(url string, what string) string {
	title := html_escape('${what} in the vsql docs')
	return '<a class="docs-link" href="${html_escape(url)}" target="_blank" rel="noopener" title="${title}" aria-label="${title}">&#9432;</a>'
}

// statement_docs_link is the docs link of a statement (such as a DROP) that
// the app shows before it runs it. It is empty if there is no link for it.
fn statement_docs_link(statement string) string {
	upper := statement.to_upper()
	if upper.starts_with('DROP TABLE ') {
		return docs_link('https://vsql.readthedocs.io/en/latest/drop-table.html', 'DROP TABLE')
	}
	if upper.starts_with('DROP SCHEMA ') {
		return docs_link('https://vsql.readthedocs.io/en/latest/drop-schema.html', 'DROP SCHEMA')
	}
	if upper.starts_with('DROP INDEX ') {
		return docs_link('https://vsql.readthedocs.io/en/latest/drop-index.html', 'DROP INDEX')
	}
	if upper.starts_with('DROP VIEW ') {
		return docs_link('https://vsql.readthedocs.io/en/latest/drop-view.html', 'DROP VIEW')
	}
	if upper.starts_with('DROP SEQUENCE ') {
		return docs_link('https://vsql.readthedocs.io/en/latest/drop-sequence.html', 'DROP SEQUENCE')
	}
	if upper.starts_with('ALTER TABLE ') {
		return docs_link('https://vsql.readthedocs.io/en/latest/alter-table.html', 'ALTER TABLE')
	}
	return ''
}
