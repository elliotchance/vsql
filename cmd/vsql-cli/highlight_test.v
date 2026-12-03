module main

fn kw(s string) string {
	return color_keyword + s + color_reset
}

fn str(s string) string {
	return color_string + s + color_reset
}

fn num(s string) string {
	return color_number + s + color_reset
}

fn com(s string) string {
	return color_comment + s + color_reset
}

fn test_highlight_sql_keywords_and_names() {
	assert highlight_sql('select x from t', 0) == '${kw('select')} x ${kw('from')} t'
	// A key word in a longer name, or a quoted name, has no color.
	assert highlight_sql('selected "SELECT" sélect', 0) == 'selected "SELECT" sélect'
	// vsql extensions
	assert highlight_sql('VACUUM', 0) == kw('VACUUM')
}

fn test_highlight_sql_booleans_and_null() {
	assert highlight_sql('true or False or UNKNOWN', 0) == '${color_boolean}true${color_reset} ${kw('or')} ${color_boolean}False${color_reset} ${kw('or')} ${color_boolean}UNKNOWN${color_reset}'
	assert highlight_sql('x is null', 0) == 'x ${kw('is')} ${color_null}null${color_reset}'
	// A longer name has no color.
	assert highlight_sql('nullable true_', 0) == 'nullable true_'
}

fn test_highlight_sql_typed_literals() {
	assert highlight_sql("x'0A1B' X'ff'", 0) == "${color_binary}x'0A1B'${color_reset} ${color_binary}X'ff'${color_reset}"
	// A name x, and a space before the quote, is not a binary literal.
	assert highlight_sql("x X 'a'", 0) == 'x X ${str("'a'")}'
	assert highlight_sql("date '2026-12-02'", 0) == "${color_datetime}date '2026-12-02'${color_reset}"
	assert highlight_sql("TIMESTAMP '2026-12-02 18:30:00'", 0) == "${color_datetime}TIMESTAMP '2026-12-02 18:30:00'${color_reset}"
	assert highlight_sql("INTERVAL '3' DAY", 0) == "${color_datetime}INTERVAL '3'${color_reset} ${kw('DAY')}"
	// A data type is key words. ZONE is not a reserved word, so it has no
	// color.
	assert highlight_sql('AS TIME WITH TIME ZONE', 0) == '${kw('AS')} ${kw('TIME')} ${kw('WITH')} ${kw('TIME')} ZONE'
}

fn test_highlight_sql_strings() {
	assert highlight_sql("values 'it''s'", 0) == '${kw('values')} ${str("'it''s'")}'
	// still being typed
	assert highlight_sql("values 'abc", 0) == '${kw('values')} ${str("'abc")}'
}

fn test_highlight_sql_numbers_and_parameters() {
	assert highlight_sql('1 + 2.5e-3 * .5 - 0xFF', 0) == '${num('1')} + ${num('2.5e-3')} * ${num('.5')} - ${num('0xFF')}'
	assert highlight_sql('? $12', 0) == '${color_parameter}?${color_reset} ${color_parameter}$12${color_reset}'
	assert highlight_sql('x1', 0) == 'x1'
}

fn test_highlight_sql_comments() {
	assert highlight_sql('1 -- select', 0) == '${num('1')} ${com('-- select')}'
	assert highlight_sql('/* select */ 1', 0) == '${com('/* select */')} ${num('1')}'
	assert highlight_sql('/* select', 0) == com('/* select')
}

fn test_highlight_sql_after_lines_before() {
	// A string or comment that is open in the lines before continues.
	assert highlight_sql("values 'a\nb' from", 10) == '${str("b'")} ${kw('from')}'
	assert highlight_sql('/* a\nselect */ 1', 5) == '${com('select */')} ${num('1')}'
	// a line comment ends with its line
	assert highlight_sql('-- a\nselect', 5) == kw('select')
}
