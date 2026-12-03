# Creating a UNIQUE index from the menu of a table.

from playwright.sync_api import expect

from conftest import cli
from pages import AppPage


def test_create_unique_index(page, db_file, start_app):
    # Unique makes it a CREATE UNIQUE INDEX. It's shown in the sidebar with a
    # snowflake, and a duplicate value then fails.
    cli(db_file, 'CREATE TABLE t (a INT, b INT); INSERT INTO t (a, b) VALUES (1, 1), (2, 1);')
    ui = AppPage(page, start_app(db_file))
    ui.table_menu('T').get_by_role('button', name='Create index').click()
    dialog = ui.create_index
    unique = dialog.get_by_role('checkbox', name='Unique')
    expect(unique).not_to_be_checked()
    ui.index_column('A').locator('input').check()
    expect(dialog.locator('pre')).to_have_text('CREATE INDEX T_A ON PUBLIC.T (A)')
    unique.check()
    expect(dialog.locator('pre')).to_have_text('CREATE UNIQUE INDEX T_A ON PUBLIC.T (A)')
    unique.uncheck()
    expect(dialog.locator('pre')).to_have_text('CREATE INDEX T_A ON PUBLIC.T (A)')
    unique.check()
    dialog.get_by_role('button', name='Create index').click()
    expect(dialog).not_to_be_visible()
    expect(ui.error).to_have_count(0)

    ui.open_table_fields('T')
    index = ui.sidebar_indexes('T').filter(has_text='T_A')
    expect(index.locator('.icon')).to_have_text('❄️')
    expect(index).to_have_attribute('title', 'CREATE UNIQUE INDEX "T_A" ON "PUBLIC"."T" ("A");')
    output = cli(db_file, 'INSERT INTO t (a, b) VALUES (1, 3);')
    assert '23505' in output

    # Each time it's opened Unique starts unchecked, and a UNIQUE index can't
    # be created when there are already duplicate values.
    ui.table_menu('T').get_by_role('button', name='Create index').click()
    expect(unique).not_to_be_checked()
    ui.index_column('B').locator('input').check()
    unique.check()
    dialog.get_by_role('button', name='Create index').click()
    expect(ui.error).to_contain_text('violates unique constraint')
