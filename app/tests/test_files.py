# More than one file: each has its own VSQL_APP and tabs, the tab bar has the tabs
# of all of them.

import re

from playwright.sync_api import expect

from conftest import count
from pages import AppPage


def test_each_file(page, db_file, make_file, start_app):
    other = make_file('other.vsql', 'CREATE TABLE people (id INT PRIMARY KEY);')
    ui = AppPage(page, start_app(db_file, other))
    assert count(other, 'SELECT COUNT(*) FROM vsql_app.tabs;') == 0

    # A table opened from a file is a tab of that file, and runs in it.
    ui.select_table('PEOPLE', 'other')
    expect(ui.catalog_tabs('other')).to_have_count(1)
    expect(ui.catalog_tabs('db')).to_have_count(0)
    ui.run('SELECT * FROM people')
    expect(ui.status).to_have_text(re.compile(r'^0 rows \('))
    assert count(other, 'SELECT COUNT(*) FROM vsql_app.tabs;') == 1
    assert count(db_file, 'SELECT COUNT(*) FROM vsql_app.tabs;') == 0

    # A new tab in the tab bar is in the same file, or the sidebar can add a tab
    # to a file. The ids of the tabs are the same in each file.
    ui.new_tab()
    expect(ui.catalog_tabs('other')).to_have_count(2)
    ui.new_catalog_tab('db')
    expect(ui.catalog_tabs('db')).to_have_count(1)
    expect(ui.tab_bar).to_have_count(3)
    assert ui.tab_id == 'db:1'
    ui.run('SELECT * FROM foo.bar')
    expect(ui.status).to_have_text(re.compile(r' rows? \('))

    # There's one active tab, which is kept when the app is opened again.
    ui.tab_bar.nth(1).locator('button').first.click()
    assert ui.tab_id == 'other:1'
    ui.open(ui.app)
    assert ui.tab_id == 'other:1'
    expect(ui.active_tab).to_have_count(1)

    # Each tab has the colored dot of its file, which is next to the file in the
    # sidebar.
    def color(dot):
        return dot.evaluate('e => getComputedStyle(e).backgroundColor')

    db_dot = color(ui.page.locator('details[data-folder="catalog:db"] > summary .dot'))
    other_dot = color(ui.page.locator('details[data-folder="catalog:other"] > summary .dot'))
    assert db_dot != other_dot
    assert color(ui.tab_bar.nth(0).locator('.dot')) == db_dot
    assert color(ui.tab_bar.nth(1).locator('.dot')) == other_dot
    assert color(ui.tab_bar.nth(2).locator('.dot')) == other_dot

    # Closing the tab of one file leaves the tab with the same id in the other.
    ui.page.request.post(ui.app.url, form={'tab': ui.tab_id, 'close': 'other:1'})
    assert count(other, 'SELECT COUNT(*) FROM vsql_app.tabs WHERE id = 1;') == 0
    assert count(db_file, 'SELECT COUNT(*) FROM vsql_app.tabs WHERE id = 1;') == 1


def test_attach_and_detach(ui, make_file):
    other = make_file('other.vsql', 'CREATE TABLE people (id INT PRIMARY KEY);')

    # Attach file in the menu of a file adds another file as a catalog, with
    # its own VSQL_APP. The first file cannot be detached.
    menu = ui.catalog_menu('db')
    expect(menu.get_by_role('button', name='Detach file')).to_have_count(0)
    menu.get_by_role('button', name='Attach file').click()
    expect(ui.attach_file).to_be_visible()
    expect(ui.attach_file.get_by_role('button', name='Attach file')).to_be_disabled()
    ui.attach_file.locator('.file-path input').fill(str(other))
    ui.attach_file.get_by_role('button', name='Attach file').click()
    expect(ui.folder('catalog:other')).to_have_count(1)
    ui.select_table('PEOPLE', 'other')
    expect(ui.catalog_tabs('other')).to_have_count(1)
    ui.run('SELECT * FROM people')
    expect(ui.status).to_have_text(re.compile(r'^0 rows \('))
    assert count(other, 'SELECT COUNT(*) FROM vsql_app.tabs;') == 1

    # A file with the same catalog name, or a file that does not exist, is not
    # attached.
    def attach(path):
        ui.catalog_menu('db').get_by_role('button', name='Attach file').click()
        ui.attach_file.locator('.file-path input').fill(str(path))
        ui.attach_file.get_by_role('button', name='Attach file').click()

    attach(other)
    expect(ui.error).to_contain_text('there is already a catalog named "other"')
    attach(other.parent / 'missing.vsql')
    expect(ui.error).to_contain_text('missing.vsql: no such file')

    # Detach file removes the file from the app, but the file keeps its tabs.
    # They come back when the file is attached again.
    ui.catalog_menu('other').get_by_role('button', name='Detach file').click()
    expect(ui.folder('catalog:other')).to_have_count(0)
    expect(ui.tab_bar).to_have_count(0)
    assert count(other, 'SELECT COUNT(*) FROM vsql_app.tabs;') == 1
    attach(other)
    expect(ui.catalog_tabs('other')).to_have_count(1)

    response = ui.page.request.post(ui.app.url, form={'tab': '', 'detach_file': 'db'})
    assert 'db: the first file cannot be detached' in response.text()
