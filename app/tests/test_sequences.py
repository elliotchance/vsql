# Sequences in the sidebar, their menu, and the SEQUENCE tab that creates or
# changes one: the CREATE SEQUENCE (or ALTER SEQUENCE) is built from the name
# and options.

import re
import time

from playwright.sync_api import expect

from conftest import cli
from pages import AppPage

sequences_sql = '''
CREATE SEQUENCE s START WITH 10;
CREATE SEQUENCE foo.down INCREMENT BY -5 MINVALUE -12 MAXVALUE -1 CYCLE;
CREATE SEQUENCE foo.small AS SMALLINT MAXVALUE 2;
'''


def start(page, db_file, start_app):
    cli(db_file, sequences_sql)
    return AppPage(page, start_app(db_file))


def wait_for(check):
    """wait_for waits (up to 10 seconds) for check() to be true."""
    deadline = time.monotonic() + 10
    while not check():
        assert time.monotonic() < deadline
        time.sleep(0.1)


def sidebar_sequence(ui, name, schema='PUBLIC'):
    """sidebar_sequence is a sequence in the sidebar. It opens the schema, if
    it is closed."""
    return ui.open_schema('db', schema).locator('li.sequence').filter(
        has=ui.page.locator('.name').get_by_text(name, exact=True))


def sequence_title(ui, name, schema='PUBLIC'):
    return sidebar_sequence(ui, name, schema).locator('.entity-name')


def sequence_menu(ui, name, schema='PUBLIC'):
    """sequence_menu opens the menu of a sequence in the sidebar, and returns
    it."""
    li = sidebar_sequence(ui, name, schema)
    li.hover()
    li.locator('details.menu > summary').click()
    return li.locator('.menu-items')


def option(ui, field):
    """option is an input of a SEQUENCE tab (schema, name, data_type,
    start_with, increment_by, min_value, max_value, cycle, restart or
    restart_with)."""
    return ui.page.locator(f'.create-sequence [data-field="{field}"]')


def save_button(ui):
    """save_button is Create sequence, or Save sequence for a sequence that's
    changed."""
    return ui.page.locator('.create-sequence button.create')


def sequences(db_file):
    """sequences are the options of the sequences in the file."""
    return cli(db_file, "SELECT sequence_schema || '.' || sequence_name || ' ' || data_type || ' ' || minimum_value || ' ' || maximum_value || ' ' || increment || ' ' || cycle_option FROM information_schema.sequences;")


def test_sidebar(page, db_file, start_app):
    # The title of a sequence is its definition and its next value, which
    # isn't taken.
    ui = start(page, db_file, start_app)
    expect(sequence_title(ui, 'S')).to_have_attribute('title', 'CREATE SEQUENCE "PUBLIC"."S" START WITH 10;\nNext value: 10')
    expect(sequence_title(ui, 'DOWN', 'FOO')).to_have_attribute('title', re.compile('\nNext value: -1$'))
    cli(db_file, 'SELECT NEXT VALUE FOR s FROM (VALUES 1) AS t; SELECT NEXT VALUE FOR foo.down FROM (VALUES 1, 2, 3) AS t; SELECT NEXT VALUE FOR foo.small FROM (VALUES 1, 2) AS t;')
    ui.reload()
    expect(sequence_title(ui, 'S')).to_have_attribute('title', re.compile('\nNext value: 11$'))
    # With CYCLE, it starts again after its limit. Without it, there's no next
    # value.
    expect(sequence_title(ui, 'DOWN', 'FOO')).to_have_attribute('title', re.compile('\nNext value: -1$'))
    expect(sequence_title(ui, 'SMALL', 'FOO')).to_have_attribute('title', re.compile('\nNext value: none$'))
    expect(sequence_menu(ui, 'S').get_by_role('button')).to_have_text(['Next value', 'Edit sequence', 'Drop sequence'])


def test_next_value(page, db_file, start_app):
    # Next value opens a new tab with NEXT VALUE FOR, which isn't run until Run,
    # since it takes the value.
    ui = start(page, db_file, start_app)
    sequence_menu(ui, 'S').get_by_role('button', name='Next value').click()
    expect(ui.active_tab).to_have_text(re.compile('^SELECT NEXT VALUE FOR PUBLIC.S'))
    expect(ui.editor).to_have_value('SELECT NEXT VALUE FOR PUBLIC.S FROM (VALUES 1) AS t')
    expect(ui.empty).to_have_text('Run to see the result.')
    expect(sequence_title(ui, 'S')).to_have_attribute('title', re.compile('\nNext value: 10$'))
    ui.page.get_by_role('button', name=re.compile('^Run')).click()
    expect(ui.cells).to_have_text(['10'])
    expect(sequence_title(ui, 'S')).to_have_attribute('title', re.compile('\nNext value: 11$'))


