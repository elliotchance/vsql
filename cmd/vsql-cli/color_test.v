module main

import vsql

fn test_value_color() {
	assert value_color(vsql.new_integer_value(3)) == color_number
	assert value_color(vsql.new_double_precision_value(1.5)) == color_number
	assert value_color(vsql.new_numeric_value('2.25')) == color_number
	assert value_color(vsql.new_varchar_value('NULL')) == color_string
	assert value_color(vsql.new_boolean_value(true)) == color_boolean
	assert value_color(vsql.new_binary_value([u8(1), 2])) == color_binary
	assert value_color(vsql.new_unknown_value()) == color_null
	assert value_color(vsql.new_null_value(.is_integer)) == color_null
	assert value_color(vsql.new_date_value('2026-12-02')!) == color_datetime
	assert value_color(vsql.new_null_value(.is_date)) == color_null
}

fn test_error_heading() {
	assert error_heading('Error 42601:', true) == color_error + 'Error 42601:' + color_reset
	assert error_heading('ERROR:', true) == color_error + 'ERROR:' + color_reset
	assert error_heading('Error 42601:', false) == 'Error 42601:'
	assert error_heading('Warning 01004:', true) == color_warning + 'Warning 01004:' + color_reset
	assert error_heading('Notice 02000:', true) == color_notice + 'Notice 02000:' + color_reset
	assert error_heading('Notice 02000:', false) == 'Notice 02000:'
}

fn test_table_line_colors() {
	// The color is only on the text, so that the columns still line up.
	widths := [6, 5]
	right_align := [false, true]
	assert table_line(['Bagel', '2.25'], ['', ''], widths, right_align, ' | ') == 'Bagel  |  2.25'
	assert table_line(['Bagel', '2.25'], [color_string, color_number], widths, right_align,
		' | ') == '${color_string}Bagel${color_reset}  |  ${color_number}2.25${color_reset}'
	gray_line := color_frame + ' | ' + color_reset
	assert table_line(['Bagel', '2.25'], ['', ''], widths, right_align, gray_line) == 'Bagel ${gray_line} 2.25'
}
