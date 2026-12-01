// app_attach.js is embedded in the page of "vsql app". Attach file in the menu
// of the first file opens a popup to enter the path of the file, with the name
// of its catalog (see files.v).

{
	const dialog = document.querySelector('dialog.attach-file');
	const input = dialog.querySelector('.file-path input');
	const attach = dialog.querySelector('button.create');
	const update = () => {
		// Like catalog_name_from_path: the file name up to the first ".".
		const name = input.value.trim().split(/[\\/]/).pop().split('.')[0];
		dialog.querySelector('.attach-catalog').textContent = name === '' ? '' : 'It will be the catalog ' + name + '.';
		attach.disabled = input.value.trim() === '';
	};
	input.addEventListener('input', update);
	document.querySelectorAll('button.attach-file').forEach(button => button.addEventListener('click', () => {
		input.value = '';
		update();
		button.closest('details.menu').open = false;
		dialog.showModal();
		input.focus();
	}));
	dialog.querySelector('button.keep').addEventListener('click', () => dialog.close());
}