def test_add_sequence(page, db_file, start_app):
    # Add sequence on the menu of a schema opens a SEQUENCE tab. It needs a
    # name.
    ui = start(page, db_file, start_app)
    ui.schema_menu('db', 'FOO').get_by_role('button', name='Add sequence').click()
    expect(ui.active_tab).to_have_text(re.compile('^New sequence'))
    expect(option(ui, 'schema')).to_have_value('FOO')
    expect(save_button(ui)).to_have_text('Create sequence')
    expect(save_button(ui)).to_be_disabled()
    expect(option(ui, 'restart')).to_have_count(0)
    # The links to the docs are to CREATE SEQUENCE.
    links = ui.page.locator('.create-sequence a.docs-link')
    expect(links).to_have_count(3)
    expect(links.first).to_have_attribute('href', 'https://vsql.readthedocs.io/en/latest/create-sequence.html')
    expect(links.nth(1)).to_have_attribute('href', 'https://vsql.readthedocs.io/en/latest/create-sequence.html#data-type')
    expect(links.nth(2)).to_have_attribute('href', 'https://vsql.readthedocs.io/en/latest/create-sequence.html#options')

    # Only the options that are given are in the SQL. A name is upper case
    # unless it's in double quotes.
    option(ui, 'name').fill('"Ids"')
    expect(ui.create_sql).to_have_text('CREATE SEQUENCE FOO."Ids"')
    expect(save_button(ui)).to_be_enabled()
    option(ui, 'data_type').fill('INTEGER')
    option(ui, 'start_with').fill('100')
    option(ui, 'increment_by').fill('10')
    option(ui, 'min_value').fill('100')
    option(ui, 'max_value').fill('120')
    option(ui, 'cycle').check()
    expect(ui.create_sql).to_have_text('CREATE SEQUENCE FOO."Ids" AS INTEGER START WITH 100 INCREMENT BY 10 MINVALUE 100 MAXVALUE 120 CYCLE')
    expect(ui.create_sql.locator('.kw').first).to_have_text('CREATE')

    # An option must be a number.
    option(ui, 'increment_by').fill('1; DROP')
    expect(save_button(ui)).to_be_disabled()
    option(ui, 'increment_by').fill('10')

    # The tab is kept as it's changed.
    wait_for(lambda: '"cycle":true' in cli(db_file, 'SELECT payload FROM vsql_app.tabs;'))
    ui.reload()
    expect(option(ui, 'max_value')).to_have_value('120')
    expect(option(ui, 'cycle')).to_be_checked()

    # Create sequence closes the tab.
    save_button(ui).click()
    expect(ui.tab(re.compile('New sequence'))).to_have_count(0)
    expect(sequence_title(ui, 'Ids', 'FOO')).to_have_attribute('title', re.compile('\nNext value: 100$'))
    assert 'FOO.Ids INTEGER 100 120 10 YES' in sequences(db_file)


def test_add_sequence_error(page, db_file, start_app):
    # A sequence that can't be created shows the error on the tab, which is
    # kept.
    ui = start(page, db_file, start_app)
    ui.schema_menu('db', 'PUBLIC').get_by_role('button', name='Add sequence').click()
    option(ui, 'name').fill('t')
    option(ui, 'data_type').fill('SMALLINT')
    option(ui, 'max_value').fill('40000')
    save_button(ui).click()
    expect(ui.page.locator('.create-sequence .error')).to_contain_text('out of range for SMALLINT')
    expect(option(ui, 'max_value')).to_have_value('40000')

    # Cancel closes it, once it's confirmed.
    ui.page.locator('.create-sequence').get_by_role('button', name='Cancel').click()
    ui.discard.get_by_role('button', name='Discard').click()
    expect(ui.tab(re.compile('New sequence'))).to_have_count(0)
    assert '.T ' not in sequences(db_file)


