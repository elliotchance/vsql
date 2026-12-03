// app_attach.js is embedded in the page of "vsql app". Attach file in the menu
// of a file opens a popup to enter the path of another file. The app attaches
// the file as a catalog (see App.attach_file).

{
	const dialog = document.querySelector('dialog.attach-file');
	const input = dialog.querySelector('.file-path input');
	const attach = dialog.querySelector('button.create');
	const update = () => {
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
