# Vacuum and Vacuum analyze in the menu of a file, schema or table open a VACUUM
# tab to choose the options. Run opens a new tab that runs the VACUUM and shows
# what it did. The size of each file is next to its heading.

import re

from playwright.sync_api import expect

from conftest import cli
from pages import AppPage

# size is a size from FORMAT_SIZE, such as "12 kB".
size = re.compile(r'^\d+(\.\d+)? (B|kB|MB|GB)$')


def test_vacuum_table(ui):
    # It opens a tab with the options, nothing is run yet.
    ui.table_menu('BAR', schema='FOO').get_by_role('button', name='Vacuum', exact=True).click()
    expect(ui.active_tab).to_contain_text('Vacuum')
    expect(ui.vacuum_sql).to_have_text('VACUUM ON TABLE FOO.BAR')
    expect(ui.vacuum_option('Table')).to_be_checked()
    expect(ui.vacuum_select('table')).to_have_value('FOO.BAR')
    expect(ui.vacuum_option('ANALYZE')).not_to_be_checked()
    expect(ui.vacuum_option('COMPACT')).to_be_checked()
    expect(ui.vacuum_option('FULL')).to_be_disabled()
    expect(ui.vacuum_option('Indexes')).to_be_checked()
    expect(ui.vacuum_option('Large objects')).to_be_checked()

    # The VACUUM changes with the options.
    ui.vacuum_option('Indexes').uncheck()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON TABLE FOO.BAR WITHOUT INDEXES')
    ui.vacuum_option('Large objects').uncheck()
    ui.vacuum_option('FREE PAGES').check()
    ui.vacuum_option('TIMEOUT').fill('5')
    expect(ui.vacuum_sql).to_have_text('VACUUM ON TABLE FOO.BAR WITHOUT INDEXES WITHOUT LARGE OBJECTS FREE PAGES TIMEOUT 5')
    ui.vacuum_option('TIMEOUT').fill('0')
    expect(ui.vacuum.get_by_role('button', name='Run')).to_be_disabled()
    ui.vacuum_option('TIMEOUT').fill('')
    ui.vacuum_option('Large objects').check()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON TABLE FOO.BAR WITHOUT INDEXES FREE PAGES')

    # The options are kept with the tab.
    ui.page.wait_for_timeout(500)
    ui.reload()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON TABLE FOO.BAR WITHOUT INDEXES FREE PAGES')
    expect(ui.vacuum_option('FREE PAGES')).to_be_checked()

    # Run opens a new tab with the VACUUM and what it did, and the VACUUM tab
    # stays open to run it again.
    ui.vacuum.get_by_role('button', name='Run').click()
    expect(ui.editor).to_have_value(re.compile(r'^VACUUM ON TABLE FOO\.BAR WITHOUT INDEXES FREE PAGES;\n\nSELECT .*\nFROM VSQL\.LAST_VACUUM$', re.DOTALL))
    expect(ui.error).to_have_count(0)
    expect(ui.headers.locator('.name')).to_have_text(['OBJECT_SCHEMA', 'OBJECT_NAME', 'OBJECT_TYPE', 'PAGES_READ', 'PAGES_FREED', 'IS_FINISHED'])
    expect(ui.rows.last.locator('td').nth(2)).to_have_text('FILE')
    expect(ui.tab_bar).to_have_count(2)
    ui.tab('Vacuum').click()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON TABLE FOO.BAR WITHOUT INDEXES FREE PAGES')


def test_vacuum_analyze_table(ui):
    # Vacuum analyze has ANALYZE chosen, which only has TIMEOUT.
    ui.table_menu('my <t>').get_by_role('button', name='Vacuum analyze').click()
    expect(ui.vacuum_option('ANALYZE')).to_be_checked()
    expect(ui.vacuum_sql).to_have_text('VACUUM ANALYZE ON TABLE PUBLIC."my <t>"')
    expect(ui.vacuum_option('COMPACT')).to_be_disabled()
    expect(ui.vacuum_option('FREE PAGES')).to_be_disabled()

    # It shows the size of the table and its index, and the file.
    ui.vacuum.get_by_role('button', name='Run').click()
    expect(ui.editor).to_have_value(re.compile(r'^VACUUM ANALYZE ON TABLE PUBLIC\."my <t>";\n\nSELECT ', re.DOTALL))
    expect(ui.error).to_have_count(0)
    expect(ui.headers.locator('.name')).to_have_text(['OBJECT_SCHEMA', 'OBJECT_NAME', 'OBJECT_TYPE', 'TOTAL_SIZE', 'USED_SIZE', 'SIZE_AFTER_VACUUM', 'SIZE_AFTER_FULL'])
    expect(ui.rows.first.locator('td').nth(1)).to_have_text('my <t>')
    expect(ui.rows.first.locator('td').nth(2)).to_have_text('TABLE')
    expect(ui.rows.last.locator('td').nth(2)).to_have_text('FILE')
    expect(ui.rows.last.locator('td').nth(3)).to_have_text(size)

    # Without ANALYZE it's a VACUUM, with the modes.
    ui.tab('Vacuum').click()
    ui.vacuum_option('ANALYZE').uncheck()
    expect(ui.vacuum_option('COMPACT')).to_be_enabled()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON TABLE PUBLIC."my <t>"')


