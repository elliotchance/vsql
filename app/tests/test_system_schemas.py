# The system schemas in the sidebar, which can't be changed: they start closed
# and have no menus to change them.

from playwright.sync_api import expect


def test_vsql_schema_is_a_system_schema(ui):
    # The VSQL schema (the functions that vsql has beyond the standard) is built
    # into every catalog, like INFORMATION_SCHEMA, so it starts closed and has no
    # menus to add a table to it, drop it, or change its tables.
    vsql = ui.schema('db', 'VSQL')
    expect(vsql).to_have_count(1)
    expect(vsql).not_to_have_attribute('open', '')
    expect(ui.folder('schema:db.PUBLIC')).to_have_attribute('open', '')
    row = vsql.locator('xpath=..')
    expect(row.locator(':scope > details.menu')).to_have_count(0)
    for name in ['Add table', 'Drop schema', 'Drop table', 'Alter table']:
        expect(row.get_by_role('button', name=name, include_hidden=True)).to_have_count(0)

    # A user schema still has them.
    public = ui.schema('db', 'PUBLIC').locator('xpath=..')
    expect(public.get_by_role('button', name='Drop schema', include_hidden=True)).to_have_count(1)
