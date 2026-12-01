// app_vacuum.js is embedded in the page of "vsql app" for a VACUUM tab (see
// vacuum.v). It shows the options in the payload, and builds the VACUUM from
// them as they change, which Run opens in a new tab.

{
	const root = document.querySelector('.vacuum');
	const form = root.closest('form');
	const state = JSON.parse(root.dataset.payload);
	const schemas = JSON.parse(root.dataset.schemas);
	const submit = root.querySelector('button.create');
	const analyze = root.querySelector('.vacuum-analyze input');
	const ons = [...root.querySelectorAll('.vacuum-on input[type=radio]')];
	const schemaSelect = root.querySelector('select.vacuum-schema');
	const tableSelect = root.querySelector('select.vacuum-table');
	const tableOptions = [...root.querySelectorAll('.vacuum-table-options input')];
	const indexes = root.querySelector('.vacuum-indexes input');
	const largeObjects = root.querySelector('.vacuum-large-objects input');
	const modes = [...root.querySelectorAll('.vacuum-mode input')];
	const timeout = root.querySelector('.vacuum-timeout input');

	// The schemas, and the tables by schema. A schema or table that isn't there
	// any more (or wasn't chosen) is the first one.
	for (const schema of schemas) {
		schemaSelect.add(new Option(schema.name, schema.name));
		if (schema.tables.length === 0) continue;
		const group = document.createElement('optgroup');
		group.label = schema.name;
		for (const table of schema.tables) group.append(new Option(table, table));
		tableSelect.append(group);
	}
	const tables = schemas.flatMap(schema => schema.tables);
	if (!schemas.some(schema => schema.name === state.schema)) state.schema = schemas[0]?.name ?? '';
	if (!tables.includes(state.table)) state.table = tables[0] ?? '';
	if (state.on === 'SCHEMA' && state.schema === '' || state.on === 'TABLE' && state.table === '') state.on = 'CATALOG';

	// VACUUM ANALYZE only has TIMEOUT. COMPACT is the default, so it's left out.
	function toSql() {
		const object = state.on === 'SCHEMA' ? 'SCHEMA ' + state.schema
			: state.on === 'TABLE' ? 'TABLE ' + state.table : root.dataset.catalog;
		let sql = 'VACUUM' + (state.analyze ? ' ANALYZE' : '') + ' ON ' + object;
		if (state.on === 'TABLE' && !state.indexes) sql += ' WITHOUT INDEXES';
		if (state.on === 'TABLE' && !state.large_objects) sql += ' WITHOUT LARGE OBJECTS';
		if (!state.analyze && state.mode !== 'COMPACT') sql += ' ' + state.mode;
		if (state.timeout !== '') sql += ' TIMEOUT ' + state.timeout;
		return sql;
	}

	// save keeps the payload in VSQL_APP.TABS as it's changed (after a pause, or
	// when leaving the page), so the tab is the same when it's opened again.
	let saveTimer = null;
	const save = () => {
		clearTimeout(saveTimer);
		saveTimer = null;
		navigator.sendBeacon('/', new URLSearchParams({ tab: form.elements.namedItem('tab').value, payload: JSON.stringify(state) }));
	};
	window.addEventListener('pagehide', () => { if (saveTimer) save(); });

	// update shows the VACUUM, and sets what's posted. The options of a table
	// are only for a table. The modes aren't used by VACUUM ANALYZE, and FULL
	// can only be used for the whole file.
	function update() {
		if (state.mode === 'FULL' && state.on !== 'CATALOG') state.mode = 'COMPACT';
		for (const on of ons) on.checked = on.value === state.on;
		ons[1].disabled = schemas.length === 0;
		ons[2].disabled = tables.length === 0;
		schemaSelect.value = state.schema;
		tableSelect.value = state.table;
		for (const option of tableOptions) option.disabled = state.on !== 'TABLE';
		for (const mode of modes) {
			mode.checked = mode.value === state.mode;
			mode.disabled = state.analyze || (mode.value === 'FULL' && state.on !== 'CATALOG');
		}
		const sql = toSql();
		root.querySelector('pre.create-sql').innerHTML = toHtml(sql);
		form.elements.namedItem('vacuum_sql').value = sql;
		const payload = JSON.stringify(state);
		if (payload !== form.elements.namedItem('payload').value) {
			clearTimeout(saveTimer);
			saveTimer = setTimeout(save, 300);
		}
		form.elements.namedItem('payload').value = payload;
		submit.disabled = state.timeout !== '' && !/^[1-9][0-9]*$/.test(state.timeout);
	}

	analyze.checked = state.analyze;
	analyze.addEventListener('change', () => { state.analyze = analyze.checked; update(); });
	for (const on of ons) on.addEventListener('change', () => { if (on.checked) state.on = on.value; update(); });
	// Choosing a schema or table also makes it what the VACUUM is on.
	schemaSelect.addEventListener('change', () => { state.schema = schemaSelect.value; state.on = 'SCHEMA'; update(); });
	tableSelect.addEventListener('change', () => { state.table = tableSelect.value; state.on = 'TABLE'; update(); });
	indexes.checked = state.indexes;
	indexes.addEventListener('change', () => { state.indexes = indexes.checked; update(); });
	largeObjects.checked = state.large_objects;
	largeObjects.addEventListener('change', () => { state.large_objects = largeObjects.checked; update(); });
	for (const mode of modes) mode.addEventListener('change', () => { if (mode.checked) state.mode = mode.value; update(); });
	timeout.value = state.timeout;
	timeout.addEventListener('input', () => { state.timeout = timeout.value.trim(); update(); });
	update();
}
