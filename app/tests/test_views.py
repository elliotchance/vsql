# Views in the sidebar, and the VIEW tab that creates or changes one: the
# CREATE VIEW is built from the schema, name, columns, query and CHECK OPTION.
# Changing a view drops it and creates it again, in one transaction.

import re
import time

from playwright.sync_api import expect

from conftest import cli
from test_export import assert_same
from pages import AppPage

views_sql = '''
CREATE TABLE people (id INT, name VARCHAR(20), age INT);
INSERT INTO people (id, name, age) VALUES (1, 'Ann', 30), (2, 'Bob', 17);
CREATE VIEW adults AS SELECT id, name FROM people WHERE age >= 18;
CREATE VIEW foo.names (who) AS SELECT name FROM public.people;
'''


def start(page, db_file, start_app):
    cli(db_file, views_sql)
    return AppPage(page, start_app(db_file))


def wait_for(check):
    """wait_for waits (up to 10 seconds) for check() to be true."""
    deadline = time.monotonic() + 10
    while not check():
        assert time.monotonic() < deadline
        time.sleep(0.1)


def views(db_file):
    """views are the view definitions (and CHECK OPTION) in the file."""
    return cli(db_file, "SELECT table_schema || '.' || table_name || ': ' || view_definition || ' ' || check_option FROM information_schema.views WHERE view_definition IS NOT NULL;")


def test_sidebar(page, db_file, start_app):
    # The views of a schema are after its tables, with the columns of their
    # result under them. A schema with only views has no "There are no tables."
    ui = start(page, db_file, start_app)
    expect(ui.schema('db', 'PUBLIC').locator('li.table, li.view').locator(':scope > details.fields > summary')).to_have_text([re.compile('PEOPLE$'), re.compile('my <t>$'), re.compile('ADULTS$')])
    expect(ui.schema('db', 'PUBLIC').locator(':scope > summary .count')).to_have_text('3')
    ui.sidebar_view('ADULTS').click()
    expect(ui.view_fields('ADULTS').locator('.field-name')).to_have_text([re.compile('ID INTEGER$'), re.compile('NAME CHARACTER VARYING\\(20\\)$')])
    expect(ui.view_fields('NAMES', schema='FOO').locator('.field-name')).to_have_text([re.compile('WHO CHARACTER VARYING\\(20\\)$')])
    expect(ui.schema('db', 'FOO').locator('li.empty')).to_have_count(0)

    # Select queries it in a new tab.
    ui.view_menu('ADULTS').get_by_role('button', name='Select').click()
    expect(ui.active_tab).to_have_text(re.compile('SELECT \\* FROM PUBLIC.ADULTS'))
    expect(ui.cells).to_have_text(['1', 'Ann'])


def test_add_view(page, db_file, start_app):
    # Add view on the menu of a schema opens a VIEW tab. It needs a name and a
    # query.
    ui = start(page, db_file, start_app)
    ui.schema_menu('db', 'FOO').get_by_role('button', name='Add view').click()
    expect(ui.active_tab).to_have_text(re.compile('^New view'))
    expect(ui.table_schema).to_have_value('FOO')
    expect(ui.view_button).to_have_text('Create view')
    expect(ui.view_button).to_be_disabled()

    # A name is upper case (or quoted) unless it's in double quotes, and the
    # semicolon at the end of the query is left out.
    ui.table_name.fill('young people')
    ui.view_columns.fill('id, "Name"')
    ui.view_query.fill('SELECT id, name FROM public.people WHERE age < 18;')
    ui.view_check.select_option('CASCADED')
    expect(ui.create_sql).to_have_text('CREATE VIEW FOO."YOUNG PEOPLE" (ID, "Name") AS SELECT id, name FROM public.people WHERE age < 18 WITH CHECK OPTION')
    expect(ui.create_sql.locator('.kw').first).to_have_text('CREATE')

    # Each CHECK OPTION has a tooltip, and the select's (and the hint under
    # it) is the chosen one's. The help icon links to the docs.
    expect(ui.view_check).to_have_attribute('title', re.compile('^Rows inserted or updated through the view must match its WHERE, and the WHERE of every view'))
    expect(ui.page.locator('.create-view .check-hint')).to_have_text(re.compile('^Rows inserted or updated through the view must match its WHERE, and the WHERE of every view'))
    expect(ui.page.locator('.create-view .view-check .help')).to_have_attribute('href', 'https://vsql.readthedocs.io/en/latest/create-view.html#with-check-option')
    expect(ui.view_check.locator('option')).to_have_count(3)
    for option in ui.view_check.locator('option').all():
        expect(option).to_have_attribute('title', re.compile('^Rows'))

    # The tab is kept as it's changed.
    wait_for(lambda: '"check_option":"CASCADED"' in cli(db_file, 'SELECT payload FROM vsql_app.tabs;'))
    ui.reload()
    expect(ui.view_columns).to_have_value('id, "Name"')
    expect(ui.view_check).to_have_value('CASCADED')

    # Create view closes the tab and queries the view in a new tab.
    ui.view_button.click()
    expect(ui.active_tab).to_have_text(re.compile('^SELECT \\* FROM FOO."YOUNG'))
    expect(ui.headers).to_have_text([re.compile('ID'), re.compile('Name')])
    expect(ui.cells).to_have_text(['2', 'Bob'])
    expect(ui.sidebar_view('YOUNG PEOPLE', schema='FOO')).to_have_count(1)
    expect(ui.tab(re.compile('New view'))).to_have_count(0)


