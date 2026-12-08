# The functions of a file (from VSQL.FUNCTIONS and FUNCTION_PARAMETERS),
# in a popup of a query tab, which can be searched and put in the editor.

import re

from playwright.sync_api import expect


def test_functions_popup(ui):
    # The Functions button of a query tab opens a popup of its functions, ready
    # to search. They're not in the menu of the file.
    ui.new_tab()
    sql = ui.editor.input_value()
    expect(ui.catalog_menu('db').get_by_role('button', name='Functions')).to_have_count(0)
    ui.functions_button.click()
    expect(ui.page.locator('dialog.functions')).to_be_visible()
    expect(ui.page.locator('input.function-search')).to_be_focused()
    cbrt = ui.functions.filter(has_text=re.compile(r'^CBRT\(X DOUBLE PRECISION\)'))
    expect(cbrt.locator('pre')).to_have_text('CBRT(X DOUBLE PRECISION)')
    expect(cbrt.locator('.meta')).to_have_text('Exponent and Logarithm · Returns DOUBLE PRECISION')
    expect(cbrt.locator('.description')).to_have_text('Cube root')
    expect(cbrt).to_have_attribute('title', re.compile(r'^Cube root\. Unlike SQRT, the argument can be negative'))

    # All has how many functions there are (not overloads), and the title
    # doesn't. The standard functions are there too, and a function that's part
    # of the grammar (such as SUBSTRING) is only its name.
    expect(ui.page.locator('select.function-category option').first).to_have_text(re.compile(r'^All \((1[6-9]\d|[2-9]\d\d)\)$'))
    expect(ui.page.locator('dialog.functions .history-header strong')).to_have_text('Functions')
    expect(ui.functions.filter(has_text=re.compile(r'^UPPER\('))).not_to_have_count(0)
    expect(ui.functions.filter(has_text=re.compile(r'^SUBSTRING(?!_)'))).to_have_count(1)
    expect(ui.functions.filter(has_text=re.compile(r'^SUBSTRING(?!_)')).locator('pre')).to_have_text('SUBSTRING')
    expect(cbrt.locator('pre .kw')).to_have_text(['DOUBLE', 'PRECISION'])

    # A function that isn't deterministic says so, and the rest of the arguments
    # of a variadic function are "...".
    now = ui.functions.filter(has_text=re.compile(r'^NOW\(\)'))
    expect(now.locator('.meta')).to_have_text('Date and Time · Returns TIMESTAMP WITH TIME ZONE · Not deterministic')
    expect(ui.functions.filter(has_text=re.compile(r'^CONCAT_WS\(')).locator('pre')).to_have_text(
        'CONCAT_WS(SEPARATOR CHARACTER VARYING, ...)')

    # It can be closed without changing the editor.
    ui.page.locator('dialog.functions .close').click()
    expect(ui.page.locator('dialog.functions')).to_be_hidden()
    expect(ui.editor).to_have_value(sql)


def test_insert_function(ui):
    # Choosing a function puts an empty call to it where the cursor is, with the
    # cursor after its "(" to type the arguments. It's not run.
    ui.new_tab()
    ui.editor.fill('SELECT  FROM t')
    ui.editor.evaluate('e => e.setSelectionRange(7, 7)')
    ui.functions_button.click()
    ui.functions.filter(has_text=re.compile(r'^CBRT\(X DOUBLE PRECISION\)')).click()
    expect(ui.page.locator('dialog.functions')).to_be_hidden()
    expect(ui.editor).to_have_value('SELECT CBRT() FROM t')
    expect(ui.editor).to_be_focused()
    assert ui.editor.evaluate('e => [e.selectionStart, e.selectionEnd]') == [12, 12]
    expect(ui.empty).to_have_text('Run to see the result.')
    ui.page.keyboard.type('27')
    expect(ui.editor).to_have_value('SELECT CBRT(27) FROM t')
    expect(ui.page.locator('.params')).to_be_hidden()

    # It replaces what's selected, also for a variadic function.
    ui.editor.fill('SELECT x')
    ui.editor.evaluate('e => e.setSelectionRange(7, 8)')
    ui.functions_button.click()
    ui.functions.filter(has_text=re.compile(r'^CONCAT\(')).click()
    expect(ui.editor).to_have_value('SELECT CONCAT()')
    assert ui.editor.evaluate('e => [e.selectionStart, e.selectionEnd]') == [14, 14]

    # A standard function's name is a key word, so it isn't quoted, and a
    # function that's part of the grammar (such as CURRENT_DATE) is only its
    # name, with the cursor after it.
    ui.editor.fill('SELECT ')
    ui.editor.evaluate('e => e.setSelectionRange(7, 7)')
    ui.functions_button.click()
    ui.functions.filter(has_text=re.compile(r'^CURRENT_DATE')).click()
    expect(ui.editor).to_have_value('SELECT CURRENT_DATE')
    assert ui.editor.evaluate('e => [e.selectionStart, e.selectionEnd]') == [19, 19]
    ui.editor.evaluate('e => e.setSelectionRange(7, 7)')
    ui.functions_button.click()
    ui.functions.filter(has_text=re.compile(r'^UPPER\(')).first.click()
    expect(ui.editor).to_have_value('SELECT UPPER()CURRENT_DATE')


