module main

import os
import vsql

// The colors that vsql adds (unless -no-color or NO_COLOR), as ANSI codes, so
// they follow the colors of the terminal's theme. Each family of types has one
// color (see value_color). A NULL, a notice and the frame (such as the lines
// of a table) are all gray, because they are not data. The start of a message
// (such as "Error 42601:") is never in a table.
const color_string = '\x1b[32m' // green
const color_number = '\x1b[36m' // cyan
const color_datetime = '\x1b[33m' // yellow (also intervals)
const color_boolean = '\x1b[35m' // magenta
const color_binary = '\x1b[34m' // blue, not bold
const color_null = '\x1b[90m' // gray
const color_column_name = '\x1b[1m' // bold
const color_frame = '\x1b[90m' // gray: the prompt and the lines of a table
const color_error = '\x1b[31m' // red: the start of an error, "Error 42601:"
const color_warning = '\x1b[33m' // yellow: the start of a warning
const color_notice = '\x1b[90m' // gray: the start of a notice
const color_reset = '\x1b[0m'

// no_color_env is true when the NO_COLOR environment variable is set and is
// not empty (see https://no-color.org). Then vsql adds no colors, the same as
// with -no-color.
fn no_color_env() bool {
	return os.getenv('NO_COLOR') != ''
}

// can_color_output is true when vsql can add colors to the output: the output
// is a terminal that can show colors. vsql does not add colors on Windows.
fn can_color_output() bool {
	$if windows {
		return false
	}
	return os.is_atty(1) > 0 && os.getenv('TERM') != 'dumb'
}

// value_color is the color of a value in a table that has colors:
//
// - A NULL is gray. Thus, it is different from a string such as 'NULL'.
// - A number is cyan.
// - A character string is green.
// - A boolean (TRUE, FALSE or UNKNOWN) is magenta.
// - A date, time, timestamp or interval is yellow.
// - A binary string is blue (not bold).
fn value_color(value vsql.Value) string {
	if value.is_null {
		return color_null
	}
	return match value.typ.typ {
		.is_smallint, .is_integer, .is_bigint, .is_real, .is_double_precision, .is_numeric,
		.is_decimal, .is_decfloat {
			color_number
		}
		.is_character, .is_varchar, .is_clob {
			color_string
		}
		.is_boolean {
			color_boolean
		}
		.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone, .is_interval_year_month,
		.is_interval_day_time {
			color_datetime
		}
		.is_binary, .is_varbinary, .is_blob {
			color_binary
		}
		else {
			''
		}
	}
}
