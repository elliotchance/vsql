# AppPage is how the tests find things on the page of "vsql app" (and use
# them), so that a change to the HTML only has to be made here. The fixtures
# that set up the files and start the app are in conftest.py.

import re

from playwright.sync_api import expect


def titles(*titles):
    """titles matches the text of tabs in the sidebar, after their icon."""
    return [re.compile(re.escape(title) + '$') for title in titles]


class AppPage:
    """AppPage is the page of a running App (see conftest.py)."""

    def __init__(self, page, app):
        self.page = page
        self.open(app)

    def open(self, app):
        """open goes to the page of app, such as after it was started again."""
        self.app = app
        self.page.goto(app.url)

    def reload(self):
        self.page.reload()

    # The sidebar.

    @property
    def sidebar(self):
        return self.page.locator('.sidebar')

    @property
    def brand(self):
        return self.page.locator('.brand')

    @property
    def sections(self):
        """sections are the headings of the sidebar, each catalog."""
        return self.page.locator('details.section > summary')

    def folder(self, name):
        """folder is a heading or schema in the sidebar that can be collapsed,
        such as "tabs" or "schema:db.FOO" (see data-folder)."""
        return self.page.locator(f'details[data-folder="{name}"]')

    def schema(self, catalog, schema):
        return self.folder(f'schema:{catalog}.{schema}')

    def open_schema(self, catalog, schema):
        """open_schema opens a schema in the sidebar, if it's there and closed.
        Only PUBLIC starts open."""
        folder = self.schema(catalog, schema)
        if folder.count() and folder.get_attribute('open') is None:
            folder.locator(':scope > summary').click()
            expect(folder).to_have_attribute('open', '')
        return folder

    def sidebar_table(self, name, catalog='db', schema='PUBLIC'):
        """sidebar_table is the name of a table in the sidebar, which opens and
        closes its columns, indexes and constraints."""
        self.open_schema(catalog, schema)
        return self.table_fields(name, catalog, schema).locator(':scope > summary')

    def table_menu(self, name, catalog='db', schema='PUBLIC'):
        """table_menu opens the menu of a table in the sidebar, and returns
        it."""
        folder = self.open_schema(catalog, schema)
        li = folder.locator('li.table').filter(
            has=self.table_fields(name, catalog, schema))
        li.locator(':scope > details.fields > summary').hover()
        li.locator(':scope > details.menu > summary').click()
        return li.locator(':scope > details.menu > .menu-items')

    def select_table(self, name, catalog='db', schema='PUBLIC'):
        """select_table queries a table in a new tab, with Select on its menu."""
        self.table_menu(name, catalog, schema).get_by_role('button', name='Select').click()

    def sidebar_indexes(self, table, catalog='db', schema='PUBLIC'):
        """sidebar_indexes are the names (and columns) of the indexes under a
        table in the sidebar."""
        return self.table_fields(table, catalog, schema).locator('li.index .index-name')

    def table_fields(self, table, catalog='db', schema='PUBLIC'):
        """table_fields is the folder under a table in the sidebar with its
        columns, indexes and constraints. It starts collapsed."""
        return self.folder(f'table:{catalog}.{schema}.{table}')

    def field_rows(self, table, catalog='db', schema='PUBLIC'):
        """field_rows are the columns, indexes and constraints of a table in the
        sidebar, without the menus of the indexes and constraints."""
        return self.table_fields(table, catalog, schema).locator('li > .field-name, li > .index-name')

    def view_fields(self, view, catalog='db', schema='PUBLIC'):
        """view_fields is the folder under a view in the sidebar with its
        columns. It starts collapsed."""
        return self.folder(f'view:{catalog}.{schema}.{view}')

    def sidebar_view(self, name, catalog='db', schema='PUBLIC'):
        """sidebar_view is the name of a view in the sidebar, which opens and
        closes its columns."""
        self.open_schema(catalog, schema)
        return self.view_fields(name, catalog, schema).locator(':scope > summary')

    def view_menu(self, name, catalog='db', schema='PUBLIC'):
        """view_menu opens the menu of a view in the sidebar, and returns
        it."""
        li = self.open_schema(catalog, schema).locator('li.view').filter(
            has=self.view_fields(name, catalog, schema))
        li.locator(':scope > details.fields > summary').hover()
        li.locator(':scope > details.menu > summary').click()
        return li.locator(':scope > details.menu > .menu-items')

    def open_table_fields(self, table, catalog='db', schema='PUBLIC'):
        """open_table_fields opens the columns, indexes and constraints of a
        table with the arrow next to it, and returns them."""
        fields = self.table_fields(table, catalog, schema)
        self.sidebar_table(table, catalog, schema).click()
        expect(fields).to_have_attribute('open', '')
        return fields

    def index_menu(self, name, table, catalog='db', schema='PUBLIC'):
        """index_menu opens the menu of an index of a table in the sidebar, and
        returns it."""
        fields = self.table_fields(table, catalog, schema)
        if fields.get_attribute('open') is None:
            self.open_table_fields(table, catalog, schema)
        li = fields.locator('li.index').filter(
            has=self.page.locator('.index-name .name').get_by_text(name, exact=True))
        li.hover()
        li.locator('details.menu > summary').click()
        return li.locator('.menu-items')

    def constraint_menu(self, name, table, catalog='db', schema='PUBLIC'):
        """constraint_menu opens the menu of a constraint of a table in the
        sidebar, and returns it."""
        fields = self.table_fields(table, catalog, schema)
        if fields.get_attribute('open') is None:
            self.open_table_fields(table, catalog, schema)
        li = fields.locator('li.constraint').filter(
            has=self.page.locator('.field-name .name').get_by_text(name, exact=True))
        li.hover()
        li.locator('details.menu > summary').click()
        return li.locator('.menu-items')

    def schema_menu(self, catalog, schema):
        """schema_menu opens the menu of a schema in the sidebar, and returns
        it."""
        row = self.page.locator('.schema-row').filter(has=self.schema(catalog, schema))
        row.locator(':scope > details.folder > summary').hover()
        row.locator(':scope > details.menu > summary').click()
        return row.locator(':scope > details.menu .menu-items')

    def catalog_menu(self, catalog):
        """catalog_menu opens the menu of a catalog in the sidebar, and returns
        it."""
        row = self.page.locator('.catalog-row').filter(has=self.folder(f'catalog:{catalog}'))
        row.locator(':scope > details.section > summary').hover()
        row.locator(':scope > details.menu > summary').click()
        return row.locator(':scope > details.menu .menu-items')

    def file_size(self, catalog):
        """file_size is the size of the file of a catalog, next to its heading
        in the sidebar."""
        return self.page.locator('.catalog-row').filter(has=self.folder(f'catalog:{catalog}')).locator(':scope > .file-size')

    @property
    def attach_file(self):
        """attach_file is the popup to attach a file."""
        return self.page.locator('dialog.attach-file')

    @property
    def create_schema(self):
        """create_schema is the popup to create a schema."""
        return self.page.locator('dialog.create-schema')

    @property
    def create_index(self):
        """create_index is the popup to create an index."""
        return self.page.locator('dialog.create-index')

    def index_column(self, name):
        """index_column is the row of a column in the popup to create an
        index."""
        return self.create_index.locator('.index-columns li').filter(
            has=self.page.locator('.name').get_by_text(name, exact=True))

    @property
    def sidebar_tabs(self):
        """sidebar_tabs are the tabs listed in the sidebar (see titles)."""
        return self.page.locator('details[data-folder^="tabs:"] li > button[name=goto]')

    @property
    def sidebar_tab_rows(self):
        """sidebar_tab_rows are the items of the tabs in the sidebar, the
        active one has the class active."""
        return self.page.locator('details[data-folder^="tabs:"] li')

    def sidebar_tab(self, title):
        return self.page.locator('details[data-folder^="tabs:"]').get_by_role('button', name=title, exact=True)

    @property
    def resizer(self):
        return self.page.locator('.resizer')

    def resize_sidebar(self, width):
        """resize_sidebar drags the resizer so the sidebar is width pixels."""
        box = self.resizer.bounding_box()
        y = box['y'] + 100
        self.page.mouse.move(box['x'] + box['width'] / 2, y)
        self.page.mouse.down()
        self.page.mouse.move(width, y, steps=5)
        self.page.mouse.up()

    @property
    def sidebar_width(self):
        return self.sidebar.bounding_box()['width']

    # The tab bar.

    @property
    def tab_bar(self):
        """tab_bar is each tab, its text is the title then the close button."""
        return self.page.locator('.tabs .tab')

    @property
    def active_tab(self):
        return self.page.locator('.tabs .tab.active')

    def tab(self, title):
        """tab is the button that goes to a tab in the tab bar."""
        return self.page.locator('.tabs').get_by_role('button', name=title, exact=True)

    def new_tab(self):
        self.new_tab_button.click()

    @property
    def new_tab_button(self):
        return self.page.locator('.tabs button.new')

    def close_tab(self, tab):
        """close_tab closes a tab in tab_bar (a locator, such as active_tab)."""
        tab.get_by_role('button', name='×').click()

    # The editor and the result.

    @property
    def editor(self):
        return self.page.locator('.editor textarea')

    @property
    def highlighted(self):
        """highlighted is the colored copy of the SQL under the editor."""
        return self.page.locator('.editor pre')

    def run(self, sql):
        """run replaces the SQL of the active tab and runs it."""
        self.editor.fill(sql)
        self.page.get_by_role('button', name=re.compile('^Run')).click()

    @property
    def tab_catalog(self):
        """tab_catalog is the name of the file that the active tab runs in."""
        return self.page.locator('.actions .catalog')

    @property
    def status(self):
        return self.page.locator('.actions .status')

    @property
    def headers(self):
        """headers are the columns of the result, each is its name then type
        (with NOT NULL if it's known)."""
        return self.page.locator('main th')

    @property
    def rows(self):
        return self.page.locator('main tbody tr')

    def download(self, button):
        """download clicks a button that downloads a file, and returns its name
        and text."""
        with self.page.expect_download() as info:
            button.click()
        download = info.value
        with open(download.path(), newline='') as f:
            return download.suggested_filename, f.read()

    @property
    def vacuum(self):
        """vacuum is a VACUUM tab."""
        return self.page.locator('.vacuum')

    @property
    def vacuum_sql(self):
        """vacuum_sql is the VACUUM shown on a VACUUM tab."""
        return self.page.locator('.vacuum pre.create-sql')

    def vacuum_option(self, name):
        """vacuum_option is the input of an option on a VACUUM tab, by the
        start of its label (such as "ANALYZE", "FULL" or "TIMEOUT")."""
        return self.vacuum.locator('label').filter(has_text=re.compile(r'^\s*' + re.escape(name) + r'\s')).locator('input')

    def vacuum_select(self, name):
        """vacuum_select is the schema or table to choose on a VACUUM tab."""
        return self.vacuum.locator(f'select.vacuum-{name}')

    @property
    def export_command(self):
        """export_command is the command shown on an EXPORT tab."""
        return self.page.locator('.export-command pre')

    def export_option(self, name):
        """export_option is a labelled option on an EXPORT tab."""
        return self.page.locator('.export').get_by_label(name)

    def export_set(self, name, value):
        """export_set fills in an option on an EXPORT tab, and waits for the
        command to be asked for again."""
        self.update_export(lambda: self.export_option(name).fill(value))

    def export_check(self, name, checked=True):
        """export_check sets a checkbox or radio button on an EXPORT tab."""
        self.update_export(lambda: self.export_option(name).set_checked(checked))

    def update_export(self, change):
        """update_export makes a change, and waits for the new command."""
        with self.page.expect_response(lambda r: r.request.method == 'POST' and 'export_command' in (r.request.post_data or '')) as info:
            change()
        info.value.finished()
        expect(self.page.locator('.export')).to_have_attribute('data-updated', re.compile('.'))
        self.page.wait_for_function(
            'text => document.querySelector(".export-command pre").textContent === text',
            arg=info.value.json()['command'])

    @property
    def cells(self):
        return self.page.locator('main td')

    @property
    def error(self):
        return self.page.locator('main .error')

    @property
    def empty(self):
        """empty is the message when there are no tabs or no result yet."""
        return self.page.locator('main .empty')

    def sidebar_tab_close(self, title):
        """sidebar_tab_close is the x that closes a tab in the sidebar, which is
        shown when the tab is hovered."""
        li = self.page.locator('details[data-folder^="tabs:"] li').filter(has=self.page.get_by_role('button', name=title, exact=True))
        li.hover()
        return li.locator('button.close-tab')

    def tab_menu(self, title):
        """tab_menu opens the menu of a tab in the sidebar, and returns it."""
        li = self.page.locator('details[data-folder^="tabs:"] li').filter(has=self.page.get_by_role('button', name=title, exact=True))
        li.hover()
        li.locator('details.menu > summary').click()
        return li.locator('.menu-items')

    # The values of each "?" (see test_params.py).

    def param(self, number):
        """param is the input for a "?", from 1."""
        return self.page.locator(f'.params input[name="param:{number}"]')

    def param_type(self, number):
        """param_type is the select of the type of a "?", from 1."""
        return self.page.locator(f'.params select[name="param_type:{number}"]')

    @property
    def params(self):
        return self.page.locator('.params input')

    # The history (see test_history.py).

    @property
    def history_nav(self):
        """history_nav opens the menu of the only file, and returns its button
        for the history."""
        return self.catalog_menu('db').locator('button.history-nav')

    def catalog_history_nav(self, catalog):
        """catalog_history_nav opens the menu of a file, and returns its button
        for the history."""
        return self.catalog_menu(catalog).get_by_role('button', name=f'Query History of {catalog}', exact=True)

    @property
    def history_search(self):
        return self.page.locator('input.history-search:not(.function-search)')

    def catalog_tabs(self, catalog):
        """catalog_tabs are the tabs of a file in the sidebar."""
        return self.folder(f'tabs:{catalog}').locator('li > button[name=goto]')

    def new_catalog_tab(self, catalog):
        """new_catalog_tab adds a tab to a file from the sidebar."""
        self.page.get_by_role('button', name=f'New tab in {catalog}', exact=True).click()

    @property
    def history_button(self):
        return self.page.locator('button.show-history')

    @property
    def history(self):
        """history is the popup of the queries run in the tab."""
        return self.page.locator('dialog.history')

    @property
    def history_entries(self):
        """history_entries are the queries shown in the popup, the latest
        first."""
        return self.history.locator('li:not([hidden]) button')

    # The functions (see test_functions.py).

    @property
    def functions_button(self):
        return self.page.locator('button.show-functions')

    @property
    def functions(self):
        """functions are the functions shown in the popup that match the
        search."""
        return self.page.locator('dialog.functions .function-list li:not([hidden]) button')

    # Changing the rows of an editable result (see test_edit.py).

    @property
    def editable(self):
        """editable is the result when its rows can be changed."""
        return self.page.locator('main table.editable')

    def cell(self, row, column):
        """cell is the cell of a column (by name) that can be edited, in the
        row (from 0) of the result."""
        return self.rows.nth(row).locator(f'td[data-column="{column}"]')

    @property
    def edit_button(self):
        """edit_button is Edit..., which becomes Cancel edit and then Save X
        changes."""
        return self.page.locator('button.edit')

    @property
    def cancel_edit(self):
        """cancel_edit throws away the changes, when there are any."""
        return self.page.locator('button.cancel-edit')

    @property
    def edit_hint(self):
        """edit_hint says what the special values are while editing."""
        return self.page.locator('.edit-hint')

    def control(self, row, column):
        """control is the input (or select) of a cell that's being edited."""
        return self.cell(row, column).locator('.cell-control')

    def edit(self, row, column, value):
        """edit clicks a cell, enters the value and presses Enter."""
        self.cell(row, column).click()
        self.control(row, column).fill(value)
        self.control(row, column).press('Enter')

    def row_button(self, row):
        """row_button is the button at the start of a row: delete, undo or
        remove."""
        return self.rows.nth(row).locator('td.row-actions button')

    def delete_row(self, row):
        self.row_button(row).click()

    def add_row(self):
        self.page.locator('main tfoot').get_by_role('button', name='+').click()

    @property
    def confirm(self):
        """confirm is the popup with the change to be confirmed."""
        return self.page.locator('dialog.confirm-sql')

    @property
    def confirm_sql(self):
        return self.confirm.locator('pre')

    def run_change(self):
        """run_change confirms the change in the popup."""
        self.confirm.get_by_role('button', name='Run').click()

    @property
    def tab_id(self):
        """tab_id is the reference of the active tab (its catalog and id), to post
        a change directly."""
        return self.page.locator('input[name="tab"]').first.get_attribute('value')

    # A CREATE_TABLE tab (see test_create_table.py).

    @property
    def create_sql(self):
        """create_sql is the CREATE TABLE, which can't be edited."""
        return self.page.locator('pre.create-sql')

    @property
    def table_schema(self):
        return self.page.locator('.create-table .table-schema input')

    @property
    def table_name(self):
        return self.page.locator('.create-table .table-name input')

    @property
    def columns(self):
        """columns are the rows of the columns of the table."""
        return self.page.locator('table.columns tbody tr')

    def column(self, row, field):
        """column is the input of a field (name, type, not_null, primary_key,
        generated, expression or default) of a column."""
        return self.columns.nth(row).locator(f'[data-field="{field}"]')

    def add_column(self):
        self.page.get_by_role('button', name='+ Add column').click()

    @property
    def create_button(self):
        return self.page.get_by_role('button', name='Create table')

    def cancel_create(self):
        self.page.locator('.create-table').get_by_role('button', name='Cancel').click()

    # A VIEW tab (see test_views.py). Its SQL is create_sql, and its schema and
    # name are table_schema and table_name.

    @property
    def view_columns(self):
        return self.page.locator('.create-view .view-columns input')

    @property
    def view_query(self):
        return self.page.locator('.create-view .editor textarea')

    @property
    def view_check(self):
        return self.page.locator('.create-view .view-check select')

    @property
    def view_button(self):
        """view_button is Create view, or Save view for a view that's
        changed."""
        return self.page.locator('.create-view button.create')

    @property
    def discard(self):
        """discard is the popup to confirm closing a CREATE_TABLE tab."""
        return self.page.locator('dialog.discard')