def test_edit_sequence(page, db_file, start_app):
    # Edit sequence opens a SEQUENCE tab with the sequence as it is. Its schema,
    # name, data type and START WITH can't be changed.
    ui = start(page, db_file, start_app)
    sequence_menu(ui, 'SMALL', 'FOO').get_by_role('button', name='Edit sequence').click()
    expect(ui.active_tab).to_have_text(re.compile('^Edit SMALL'))
    # The links to the docs are to ALTER SEQUENCE, except for the data type.
    links = ui.page.locator('.create-sequence a.docs-link')
    expect(links.first).to_have_attribute('href', 'https://vsql.readthedocs.io/en/latest/alter-sequence.html')
    expect(links.nth(2)).to_have_attribute('href', 'https://vsql.readthedocs.io/en/latest/alter-sequence.html#options')
    expect(links.nth(3)).to_have_attribute('href', 'https://vsql.readthedocs.io/en/latest/alter-sequence.html#options')
    for field, value in [('schema', 'FOO'), ('name', 'SMALL'), ('data_type', 'SMALLINT'), ('start_with', '1')]:
        expect(option(ui, field)).to_have_value(value)
        expect(option(ui, field)).to_be_disabled()
    expect(option(ui, 'increment_by')).to_have_value('1')
    expect(option(ui, 'min_value')).to_have_value('')
    expect(option(ui, 'max_value')).to_have_value('2')
    expect(option(ui, 'cycle')).not_to_be_checked()
    expect(option(ui, 'restart').locator('option').first).to_have_text('No (the next value is 1)')
    expect(save_button(ui)).to_have_text('Save sequence')

    # Only what's changed is in the ALTER SEQUENCE, so it needs a change.
    expect(ui.create_sql).to_have_text('-- No changes')
    expect(save_button(ui)).to_be_disabled()
    option(ui, 'increment_by').fill('2')
    option(ui, 'min_value').fill('-10')
    option(ui, 'max_value').fill('')
    option(ui, 'cycle').check()
    expect(ui.create_sql).to_have_text('ALTER SEQUENCE FOO.SMALL INCREMENT BY 2 MINVALUE -10 NO MAXVALUE CYCLE')
    save_button(ui).click()
    expect(ui.tab(re.compile('Edit SMALL'))).to_have_count(0)
    assert 'FOO.SMALL SMALLINT -10 32767 2 YES' in sequences(db_file)


def test_restart_sequence(page, db_file, start_app):
    # RESTART goes back to START WITH, or RESTART WITH to a value, which it
    # needs.
    ui = start(page, db_file, start_app)
    cli(db_file, 'SELECT NEXT VALUE FOR s FROM (VALUES 1, 2) AS t;')
    ui.reload()
    sequence_menu(ui, 'S').get_by_role('button', name='Edit sequence').click()
    expect(option(ui, 'restart').locator('option').first).to_have_text('No (the next value is 12)')
    expect(option(ui, 'restart_with')).to_be_disabled()
    option(ui, 'restart').select_option('RESTART')
    expect(ui.create_sql).to_have_text('ALTER SEQUENCE PUBLIC.S RESTART')
    option(ui, 'restart').select_option('RESTART WITH')
    expect(save_button(ui)).to_be_disabled()
    option(ui, 'restart_with').fill('50')
    expect(ui.create_sql).to_have_text('ALTER SEQUENCE PUBLIC.S RESTART WITH 50')
    save_button(ui).click()
    expect(sequence_title(ui, 'S')).to_have_attribute('title', re.compile('\nNext value: 50$'))

    # A change that fails leaves the sequence as it was, and the error is on
    # the tab.
    sequence_menu(ui, 'S').get_by_role('button', name='Edit sequence').click()
    option(ui, 'max_value').fill('20')
    save_button(ui).click()
    expect(ui.page.locator('.create-sequence .error')).to_be_visible()
    expect(option(ui, 'max_value')).to_have_value('20')
    expect(sequence_title(ui, 'S')).to_have_attribute('title', re.compile('\nNext value: 50$'))


def test_drop_sequence(page, db_file, start_app):
    # The menu of a sequence drops it, once it's confirmed.
    ui = start(page, db_file, start_app)
    sequence_menu(ui, 'DOWN', 'FOO').get_by_role('button', name='Drop sequence').click()
    expect(ui.confirm_sql).to_have_text('DROP SEQUENCE FOO.DOWN')
    expect(ui.confirm.get_by_role('button', name='Run')).to_have_class('delete')
    ui.run_change()
    expect(sidebar_sequence(ui, 'DOWN', 'FOO')).to_have_count(0)
    assert 'DOWN' not in sequences(db_file)
