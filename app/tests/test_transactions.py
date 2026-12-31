# Transactions that stay open across the runs of a tab, and the isolation level
# and access mode of each tab (see app/transaction.v).

import re

import pytest
from playwright.sync_api import expect

from conftest import cli, count


def transaction_open(ui):
    return ui.page.locator('.actions .transaction-open')


def mark(ui):
    """mark is the TX next to the title of the active tab in the tab bar."""
    return ui.active_tab.locator('.transaction-mark')


def end_button(ui, name):
    return ui.page.locator('.actions').get_by_role('button', name=name, exact=True)


def isolation(ui):
    return ui.page.locator('select[name=query_isolation]')


def access(ui):
    return ui.page.locator('select[name=query_access]')


def start(ui, db_file):
    """start opens a tab with a transaction that has inserted a row that's not
    committed."""
    cli(db_file, 'CREATE TABLE t (x INT PRIMARY KEY);')
    ui.new_tab()
    ui.run('START TRANSACTION; INSERT INTO t VALUES (1)')
    expect(ui.status).to_have_text(re.compile(r'^INSERT 1 '))


def test_across_runs(ui, db_file):
    # A transaction started in a run stays open for the next runs of the tab,
    # which see its changes, until it's committed.
    expect(transaction_open(ui)).to_have_count(0)
    start(ui, db_file)
    expect(transaction_open(ui)).to_have_text('Transaction open')
    expect(mark(ui)).to_have_text('TX')
    assert count(db_file, 'SELECT COUNT(*) FROM t;') == 0

    ui.run('SELECT COUNT(*) FROM t')
    expect(ui.cells).to_have_text(['1'])
    expect(transaction_open(ui)).to_be_visible()

    # An error doesn't end it.
    ui.run('SELECT * FROM nope')
    expect(ui.error).to_be_visible()
    expect(transaction_open(ui)).to_be_visible()

    ui.run('COMMIT')
    expect(transaction_open(ui)).to_have_count(0)
    expect(mark(ui)).to_have_count(0)
    assert count(db_file, 'SELECT COUNT(*) FROM t;') == 1


def test_other_tabs(ui, db_file):
    # The other tabs (and the sidebar) have their own connections, so they only
    # see what's committed.
    start(ui, db_file)
    ui.new_tab()
    expect(transaction_open(ui)).to_have_count(0)
    ui.run('SELECT COUNT(*) FROM t')
    expect(ui.cells).to_have_text(['0'])
    expect(ui.tab_bar.locator('.transaction-mark')).to_have_count(1)


def test_commit_and_rollback_buttons(ui, db_file):
    # The buttons end the transaction and keep the last result, and they're in
    # the history.
    start(ui, db_file)
    end_button(ui, 'Rollback').click()
    expect(ui.page.locator('main .notice')).to_have_text('The transaction was rolled back.')
    expect(ui.status).to_have_text(re.compile(r'^INSERT 1 '))
    expect(transaction_open(ui)).to_have_count(0)
    expect(end_button(ui, 'Commit')).to_have_count(0)
    assert count(db_file, 'SELECT COUNT(*) FROM t;') == 0

    ui.run('START TRANSACTION; INSERT INTO t VALUES (2)')
    end_button(ui, 'Commit').click()
    expect(ui.page.locator('main .notice')).to_have_text('The transaction was committed.')
    assert count(db_file, 'SELECT COUNT(*) FROM t;') == 1

    ui.history_button.click()
    expect(ui.history_entries.first).to_contain_text('COMMIT')


def test_reload_keeps_it(ui, db_file):
    # The connection is in the app, so loading the page again keeps it.
    start(ui, db_file)
    ui.reload()
    expect(transaction_open(ui)).to_be_visible()
    ui.run('COMMIT')
    assert count(db_file, 'SELECT COUNT(*) FROM t;') == 1


def test_close_tab_rolls_back(ui, db_file):
    start(ui, db_file)
    ui.close_tab(ui.active_tab)
    expect(transaction_open(ui)).to_have_count(0)
    assert count(db_file, 'SELECT COUNT(*) FROM t;') == 0


def test_edit_rows(ui, db_file):
    # Changes to the rows are part of the open transaction.
    start(ui, db_file)
    ui.run('SELECT * FROM t')
    ui.edit_button.click()
    ui.edit(0, 'X', '5')
    ui.edit_button.click()
    expect(ui.status).to_have_text(re.compile(r'^Saved 1 change, 1 row \('))
    expect(ui.cells.nth(1)).to_have_text('5')
    expect(transaction_open(ui)).to_be_visible()
    end_button(ui, 'Rollback').click()
    assert count(db_file, 'SELECT COUNT(*) FROM t;') == 0


def test_isolation_and_access(ui, db_file):
    # The isolation level and access mode are saved with the tab, and used for
    # each of its transactions.
    cli(db_file, 'CREATE TABLE t (x INT PRIMARY KEY);')
    ui.new_tab()
    expect(isolation(ui)).to_have_value('')
    expect(access(ui)).to_have_value('READ WRITE')
    isolation(ui).select_option('READ COMMITTED')
    access(ui).select_option('READ ONLY')
    ui.run('INSERT INTO t VALUES (1)')
    expect(ui.error).to_contain_text('read-only')
    expect(isolation(ui)).to_have_value('READ COMMITTED')
    expect(access(ui)).to_have_value('READ ONLY')
    assert '"isolation_level":"READ COMMITTED","read_only":true' in cli(db_file, 'SELECT payload FROM vsql_app.tabs WHERE active;')

    # They can't be changed while a transaction is open.
    ui.run('START TRANSACTION')
    expect(isolation(ui)).to_be_disabled()
    expect(access(ui)).to_be_disabled()
    ui.run('ROLLBACK')
    expect(isolation(ui)).to_be_enabled()
    access(ui).select_option('READ WRITE')
    ui.run('INSERT INTO t VALUES (1)')
    expect(ui.status).to_have_text(re.compile(r'^INSERT 1 '))


@pytest.mark.parametrize('level', ['REPEATABLE READ', 'SERIALIZABLE'])
def test_only_read_committed_left_open(ui, db_file, level):
    # The app couldn't save its tabs and history while a REPEATABLE READ or
    # SERIALIZABLE transaction is open, so it's rolled back at the end of the
    # run.
    cli(db_file, 'CREATE TABLE t (x INT PRIMARY KEY);')
    ui.new_tab()
    isolation(ui).select_option(level)
    ui.run('START TRANSACTION; INSERT INTO t VALUES (1)')
    expect(ui.page.locator('main .error')).to_contain_text(f"a {level} transaction can't be left open")
    expect(transaction_open(ui)).to_have_count(0)
    assert count(db_file, 'SELECT COUNT(*) FROM t;') == 0

    # It can still be used for a whole transaction in one run.
    ui.run('START TRANSACTION; INSERT INTO t VALUES (1); COMMIT')
    expect(ui.page.locator('main .error')).to_have_count(0)
    assert count(db_file, 'SELECT COUNT(*) FROM t;') == 1