def test_run_view_query(page, db_file, start_app):
    # Run runs the query in a new tab, in the schema of the view (where its
    # names are looked up), and keeps the VIEW tab.
    ui = start(page, db_file, start_app)
    ui.schema_menu('db', 'FOO').get_by_role('button', name='Add view').click()
    run = ui.page.locator('.create-view').get_by_role('button', name='Run', exact=True)
    ui.view_query.fill('')
    expect(run).to_be_disabled()
    ui.view_query.fill('SELECT * FROM names ORDER BY who;')
    run.click()
    expect(ui.active_tab).to_have_text(re.compile('^SELECT \\* FROM names'))
    expect(ui.page.locator('.query-schema')).to_have_value('FOO')
    expect(ui.headers).to_have_text([re.compile('WHO')])
    expect(ui.cells).to_have_text(['Ann', 'Bob'])
    expect(ui.tab(re.compile('New view'))).to_have_count(1)
    expect(ui.sidebar_view('NAMES', schema='FOO')).to_have_count(1)


def test_add_view_error(page, db_file, start_app):
    # A view that can't be created shows the error on the tab, which is kept.
    ui = start(page, db_file, start_app)
    ui.schema_menu('db', 'PUBLIC').get_by_role('button', name='Add view').click()
    ui.table_name.fill('adults')
    ui.view_query.fill('SELECT 1 FROM people')
    ui.view_button.click()
    expect(ui.page.locator('.create-view .error')).to_contain_text('duplicate table')
    expect(ui.table_name).to_have_value('adults')
    expect(ui.view_query).to_have_value('SELECT 1 FROM people')

    # Cancel closes it, once it's confirmed.
    ui.page.locator('.create-view').get_by_role('button', name='Cancel').click()
    ui.discard.get_by_role('button', name='Discard').click()
    expect(ui.tab(re.compile('New view'))).to_have_count(0)


