// app_sequence.js is embedded in the page of "vsql app" for a SEQUENCE tab
// (see sequence.v), after app_highlight.js. It builds the schema, sequence name
// and options from the payload, and the CREATE SEQUENCE (or ALTER SEQUENCE)
// from them as they change, which Create sequence (or Save sequence) runs.

{
	const root = document.querySelector('.create-sequence');
	const form = root.closest('form');
	const state = JSON.parse(root.dataset.payload);
	const submit = root.querySelector('button.create');
	const isNew = state.original === '';

	// A value of an option is a whole number, so that it can't change the rest
	// of the SQL.
	const number = /^[+-]?\d+$/;
	const options = ['start_with', 'increment_by', 'min_value', 'max_value', 'restart_with'];
	const valid = () => options.every(field => state[field].trim() === '' || number.test(state[field].trim()));

	// A new sequence only has the options that are given. A sequence that's
	// changed only has the options that are different, or RESTART. An empty
	// MINVALUE or MAXVALUE is NO MINVALUE or NO MAXVALUE.
	function toSql() {
		const value = field => state[field].trim();
		const limit = (field, keyword) => value(field) === '' ? 'NO ' + keyword : keyword + ' ' + value(field);
		const parts = [];
		if (isNew) {
			parts.push('CREATE SEQUENCE ' + toName(state.schema.trim()) + '.' + toName(state.name.trim()));
			if (value('data_type') !== '') parts.push('AS ' + value('data_type'));
			if (value('start_with') !== '') parts.push('START WITH ' + value('start_with'));
			if (value('increment_by') !== '') parts.push('INCREMENT BY ' + value('increment_by'));
			if (value('min_value') !== '') parts.push('MINVALUE ' + value('min_value'));
			if (value('max_value') !== '') parts.push('MAXVALUE ' + value('max_value'));
			if (state.cycle) parts.push('CYCLE');
			return parts.join(' ');
		}
		if (state.restart === 'RESTART') parts.push('RESTART');
		if (state.restart === 'RESTART WITH') parts.push('RESTART WITH ' + value('restart_with'));
		if (value('increment_by') !== state.old_increment_by && value('increment_by') !== '') parts.push('INCREMENT BY ' + value('increment_by'));
		if (value('min_value') !== state.old_min_value) parts.push(limit('min_value', 'MINVALUE'));
		if (value('max_value') !== state.old_max_value) parts.push(limit('max_value', 'MAXVALUE'));
		if (state.cycle !== state.old_cycle) parts.push(state.cycle ? 'CYCLE' : 'NO CYCLE');
		return parts.length ? 'ALTER SEQUENCE ' + state.original + ' ' + parts.join(' ') : '';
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

	const restartWith = root.querySelector('[data-field="restart_with"]');

	// update shows the SQL, and sets what's posted. A new sequence needs a
	// schema and a name, a sequence that's changed needs a change, and RESTART
	// WITH needs a value.
	function update() {
		const sql = toSql();
		root.querySelector('pre.create-sql').innerHTML = toHtml(sql === '' ? '-- No changes' : sql);
		const payload = JSON.stringify(state);
		if (payload !== form.elements.namedItem('payload').value) {
			clearTimeout(saveTimer);
			saveTimer = setTimeout(save, 300);
		}
		form.elements.namedItem('payload').value = payload;
		form.elements.namedItem('sequence_sql').value = sql;
		if (restartWith) restartWith.disabled = state.restart !== 'RESTART WITH';
		submit.disabled = sql === '' || !valid()
			|| (isNew && (state.schema.trim() === '' || state.name.trim() === ''))
			|| (state.restart === 'RESTART WITH' && state.restart_with.trim() === '');
	}

	// The schema, name, data type and START WITH of a sequence can't be
	// changed.
	for (const input of root.querySelectorAll('[data-field]')) {
		const field = input.dataset.field;
		const checkbox = input.type === 'checkbox';
		if (checkbox) input.checked = state[field];
		else input.value = state[field];
		input.disabled = !isNew && ['schema', 'name', 'data_type', 'start_with'].includes(field);
		input.addEventListener(checkbox || input.tagName === 'SELECT' ? 'change' : 'input', () => {
			state[field] = checkbox ? input.checked : input.value;
			update();
		});
	}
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
