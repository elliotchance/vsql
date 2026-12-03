# Adding a CHECK, UNIQUE or FOREIGN KEY constraint from the menu of a table.

from playwright.sync_api import expect

from conftest import cli
from pages import AppPage


def add_constraint(ui, table, catalog='db', schema='PUBLIC'):
    """add_constraint opens the popup to add a constraint to a table, and
    returns it."""
    ui.table_menu(table, catalog, schema).get_by_role('button', name='Add constraint').click()
    dialog = ui.page.locator('dialog.add-constraint')
    expect(dialog).to_be_visible()
    return dialog


def column(dialog, name, referenced=False):
    """column is the checkbox of a column (or a referenced column of a FOREIGN
    KEY) in the popup."""
    fieldset = '.constraint-referenced' if referenced else '.constraint-columns'
    return dialog.locator(f'{fieldset} li').filter(
        has=dialog.page.locator('.name').get_by_text(name, exact=True)).locator('input')


def constraints(db_file):
    """constraints are the names and types of the constraints of the tables in
    PUBLIC, other than NOT NULL."""
    output = cli(db_file, "SELECT constraint_name || ' ' || constraint_type AS c FROM information_schema.table_constraints WHERE table_schema = 'PUBLIC' ORDER BY constraint_name;")
    return [line.strip() for line in output.splitlines()]


def test_add_check(page, db_file, start_app):
    # A CHECK has an expression, and the name can be left out.
    cli(db_file, 'CREATE TABLE t (a INT, "b c" INT);')
    ui = AppPage(page, start_app(db_file))
    dialog = add_constraint(ui, 'T')
    expect(dialog.locator('.confirm-file')).to_have_text('db')
    expect(dialog.locator('.constraint-type select')).to_have_value('CHECK')
    expect(dialog.locator('.constraint-columns')).to_be_hidden()
    expect(dialog.locator('.constraint-references')).to_be_hidden()
    expect(dialog.get_by_role('button', name='Add constraint')).to_be_disabled()

    dialog.locator('.constraint-check input').fill('a > 0')
    expect(dialog.locator('pre')).to_have_text('ALTER TABLE PUBLIC.T ADD CHECK (a > 0)')
    expect(dialog.locator('pre .kw').first).to_have_text('ALTER')
    dialog.locator('.constraint-name input').fill('positive')
    expect(dialog.locator('pre')).to_have_text('ALTER TABLE PUBLIC.T ADD CONSTRAINT POSITIVE CHECK (a > 0)')
    dialog.get_by_role('button', name='Add constraint').click()
    expect(dialog).not_to_be_visible()
    expect(ui.error).to_have_count(0)
    assert 'POSITIVE CHECK' in constraints(db_file)
    assert 'CHECK' in cli(db_file, 'INSERT INTO t (a) VALUES (-1);')

    # Each time it's opened it starts again. Cancel doesn't add it, and an
    # error (such as a name that's already used) is shown.
    dialog = add_constraint(ui, 'T')
    expect(dialog.locator('.constraint-name input')).to_have_value('')
    expect(dialog.locator('.constraint-check input')).to_have_value('')
    dialog.locator('.constraint-check input').fill('a < 10')
    dialog.get_by_role('button', name='Cancel').click()
    expect(dialog).not_to_be_visible()

    dialog = add_constraint(ui, 'T')
    dialog.locator('.constraint-name input').fill('positive')
    dialog.locator('.constraint-check input').fill('a < 10')
    dialog.get_by_role('button', name='Add constraint').click()
    expect(ui.error).to_contain_text('POSITIVE')
    assert len([c for c in constraints(db_file) if c.endswith(' CHECK') and 'IS NOT NULL' not in c]) == 1


def test_add_unique(page, db_file, start_app):
    # The columns of a UNIQUE are in the order they're chosen, and the
    # constraint is shown in the sidebar.
    cli(db_file, 'CREATE TABLE t (a INT, "b c" INT, "order" INT);')
    ui = AppPage(page, start_app(db_file))
    dialog = add_constraint(ui, 'T')
    dialog.locator('.constraint-type select').select_option('UNIQUE')
    expect(dialog.locator('.constraint-check')).to_be_hidden()
    expect(dialog.locator('.constraint-columns .name')).to_have_text(['A', 'b c', 'order'])
    expect(dialog.locator('.constraint-on-delete')).to_be_hidden()
    expect(dialog.get_by_role('button', name='Add constraint')).to_be_disabled()
    column(dialog, 'order').check()
    column(dialog, 'b c').check()
    expect(dialog.locator('.constraint-columns .position')).to_have_text(['', '2', '1'])
    expect(dialog.locator('pre')).to_have_text('ALTER TABLE PUBLIC.T ADD UNIQUE ("order", "b c")')
    dialog.locator('.constraint-name input').fill('t_unique')
    dialog.get_by_role('button', name='Add constraint').click()
    expect(dialog).not_to_be_visible()
    expect(ui.error).to_have_count(0)
    assert 'T_UNIQUE UNIQUE' in constraints(db_file)
    ui.open_table_fields('T')
    expect(ui.table_fields('T').locator('li.constraint .name')).to_have_text(['T_UNIQUE'])