def test_edit_view(page, db_file, start_app):
    # Edit view opens a VIEW tab with the view as it is. Its columns are left
    # out when they're the same as the query's.
    ui = start(page, db_file, start_app)
    ui.view_menu('ADULTS').get_by_role('button', name='Edit view').click()
    expect(ui.active_tab).to_have_text(re.compile('^Edit ADULTS'))
    expect(ui.table_schema).to_have_value('PUBLIC')
    expect(ui.table_name).to_have_value('ADULTS')
    expect(ui.view_columns).to_have_value('')
    expect(ui.view_query).to_have_value('SELECT id, name FROM people WHERE age >= 18')
    expect(ui.view_check).to_have_value('')
    expect(ui.view_button).to_have_text('Save view')

    # Save view drops it and creates it again.
    ui.view_query.fill('SELECT id, name, age FROM people WHERE age >= 18')
    ui.view_check.select_option('LOCAL')
    expect(ui.create_sql).to_have_text('DROP VIEW PUBLIC.ADULTS; CREATE VIEW PUBLIC.ADULTS AS SELECT id, name, age FROM people WHERE age >= 18 WITH LOCAL CHECK OPTION')
    ui.view_button.click()
    expect(ui.active_tab).to_have_text(re.compile('SELECT \\* FROM PUBLIC.ADULTS'))
    expect(ui.cells).to_have_text(['1', 'Ann', '30'])
    assert 'PUBLIC.ADULTS: SELECT id, name, age FROM people WHERE age >= 18 LOCAL' in views(db_file)

    # Its columns are kept when they're named, and it can be renamed.
    ui.view_menu('NAMES', schema='FOO').get_by_role('button', name='Edit view').click()
    expect(ui.view_columns).to_have_value('WHO')
    ui.table_name.fill('people names')
    expect(ui.create_sql).to_have_text('DROP VIEW FOO.NAMES; CREATE VIEW FOO."PEOPLE NAMES" (WHO) AS SELECT name FROM public.people')
    ui.view_button.click()
    expect(ui.headers).to_have_text([re.compile('WHO')])
    expect(ui.sidebar_view('NAMES', schema='FOO')).to_have_count(0)
    expect(ui.sidebar_view('PEOPLE NAMES', schema='FOO')).to_have_count(1)


def test_edit_view_error(page, db_file, start_app):
    # A change that fails leaves the view as it was, and the error is on the
    # tab. A view that another view uses can't be dropped.
    ui = start(page, db_file, start_app)
    cli(db_file, 'CREATE VIEW ann AS SELECT * FROM adults WHERE id = 1;')
    ui.reload()
    ui.view_menu('ADULTS').get_by_role('button', name='Edit view').click()
    ui.view_query.fill('SELECT id FROM people')
    ui.view_button.click()
    expect(ui.page.locator('.create-view .error')).to_contain_text('dependent')
    expect(ui.view_query).to_have_value('SELECT id FROM people')
    assert 'PUBLIC.ADULTS: SELECT id, name FROM people WHERE age >= 18 NONE' in views(db_file)

    # A query that isn't valid doesn't drop it.
    ui.view_menu('NAMES', schema='FOO').get_by_role('button', name='Edit view').click()
    ui.view_query.fill('SELECT nope FROM public.people')
    ui.view_button.click()
    expect(ui.page.locator('.create-view .error')).to_contain_text('no such column')
    assert 'FOO.NAMES: SELECT name FROM public.people NONE' in views(db_file)


def test_drop_view(page, db_file, start_app):
    # The menu of a view drops it, once it's confirmed.
    ui = start(page, db_file, start_app)
    ui.view_menu('NAMES', schema='FOO').get_by_role('button', name='Drop view').click()
    expect(ui.confirm_sql).to_have_text('DROP VIEW FOO.NAMES')
    expect(ui.confirm.get_by_role('button', name='Run')).to_have_class('delete')
    ui.run_change()
    expect(ui.sidebar_view('NAMES', schema='FOO')).to_have_count(0)
    assert 'NAMES' not in views(db_file)

    # A schema with a view is dropped with it (CASCADE).
    cli(db_file, 'CREATE SCHEMA v; CREATE VIEW v.w AS SELECT 1 AS x FROM public.people;')
    ui.reload()
    ui.schema_menu('db', 'V').get_by_role('button', name='Drop schema').click()
    expect(ui.confirm_sql).to_have_text('DROP SCHEMA V CASCADE')


def test_export_view(page, db_file, start_app):
    # Export on the menu of a view is the same as for a table: as SQL, it's
    # the CREATE VIEW, and as CSV it's its rows.
    ui = start(page, db_file, start_app)
    ui.view_menu('ADULTS').get_by_role('button', name='Export').click()
    expect(ui.active_tab).to_have_text(re.compile('^Export ADULTS'))
    filename, text = assert_same(ui)
    assert 'CREATE VIEW "PUBLIC"."ADULTS"' in text
    ui.export_check('CSV')
    filename, text = assert_same(ui)
    assert text == 'ID,NAME\r\n1,Ann\r\n'

    # A view can be chosen when exporting a file.
    ui.catalog_menu('db').get_by_role('button', name='Export').click()
    expect(ui.page.locator('.export li').filter(has_text='ADULTS')).to_contain_text('view')
