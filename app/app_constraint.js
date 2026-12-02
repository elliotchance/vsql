// app_constraint.js is embedded in the page of "vsql app" after app_index.js.
// Add constraint in the menu of a table opens a popup to add a CHECK, UNIQUE or
// FOREIGN KEY constraint to it, with the ALTER TABLE ... ADD that's run in the
// file of the catalog. The name is optional (vsql makes one when it's left
// out). The columns of a UNIQUE or FOREIGN KEY are in the order they're chosen,
// and so are the referenced columns of a FOREIGN KEY, which can be left out to
// reference the PRIMARY KEY. The tables that can be referenced are the tables
// of the same file (see data-tables of its section in the sidebar). NO ACTION
// is the default ON DELETE and ON UPDATE, so it's left out.

{
	const dialog = document.querySelector('dialog.add-constraint');
	const type = dialog.querySelector('.constraint-type select');
	const nameInput = dialog.querySelector('.constraint-name input');
	const check = dialog.querySelector('.constraint-check input');
	const columns = dialog.querySelector('.constraint-columns');
	const references = dialog.querySelector('.constraint-references select');
	const referenced = dialog.querySelector('.constraint-referenced');
	const onDelete = dialog.querySelector('.constraint-on-delete select');
	const onUpdate = dialog.querySelector('.constraint-on-update select');
	const create = dialog.querySelector('button.create');
	let table = '', tables = [];

	// A list of columns (a fieldset) remembers the rows in the order they're
	// checked, and numbers them.
	const fill = (fieldset, names) => {
		fieldset.chosen = [];
		fieldset.querySelector('ul').replaceChildren(...names.map(([name, sql]) => {
			const row = document.createElement('li');
			row.dataset.sql = sql;
			row.innerHTML = '<span class="position"></span><label><input type="checkbox"> <span class="name"></span></label>';
			row.querySelector('.name').textContent = name;
			return row;
		}));
	};
	const chosen = fieldset => {
		fieldset.chosen = fieldset.chosen.filter(row => row.querySelector('input').checked);
		[...fieldset.querySelectorAll('li')].forEach(row => {
			const position = fieldset.chosen.indexOf(row);
			row.querySelector('.position').textContent = position < 0 ? '' : position + 1;
		});
		return fieldset.chosen.map(row => row.dataset.sql);
	};

	const update = () => {
		const kind = type.value;
		const isForeignKey = kind === 'FOREIGN KEY';
		dialog.querySelector('.constraint-check').hidden = kind !== 'CHECK';
		columns.hidden = kind === 'CHECK';
		for (const field of [references.closest('label'), referenced, onDelete.closest('label'), onUpdate.closest('label')]) {
			field.hidden = !isForeignKey;
		}

		const keys = chosen(columns);
		const referencedKeys = chosen(referenced);
		let sql = 'ALTER TABLE ' + table + ' ADD ' + (nameInput.value.trim() === '' ? '' : 'CONSTRAINT ' + toName(nameInput.value.trim()) + ' ');
		let ready;
		if (kind === 'CHECK') {
			sql += 'CHECK (' + check.value.trim() + ')';
			ready = check.value.trim() !== '';
		} else {
			sql += kind + ' (' + keys.join(', ') + ')';
			ready = keys.length > 0;
		}
		if (isForeignKey) {
			sql += ' REFERENCES ' + references.value + (referencedKeys.length ? ' (' + referencedKeys.join(', ') + ')' : '');
			if (onDelete.value !== 'NO ACTION') sql += ' ON DELETE ' + onDelete.value;
			if (onUpdate.value !== 'NO ACTION') sql += ' ON UPDATE ' + onUpdate.value;
			ready = ready && references.value !== '';
		}
		dialog.querySelector('pre').innerHTML = toHtml(sql);
		dialog.querySelector('[name="create_constraint"]').value = sql;
		create.disabled = !ready;
	};

	for (const fieldset of [columns, referenced]) {
		fieldset.addEventListener('change', e => {
			if (e.target.checked) fieldset.chosen.push(e.target.closest('li'));
			update();
		});
	}
	// The referenced columns are of the table that's chosen.
	references.addEventListener('change', () => {
		fill(referenced, tables.find(t => t.table === references.value)?.columns || []);
		update();
	});
	type.addEventListener('change', update);
	for (const field of [nameInput, check]) field.addEventListener('input', update);
	for (const field of [onDelete, onUpdate]) field.addEventListener('change', update);

	document.querySelectorAll('button.add-constraint').forEach(button => button.addEventListener('click', () => {
		dialog.querySelector('[name="create_constraint_catalog"]').value = button.dataset.catalog;
		dialog.querySelector('.confirm-file').textContent = button.dataset.catalog;
		table = button.dataset.table;
		tables = JSON.parse(button.closest('details.section').dataset.tables);
		type.value = 'CHECK';
		nameInput.value = '';
		check.value = '';
		onDelete.value = 'NO ACTION';
		onUpdate.value = 'NO ACTION';
		fill(columns, JSON.parse(button.dataset.columns));
		references.replaceChildren(...tables.map(t => new Option(t.table, t.table, false, t.table === table)));
		fill(referenced, tables.find(t => t.table === references.value)?.columns || []);
		update();
		button.closest('details.menu').open = false;
		dialog.showModal();
		type.focus();
	}));
	dialog.querySelector('button.keep').addEventListener('click', () => dialog.close());
}