def test_search(ui):
    # The functions are searched as it's typed, in the signature, the return
    # type, the category and the descriptions, ignoring case, and the count of
    # All is of the functions that are shown. The search is empty each time it's
    # opened.
    ui.new_tab()
    ui.functions_button.click()
    search = ui.page.locator('input.function-search')
    no_match = ui.page.locator('dialog.functions .no-match')
    expect(no_match).to_be_hidden()

    search.fill('inverse hyperbolic cosine')
    expect(ui.functions.locator('pre')).to_have_text(['ACOSH(X DOUBLE PRECISION)', 'ACOSH(X DECFLOAT)'])
    expect(ui.page.locator('select.function-category option').first).to_have_text('All (1)')
    search.fill('trigonometric')
    expect(ui.functions.filter(has_text=re.compile(r'^COS\('))).not_to_have_count(0)
    search.fill('not deterministic')
    expect(ui.functions.filter(has_text=re.compile(r'^NOW\(\)'))).to_have_count(1)
    expect(ui.functions.filter(has_text=re.compile(r'^CBRT\('))).to_have_count(0)
    search.fill('missing')
    expect(ui.functions).to_have_count(0)
    expect(no_match).to_have_text('No functions match.')
    expect(no_match).to_be_visible()

    # A category (with All first, then the categories in order, each with how
    # many functions it has) also filters them, with the search.
    category = ui.page.locator('select.function-category')
    expect(category.locator('option').first).to_have_text('All (0)')
    search.fill('')
    expect(category.locator('option').first).to_have_text(re.compile(r'^All \((1[6-9]\d|[2-9]\d\d)\)$'))
    expect(category.locator('option[value="Rounding"]')).to_have_text('Rounding (7)')
    expect(category).to_have_value('')
    category.select_option('Rounding')
    expect(ui.functions.filter(has_text=re.compile(r'^CEIL\('))).not_to_have_count(0)
    expect(ui.functions.filter(has_text=re.compile(r'^CBRT\('))).to_have_count(0)
    search.fill('down')
    expect(ui.functions.filter(has_text=re.compile(r'^CEIL\('))).to_have_count(0)
    # The count of each category (and All) is of the functions that have the
    # text of the search.
    expect(category.locator('option[value="Rounding"]')).to_have_text(re.compile(r'^Rounding \([1-6]\)$'))
    expect(category.locator('option').first).to_have_text(re.compile(r'^All \(\d+\)$'))
    expect(category.locator('option[value="UUID"]')).to_have_text('UUID (0)')
    expect(ui.functions.filter(has_text=re.compile(r'^FLOOR\('))).not_to_have_count(0)
    category.select_option('')
    expect(ui.functions.filter(has_text=re.compile(r'^CBRT\('))).to_have_count(0)

    # Both are reset each time it's opened.
    ui.page.locator('dialog.functions .close').click()
    ui.functions_button.click()
    expect(category).to_have_value('')
    expect(search).to_have_value('')
    expect(no_match).to_be_hidden()
    expect(ui.functions.filter(has_text=re.compile(r'^CBRT\('))).not_to_have_count(0)

