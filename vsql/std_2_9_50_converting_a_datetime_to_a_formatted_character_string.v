module vsql

import strings

// ISO/IEC 9075-2:2023, 9.50, Converting a datetime to a formatted character string
//
// CAST(datetime AS character string FORMAT template).

// check_format_target makes sure that vsql can format a datetime of type from
// as the character string type to. The type must have space for the minimum
// template length. But vsql formats each field with its maximum field length.
// Thus a value can be longer than a VARCHAR, and then the CAST fails
// (22001).
//
// ISO/IEC 9075-2:2023, 9.50, Converting a datetime to a formatted character string, Syntax Rules, 2 and 3
fn (t DatetimeTemplate) check_format_target(from Type, to Type) ! {
	t.check_type(from)!
	if to.size < t.min_template_length() {
		return template_error(t.text, '${to} is shorter than the template (${t.min_template_length()})')
	}
}

// format_datetime is the datetime v formatted with the template. The second
// is truncated to the fractional precision of the template (IA074).
//
// ISO/IEC 9075-2:2023, 9.50, Converting a datetime to a formatted character string, General Rules
fn (t DatetimeTemplate) format_datetime(v Time) string {
	dt := v.t
	fp := t.fractional_precision()
	// The nanoseconds as 9 digits, so the first fp digits are the fraction of
	// RSEC.
	nanos := '${dt.nanosecond:09}'

	mut sb := strings.new_builder(t.max_template_length())
	for part in t.parts {
		match part.kind {
			.delimiter {
				sb.write_string(part.text)
			}
			.year, .rounded_year {
				year := '${dt.year:04}'
				sb.write_string(year[year.len - part.text.len..])
			}
			.month {
				write_zpad(mut sb, dt.month, 2)
			}
			.day_of_month {
				write_zpad(mut sb, dt.day, 2)
			}
			.day_of_year {
				write_zpad(mut sb, dt.year_day(), 3)
			}
			.hour_12 {
				hour := if dt.hour == 0 {
					12
				} else if dt.hour > 12 {
					dt.hour - 12
				} else {
					dt.hour
				}
				write_zpad(mut sb, hour, 2)
			}
			.hour_24 {
				write_zpad(mut sb, dt.hour, 2)
			}
			.minute {
				write_zpad(mut sb, dt.minute, 2)
			}
			.second_of_minute {
				write_zpad(mut sb, dt.second, 2)
			}
			.second_of_day {
				write_zpad(mut sb, dt.hour * 3600 + dt.minute * 60 + dt.second, 5)
			}
			.fraction {
				sb.write_string(nanos[..fp])
			}
			.am_pm {
				sb.write_string(if dt.hour < 12 { 'A.M.' } else { 'P.M.' })
			}
			.time_zone_hour {
				sign := if v.time_zone < 0 { '-' } else { '+' }
				sb.write_string(sign)
				write_zpad(mut sb, int_abs(v.time_zone) / 60, 2)
			}
			.time_zone_minute {
				write_zpad(mut sb, int_abs(v.time_zone) % 60, 2)
			}
		}
	}

	return builder_string(mut sb)
}

fn int_abs(n int) int {
	return if n < 0 { -n } else { n }
}
