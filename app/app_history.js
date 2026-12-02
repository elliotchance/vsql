// app_history.js is embedded in the page of "vsql app" after app_highlight.js and
// the result. It highlights the queries in the history.
document.querySelectorAll('.history-list pre').forEach(sql => { sql.innerHTML = toHtml(sql.textContent); });

// The history tab and popup are searched as it's typed, in the SQL and its
// outcome, and the functions in their signature, category and descriptions.
// The entries are in parent (with its no match message), and only those that
// also match() are shown. onSearch is called with the entries that are shown,
// and those that have the text (whether or not they match()).
function searchable(search, { parent = search.parentElement, match = () => true, onSearch = () => {} } = {}) {
	const entries = [...parent.querySelectorAll('.history-list li, .function-list li')];
	search.addEventListener('input', () => {
		const text = search.value.trim().toLowerCase();
		const found = entries.filter(entry =>
			(entry.textContent + ' ' + (entry.querySelector('button')?.title ?? '')).toLowerCase().includes(text));
		const shown = entries.filter(entry => {
			entry.hidden = !found.includes(entry) || !match(entry);
			return !entry.hidden;
		});
		parent.querySelector('.history-no-match, .no-match').hidden = shown.length > 0;
		onSearch(shown, found);
	});
}
document.querySelectorAll('.history-search').forEach(search => searchable(search));

// The history is a popup of the queries run in the tab, the latest first.
// Choosing one puts it in the editor without running it.
const historyDialog = document.querySelector('dialog.history');
if (historyDialog) {
	// It opens with all of the queries, ready to search.
	document.querySelector('button.show-history').addEventListener('click', () => {
		const search = historyDialog.querySelector('.history-search');
		search.value = '';
		search.dispatchEvent(new Event('input'));
		historyDialog.showModal();
		search.focus();
	});
	historyDialog.querySelector('.close').addEventListener('click', () => historyDialog.close());
	historyDialog.querySelectorAll('li button').forEach(button => {
		const text = button.querySelector('pre').textContent;
		button.addEventListener('click', () => {
			textarea.value = text;
			textarea.dispatchEvent(new Event('input'));
			historyDialog.close();
			textarea.focus();
		});
	});
}

// The functions are a popup of the functions of the file, which are loaded
// when it's first opened. Each category (and All) has how many of its
// functions have the text of the search (each overload of a function is shown,
// but it's one function). Choosing one puts an
// empty call to it in the editor where the cursor is (replacing what's
// selected), with the cursor after its "(" to type the arguments (or after the
// name of a function that's part of the grammar).
const functionsDialog = document.querySelector('dialog.functions');
if (functionsDialog) {
	const functionCount = entries => new Set(entries.map(entry => entry.dataset.name)).size;
	const showCount = (shown, found) => {
		for (const option of functionsDialog.querySelectorAll('.function-category option')) {
			const inCategory = found.filter(entry => option.value === '' || entry.dataset.category === option.value);
			option.textContent = (option.value || 'All') + ' (' + functionCount(inCategory) + ')';
		}
	};
	let loaded = null;
	const load = () => loaded ??= fetch('/', {
		method: 'POST',
		body: new URLSearchParams({ functions: functionsDialog.dataset.catalog }),
	}).then(response => response.text()).then(html => {
		functionsDialog.querySelector('.loading').outerHTML = html;
		functionsDialog.querySelectorAll('.function-list pre').forEach(sql => { sql.innerHTML = toHtml(sql.textContent); });
		// The category (or All) is shown with the search.
		const search = functionsDialog.querySelector('.function-search');
		const category = functionsDialog.querySelector('.function-category');
		if (search) {
			searchable(search, {
				parent: functionsDialog,
				match: entry => category.value === '' || entry.dataset.category === category.value,
				onSearch: showCount,
			});
			category.addEventListener('change', () => search.dispatchEvent(new Event('input')));
		}
		const entries = [...functionsDialog.querySelectorAll('.function-list li')];
		showCount(entries, entries);
		functionsDialog.querySelectorAll('li button').forEach(button => {
			button.addEventListener('click', () => {
				const call = button.dataset.call;
				const start = textarea.selectionStart;
				textarea.setRangeText(call, start, textarea.selectionEnd, 'end');
				const paren = call.indexOf('(');
				if (paren >= 0) textarea.setSelectionRange(start + paren + 1, start + paren + 1);
				textarea.dispatchEvent(new Event('input'));
				functionsDialog.close();
				textarea.focus();
			});
		});
	});
	document.querySelector('button.show-functions').addEventListener('click', async () => {
		functionsDialog.showModal();
		await load();
		const search = functionsDialog.querySelector('.function-search');
		if (search) {
			functionsDialog.querySelector('.function-category').value = '';
			search.value = '';
			search.dispatchEvent(new Event('input'));
			search.focus();
		}
	});
	functionsDialog.querySelector('.close').addEventListener('click', () => functionsDialog.close());
}
