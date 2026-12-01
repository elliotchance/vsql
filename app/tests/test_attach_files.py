# Attaching a file while the app is running (Attach file in the menu of the
# first file), and detaching it (Detach in the menu of another file).

import re

from playwright.sync_api import expect

from conftest import count
from pages import AppPage


def attach(ui, path):
    """attach enters a path in the popup of Attach file and attaches it."""
    ui.catalog_menu('db').get_by_role('button', name='Attach file').click()
    dialog = ui.page.locator('dialog.attach-file')
    expect(dialog).to_be_visible()
    dialog.locator('.file-path input').fill(str(path))
    dialog.get_by_role('button', name='Attach file').click()


def test_attach_file(ui, db_file, make_file):
    # Only the first file can attach a file.
    other = make_file('other.vsql', 'CREATE TABLE people (id INT PRIMARY KEY);')
    expect(ui.sections).to_have_count(1)
    expect(ui.page.locator('button[name="detach"]')).to_have_count(0)

    # The popup shows the name of the catalog, and can't be attached until
    # there's a path. Cancel doesn't attach it.
    ui.catalog_menu('db').get_by_role('button', name='Attach file').click()
    dialog = ui.page.locator('dialog.attach-file')
    expect(dialog.get_by_role('button', name='Attach file')).to_be_disabled()
    dialog.locator('.file-path input').fill(str(other))
    expect(dialog.locator('.attach-catalog')).to_have_text('It will be the catalog other.')
    dialog.get_by_role('button', name='Cancel').click()
    expect(dialog).not_to_be_visible()
    expect(ui.sections).to_have_count(1)

    # An attached file is in the sidebar with its own dot, and its VSQL_APP is
    # created. Its tables can be queried in its tabs, and with its catalog.
    attach(ui, other)
    expect(ui.sections).to_have_count(2)
    expect(ui.page.locator('details[data-folder="catalog:other"] > summary .dot')).to_have_count(1)
    expect(ui.page.locator('button.attach-file')).to_have_count(1)
    assert count(other, 'SELECT COUNT(*) FROM vsql_app.tabs;') == 0
    ui.select_table('PEOPLE', 'other')
    expect(ui.catalog_tabs('other')).to_have_count(1)
    expect(ui.status).to_have_text(re.compile(r'^0 rows \('))
    ui.new_catalog_tab('db')
    ui.run('SELECT * FROM "other".public.people')
    expect(ui.status).to_have_text(re.compile(r'^0 rows \('))

    # Detaching the file with the active tab makes the first tab active. Its
    # tabs are kept in the file, so they're back when it's attached again.
    ui.catalog_tabs('other').first.click()
    assert ui.tab_id == 'other:1'
    ui.catalog_menu('other').get_by_role('button', name='Detach').click()
    expect(ui.sections).to_have_count(1)
    assert ui.tab_id == 'db:1'
    expect(ui.active_tab).to_have_count(1)
    assert count(other, 'SELECT COUNT(*) FROM vsql_app.tabs;') == 1

    attach(ui, other)
    expect(ui.catalog_tabs('other')).to_have_count(1)
    expect(ui.active_tab).to_have_count(1)
    assert ui.tab_id == 'db:1'


def test_attach_not_kept(page, db_file, make_file, start_app):
    # A file attached in the app isn't open when it's started again.
    other = make_file('other.vsql', 'CREATE TABLE people (id INT PRIMARY KEY);')
    app = start_app(db_file)
    ui = AppPage(page, app)
    attach(ui, other)
    expect(ui.sections).to_have_count(2)
    app.stop()
    ui.open(start_app(db_file))
    expect(ui.sections).to_have_count(1)


def test_attach_new_file(ui, tmp_path):
    # A file that doesn't exist is created, like the files given to "vsql app".
    path = tmp_path / 'new' / 'fresh.vsql'
    path.parent.mkdir()
    attach(ui, path)
    expect(ui.sections).to_have_count(2)
    expect(ui.schema('fresh', 'PUBLIC')).to_have_count(1)
    assert path.exists()


def test_attach_errors(ui, db_file, make_file, tmp_path):
    # A catalog with the same name, the same file again, a folder that doesn't
    # exist and a file that isn't a database are errors, and nothing is
    # attached.
    other = make_file('db.other', 'CREATE TABLE t (x INT);')
    attach(ui, other)
    expect(ui.error).to_have_text(f'{other}: there is already a catalog named "db" (catalogs are named after their file, up to the first ".")')
    expect(ui.sections).to_have_count(1)

    other = make_file('other.vsql', 'CREATE TABLE t (x INT);')
    attach(ui, other)
    ui.reload()
    attach(ui, other)
    expect(ui.error).to_have_text(re.compile(r'there is already a catalog named "other"'))
    expect(ui.sections).to_have_count(2)

    missing = tmp_path / 'missing' / 'gone.vsql'
    attach(ui, missing)
    expect(ui.error).to_have_text(re.compile('^' + re.escape(f'{missing}: ')))
    expect(ui.sections).to_have_count(2)
    assert not missing.exists()

    text = tmp_path / 'notes.txt'
    text.write_text('hello')
    attach(ui, text)
    expect(ui.error).to_have_text(re.compile('^' + re.escape(f'{text}: ')))
    expect(ui.sections).to_have_count(2)

    attach(ui, ':memory:')
    expect(ui.error).to_have_text(':memory:: an in-memory database is not supported, use a file')


def test_attach_same_file(ui, db_file, tmp_path):
    # The same file can't be opened twice, even with another name.
    link = tmp_path / 'link.vsql'
    link.symlink_to(db_file)
    attach(ui, link)
    expect(ui.error).to_have_text(f'{link}: the file is already open as "db"')
    expect(ui.sections).to_have_count(1)


def test_detach_first_file(ui):
    # The first file can't be detached.
    response = ui.page.request.post(ui.app.url, form={'detach': 'db'})
    assert 'db: the first file can&#39;t be detached' in response.text()
    ui.reload()
    expect(ui.sections).to_have_count(1)
