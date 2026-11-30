module vsql

// ISO/IEC 9075-2:2023, 11.5, <default clause>
//
// Specify the default for a column, domain, or attribute.

type DefaultOption = CurrentCatalog
	| CurrentSchema
	| DatetimeValueFunction
	| NullSpecification
	| Value

// DefaultClause is a <default clause>. text is its <default option> as it was
// written, which is how it's shown by the INFORMATION_SCHEMA and stored in the
// file (see Column.default_text).
struct DefaultClause {
	option DefaultOption
	text   string
}

// str returns the SQL for the default, after it's been parsed.
fn (o DefaultOption) str() string {
	return match o {
		CurrentCatalog { 'CURRENT_CATALOG' }
		CurrentSchema { 'CURRENT_SCHEMA' }
		DatetimeValueFunction { o.pstr(map[string]Value{}) }
		NullSpecification { 'NULL' }
		Value { o.literal() }
	}
}

fn (o DefaultOption) compile(mut c Compiler) !CompileResult {
	match o {
		CurrentCatalog, CurrentSchema {
			return GeneralValueSpecification(o).compile(mut c)!
		}
		DatetimeValueFunction, NullSpecification, Value {
			return o.compile(mut c)!
		}
	}
}

// check_default_clause returns an error if the default of the column doesn't
// suit the type of the column. A datetime value function (such as
// CURRENT_DATE), CURRENT_CATALOG and CURRENT_SCHEMA aren't evaluated until the
// default is used, so they're only checked by their type. CURRENT_CATALOG and
// CURRENT_SCHEMA need a character string of at least 128 characters, or one
// without a length, which is the maximum. The fractional seconds precision of a
// datetime value function doesn't have to be the same, since the value is
// assigned to the column.
//
// ISO/IEC 9075-2:2023, 11.5, <default clause>, Syntax Rules, 4.b and 4.d
fn check_default_clause(mut conn Connection, column Column) ! {
	default_value := column.default_value or { return }
	mut c := Compiler{
		conn:      conn
		params:    map[string]Value{}
		null_type: column.typ
	}
	typ := default_value.compile(mut c)!.typ

	is_valid := match default_value {
		CurrentCatalog, CurrentSchema {
			column.typ.typ.is_string() && (column.typ.size == 0 || column.typ.size >= 128)
		}
		DatetimeValueFunction {
			typ.typ == column.typ.typ
		}
		NullSpecification {
			true
		}
		Value {
			is_valid_default_literal(mut conn, default_value, column.typ)
		}
	}

	if !is_valid {
		return sqlstate_42601('DEFAULT ${*default_value} is not valid for column ${column.name.sub_entity_name} ${column.typ}')
	}
}

// is_valid_default_literal is true if a literal can be the default of a column
// of type t. It's stricter than storing the value: a number can't be the
// default of a character string, an exact numeric can't have an approximate
// default or lose any significant digits, and a datetime must have the same
// fields and time zone fields, and can't have more fractional seconds than the
// column. A binary string column must have a binary string literal that isn't
// longer than its length. An interval must have the same interval qualifier,
// including its precisions.
//
// ISO/IEC 9075-2:2023, 11.5, <default clause>, Syntax Rules, 4.a
// ISO/IEC 9075-2:2023, 11.5, <default clause>, Syntax Rules, 4.a.ii
// ISO/IEC 9075-2:2023, 11.5, <default clause>, Syntax Rules, 4.a.vi
fn is_valid_default_literal(mut conn Connection, v Value, t Type) bool {
	return match t.typ {
		.is_boolean {
			v.typ.typ == .is_boolean
		}
		.is_character, .is_varchar {
			v.typ.typ.is_string() && (t.size == 0 || v.string_value().runes().len <= t.size)
		}
		.is_real, .is_double_precision {
			v.typ.typ.is_number()
		}
		.is_smallint, .is_integer, .is_bigint, .is_decimal, .is_numeric {
			v.typ.typ.is_number() && v.typ.typ !in [.is_real, .is_double_precision]
				&& keeps_significant_digits(mut conn, v, t)
		}
		.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			v.typ.typ == t.typ && v.typ.size <= t.size
		}
		.is_clob {
			v.typ.typ.is_string()
		}
		.is_binary, .is_varbinary, .is_blob {
			v.typ.typ.is_binary_string() && (t.size == 0 || v.string_value().len <= t.size)
		}
		.is_decfloat {
			v.typ.typ.is_number() || v.typ.typ == .is_decfloat
		}
		.is_interval_year_month, .is_interval_day_time {
			// The size and scale hold the whole interval qualifier.
			v.typ.typ == t.typ && v.typ.size == t.size && v.typ.scale == t.scale
		}
	}
}

// keeps_significant_digits is true if the exact number v can be stored as type
// t without losing any significant digits. For example, 1.50 can be a
// NUMERIC(3, 1), but 1.5 can't be an INTEGER and 100000 can't be a SMALLINT.
fn keeps_significant_digits(mut conn Connection, v Value, t Type) bool {
	stored := cast(mut conn, '', v, t) or { return false }

	return compare(conn, v, stored) or { return false } == .is_equal
}

// default_clause is a <default clause>, with the text of its <default option>
// as it was written (see Column.default_text).
fn (mut p Parser) default_clause() !DefaultClause {
	p.expect(token_default)!
	first := p.pos
	option := p.default_option()!

	return DefaultClause{
		option: option
		text:   p.written_text(first, p.pos - 1)
	}
}

// default_option is a <default option>.
fn (mut p Parser) default_option() !DefaultOption {
	token := p.peek()
	if is_datetime_value_function(token) {
		return DefaultOption(p.datetime_value_function()!)
	}
	match token {
		token_current_catalog {
			p.pos++
			p.flag('F762')
			return DefaultOption(CurrentCatalog{})
		}
		token_current_schema {
			p.pos++
			p.flag('F763')
			return DefaultOption(CurrentSchema{})
		}
		token_null {
			p.pos++
			return DefaultOption(NullSpecification{})
		}
		else {
			return DefaultOption(p.literal()!)
		}
	}
}
