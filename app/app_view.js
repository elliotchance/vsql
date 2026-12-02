// app_view.js is embedded in the page of "vsql app" for a VIEW tab (see
// view.v), after app_highlight.js. It builds the schema, view name, columns,
// query and CHECK OPTION from the payload, and the SQL from them as they
// change, which Create view (or Save view) runs. Changing a view drops it
// first, which runs in the same transaction.

{
	const root = document.querySelector('.create-view');
	const form = root.closest('form');
	const state = JSON.parse(root.dataset.payload);
	const schemaInput = root.querySelector('.table-schema input');
	const nameInput = root.querySelector('.table-name input');
	const columnsInput = root.querySelector('.view-columns input');
	const textarea = root.querySelector('.editor textarea');
	const pre = root.querySelector('.editor pre');
	const check = root.querySelector('.view-check select');
	const submit = root.querySelector('button.create');
	const run = root.querySelector('button.run-view');

	// The query is used as it is, without a semicolon at the end. WITH CHECK
	// OPTION is on its own line, in case the query ends with a -- comment.
	const query = () => state.query.trim().replace(/;+$/, '').trim();
	const viewName = () => toName(state.schema.trim()) + '.' + toName(state.name.trim());
	// CASCADED is the default, so WITH CASCADED CHECK OPTION is written as WITH
	// CHECK OPTION.
	const checkOption = () => state.check_option === '' ? ''
		: '\nWITH ' + (state.check_option === 'CASCADED' ? '' : state.check_option + ' ') + 'CHECK OPTION';
	function toSql() {
		const columns = state.columns.split(',').map(name => name.trim()).filter(name => name !== '');
		const create = 'CREATE VIEW ' + viewName() + (columns.length ? ' (' + columns.map(toName).join(', ') + ')' : '')
			+ ' AS\n' + query() + checkOption();
		return (state.original ? 'DROP VIEW ' + state.original + ';\n' : '') + create;
	}

	// save keeps the payload in VSQL_APP.TABS as it's changed (after a pause,
	// or when leaving the page), so the tab is the same when it's opened again.
	let saveTimer = null;
	const save = () => {
		clearTimeout(saveTimer);
		saveTimer = null;
		navigator.sendBeacon('/', new URLSearchParams({ tab: form.elements.namedItem('tab').value, payload: JSON.stringify(state) }));
	};
	window.addEventListener('pagehide', () => { if (saveTimer) save(); });

	// update shows the SQL, and sets what's posted. A view needs a schema, a
	// name and a query.
	function update() {
		const sql = toSql();
		root.querySelector('pre.create-sql').innerHTML = toHtml(sql);
		// A trailing newline needs a line after it to keep the same height.
		pre.innerHTML = toHtml(textarea.value) + '\n';
		pre.scrollTop = textarea.scrollTop;
		const payload = JSON.stringify(state);
		if (payload !== form.elements.namedItem('payload').value) {
			clearTimeout(saveTimer);
			saveTimer = setTimeout(save, 300);
		}
		form.elements.namedItem('payload').value = payload;
		form.elements.namedItem('view_sql').value = sql;
		form.elements.namedItem('view_name').value = viewName();
		// The tooltip of the select (and the hint under it) is what its choice
		// means.
		check.title = check.selectedOptions[0]?.title ?? '';
		root.querySelector('.check-hint').textContent = check.title;
		submit.disabled = state.schema.trim() === '' || state.name.trim() === '' || query() === '';
		run.disabled = state.schema.trim() === '' || query() === '';
	}

	for (const [input, field] of [[schemaInput, 'schema'], [nameInput, 'name'], [columnsInput, 'columns'], [textarea, 'query'], [check, 'check_option']]) {
		input.value = state[field];
		input.addEventListener('input', () => { state[field] = input.value; update(); });
	}
	textarea.addEventListener('scroll', () => { pre.scrollTop = textarea.scrollTop; });
	// Enter in a field doesn't submit the form (which would go to the first
	// tab), and Ctrl+Enter (or Cmd+Enter) runs it.
	root.addEventListener('keydown', e => {
		if (e.key !== 'Enter') return;
		if ((e.ctrlKey || e.metaKey) && !submit.disabled) { e.preventDefault(); submit.click(); }
		else if (e.target.matches('input')) e.preventDefault();
	});

	const discard = document.querySelector('dialog.discard');
	root.querySelector('button.cancel-create').addEventListener('click', () => discard.showModal());
	discard.querySelector('button.keep').addEventListener('click', () => discard.close());
	update();
}