def test_vacuum_schema(ui):
    # A schema has no table options, and FULL can't be used.
    ui.schema_menu('db', 'FOO').get_by_role('button', name='Vacuum', exact=True).click()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON SCHEMA FOO')
    expect(ui.vacuum_option('Schema')).to_be_checked()
    expect(ui.vacuum_option('Indexes')).to_be_disabled()
    expect(ui.vacuum_option('FULL')).to_be_disabled()
    ui.vacuum.get_by_role('button', name='Run').click()
    expect(ui.error).to_have_count(0)
    expect(ui.rows.last.locator('td').nth(2)).to_have_text('FILE')

    ui.schema_menu('db', 'FOO').get_by_role('button', name='Vacuum analyze').click()
    expect(ui.vacuum_sql).to_have_text('VACUUM ANALYZE ON SCHEMA FOO')
    ui.vacuum.get_by_role('button', name='Run').click()
    expect(ui.rows.first.locator('td').nth(1)).to_have_text('BAR')


def test_vacuum_file(page, db_file, make_file, start_app):
    # The size of each file is next to its heading. Vacuum in the menu of a file
    # is only that file (the catalog is delimited, it's named after the file),
    # and makes it smaller after rows are deleted.
    rows = ', '.join(f"({i}, '{'x' * 400}')" for i in range(2000))
    other_file = make_file('other.vsql', f'CREATE TABLE t (x INT, s VARCHAR(500)); INSERT INTO t VALUES {rows};')
    ui = AppPage(page, start_app(db_file, other_file))
    expect(ui.file_size('db')).to_have_text(size)
    expect(ui.file_size('other')).to_have_text(re.compile(r' MB$'))
    expect(ui.sections).to_have_text([re.compile('db$'), re.compile('other$')])

    cli(other_file, 'DELETE FROM t;')
    ui.catalog_menu('other').get_by_role('button', name='Vacuum', exact=True).click()
    expect(ui.active_tab).to_contain_text('Vacuum')
    expect(ui.vacuum_option('File')).to_be_checked()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON CATALOG "other"')
    ui.vacuum_option('FULL').check()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON CATALOG "other" FULL')
    ui.vacuum.get_by_role('button', name='Run').click()
    expect(ui.error).to_have_count(0)
    expect(ui.tab_catalog).to_have_text('other')
    expect(ui.rows.last.locator('td').nth(2)).to_have_text('FILE')
    expect(ui.file_size('other')).to_have_text(re.compile(r' kB$'))

    ui.catalog_menu('db').get_by_role('button', name='Vacuum analyze').click()
    expect(ui.vacuum_sql).to_have_text('VACUUM ANALYZE ON CATALOG "db"')
    ui.vacuum.get_by_role('button', name='Run').click()
    expect(ui.tab_catalog).to_have_text('db')
    expect(ui.cells.filter(has_text='my <t>').first).to_be_visible()


def test_vacuum_choose_object(ui):
    # Every schema and table of the file can be chosen, wherever it's opened
    # from. Choosing a schema or table makes it what the VACUUM is on.
    ui.table_menu('BAR', schema='FOO').get_by_role('button', name='Vacuum', exact=True).click()
    expect(ui.vacuum_select('schema').locator('option')).to_have_text(['FOO', 'PUBLIC'])
    expect(ui.vacuum_select('table').locator('option')).to_have_text(['FOO.BAR', 'PUBLIC."my <t>"'])
    ui.vacuum_option('Indexes').uncheck()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON TABLE FOO.BAR WITHOUT INDEXES')

    ui.vacuum_select('table').select_option('PUBLIC."my <t>"')
    expect(ui.vacuum_sql).to_have_text('VACUUM ON TABLE PUBLIC."my <t>" WITHOUT INDEXES')

    # FULL is only for the whole file, and the options of a table only for a
    # table.
    ui.vacuum_option('File').check()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON CATALOG "db"')
    expect(ui.vacuum_option('Indexes')).to_be_disabled()
    ui.vacuum_option('FULL').check()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON CATALOG "db" FULL')

    ui.vacuum_select('schema').select_option('PUBLIC')
    expect(ui.vacuum_option('Schema')).to_be_checked()
    expect(ui.vacuum_option('COMPACT')).to_be_checked()
    expect(ui.vacuum_sql).to_have_text('VACUUM ON SCHEMA PUBLIC')
    ui.vacuum.get_by_role('button', name='Run').click()
    expect(ui.editor).to_have_value(re.compile(r'^VACUUM ON SCHEMA PUBLIC;'))
    expect(ui.error).to_have_count(0)