def test_add_foreign_key(page, db_file, start_app):
    # A FOREIGN KEY references a table of the same file (in any schema, the
    # table itself by default), and its columns or its PRIMARY KEY. NO ACTION
    # is left out.
    cli(db_file, 'CREATE TABLE p (id INT PRIMARY KEY, code INT NOT NULL UNIQUE); CREATE TABLE c (id INT, p_code INT); INSERT INTO c VALUES (1, NULL); CREATE SCHEMA s; CREATE TABLE s.q (x INT PRIMARY KEY);')
    ui = AppPage(page, start_app(db_file))
    dialog = add_constraint(ui, 'C')
    dialog.locator('.constraint-type select').select_option('FOREIGN KEY')
    references = dialog.locator('.constraint-references select')
    expect(references.locator('option', has_text='S.Q')).to_have_count(1)
    options = references.locator('option').all_text_contents()
    assert options == sorted(options)
    assert {'PUBLIC.C', 'PUBLIC.P', 'S.Q'} <= set(options)
    assert not [option for option in options if option.startswith(('INFORMATION_SCHEMA.', 'VSQL_APP.'))]
    expect(references).to_have_value('PUBLIC.C')
    references.select_option('PUBLIC.P')
    expect(dialog.locator('.constraint-referenced .name')).to_have_text(['ID', 'CODE'])
    column(dialog, 'P_CODE').check()
    expect(dialog.locator('pre')).to_have_text('ALTER TABLE PUBLIC.C ADD FOREIGN KEY (P_CODE) REFERENCES PUBLIC.P')
    column(dialog, 'CODE', referenced=True).check()
    dialog.locator('.constraint-on-delete select').select_option('CASCADE')
    dialog.locator('.constraint-on-update select').select_option('SET NULL')
    dialog.locator('.constraint-name input').fill('fk')
    expect(dialog.locator('pre')).to_have_text('ALTER TABLE PUBLIC.C ADD CONSTRAINT FK FOREIGN KEY (P_CODE) REFERENCES PUBLIC.P (CODE) ON DELETE CASCADE ON UPDATE SET NULL')
    dialog.get_by_role('button', name='Add constraint').click()
    expect(dialog).not_to_be_visible()
    expect(ui.error).to_have_count(0)
    assert 'FK SET NULL CASCADE' in cli(db_file, "SELECT constraint_name || ' ' || update_rule || ' ' || delete_rule AS r FROM information_schema.referential_constraints;")

    # Choosing another table changes the referenced columns. A FOREIGN KEY
    # that can't be added (a missing parent row) shows the error.
    dialog = add_constraint(ui, 'C')
    dialog.locator('.constraint-type select').select_option('FOREIGN KEY')
    references.select_option('S.Q')
    expect(dialog.locator('.constraint-referenced .name')).to_have_text(['X'])
    column(dialog, 'ID').check()
    expect(dialog.locator('pre')).to_have_text('ALTER TABLE PUBLIC.C ADD FOREIGN KEY (ID) REFERENCES S.Q')
    dialog.get_by_role('button', name='Add constraint').click()
    expect(ui.error).to_contain_text('foreign key')


def test_add_constraint_catalogs(page, db_file, make_file, start_app):
    # With more than one catalog, the constraint is added in the catalog of
    # the table, and only its tables can be referenced.
    other_file = make_file('other.vsql', 'CREATE TABLE t (x INT); CREATE TABLE u (y INT);')
    cli(db_file, 'CREATE TABLE t (x INT);')
    ui = AppPage(page, start_app(db_file, other_file))
    dialog = add_constraint(ui, 'T', catalog='other')
    expect(dialog.locator('.confirm-file')).to_have_text('other')
    dialog.locator('.constraint-type select').select_option('FOREIGN KEY')
    expect(dialog.locator('.constraint-references option', has_text='PUBLIC.U')).to_have_count(1)
    dialog.locator('.constraint-type select').select_option('UNIQUE')
    column(dialog, 'X').check()
    dialog.get_by_role('button', name='Add constraint').click()
    expect(dialog).not_to_be_visible()
    assert [c for c in constraints(other_file) if c.endswith(' UNIQUE')]
    assert not [c for c in constraints(db_file) if c.startswith('T_') and c.endswith(' UNIQUE')]
