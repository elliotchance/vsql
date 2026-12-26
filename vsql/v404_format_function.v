module vsql

import strings

// FORMAT (V404-28) builds a string from a template and any number of
// arguments of any type, like format() of PostgreSQL. It is a variadic
// function (see Func.is_variadic), so compile_format compiles it, like
// CONCAT.
//
// A specifier in the template is:
//
//   % [ position $ ] [ - ] [ width | * | * position $ ] type
//
// The type is s (the value as text), I (an identifier) or L (a literal). %%
// is one %. The rules, and the errors, are the same as PostgreSQL's. But %I
// always quotes, like QUOTE_IDENT, and %L is a literal of the type of the
// value, like QUOTE.

// register_format_func registers FORMAT(TEMPLATE, VARIADIC). vsql calls it
// also with a NULL argument, because %s and %L use a NULL.
fn register_format_func(mut conn Connection) ! {
	varchar := Type{ typ: SQLType.is_varchar }
	conn.register_func(Func{
		name:                 'FORMAT'
		arg_types:            [varchar]
		func:                 func_format
		return_type:          varchar
		called_on_null_input: true
		is_deterministic:     true
		features:             [vsql_format]
		arg_names:            ['TEMPLATE']
		is_variadic:          true
	})!
}

fn compile_format(mut c Compiler, e RoutineInvocation) !BoundExpr {
	if e.args.len == 0 {
		return sqlstate_42883('FORMAT has 0 arguments but needs at least 1 argument')
	}
	if e.distinct || e.filter != none {
		return sqlstate_42601('FORMAT is not an aggregate function')
	}

	// A dynamic parameter argument is a CHARACTER VARYING.
	varchar := Type{ typ: .is_varchar, size: max_character_length }
	mut args := []BoundExpr{}
	for arg in e.args {
		args << c.compile_typed(arg, varchar)!
	}
	if !args[0].typ.typ.is_string() {
		return sqlstate_42883('function does not exist: FORMAT(${args.map(it.typ.str()).join(', ')})')
	}

	if c.conn.flagging {
		c.conn.flag(vsql_format)
	}

	// The length of the result is not known, like REPLACE.
	return bound_expr('FORMAT', Type{ typ: .is_varchar }, args, NoData{},
		eval_format_function)
}

fn eval_format_function(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	mut values := []Value{}
	for i in 0 .. e.args.len {
		values << e.args[i].eval(mut conn, data, params)!
	}

	return func_format(FunctionContext{ conn: conn }, values)
}

// FORMAT(CHARACTER VARYING, VARIADIC) CHARACTER VARYING
//
// The template with each specifier replaced by its argument. A NULL template
// is NULL. An argument that no specifier uses is not an error.
fn func_format(ctx FunctionContext, args []Value) !Value {
	if args[0].is_null {
		return new_null_value(.is_varchar)
	}

	mut conn := unsafe { ctx.conn }
	template := args[0].string_value().runes()
	values := args[1..]
	mut result := strings.new_builder(template.len)
	// next is the index of the argument for a specifier without a position.
	// It is the argument after the last one that was used.
	mut next := 0
	mut i := 0
	for i < template.len {
		if template[i] != `%` {
			result.write_rune(template[i])
			i++
			continue
		}

		i = format_advance(template, i)!
		if template[i] == `%` {
			result.write_rune(`%`)
			i++
			continue
		}

		spec := parse_format_specifier(template, i)!
		i = spec.end
		conversion := template[i]
		i++

		// PostgreSQL checks the type before it reads an argument, so that the
		// error is about the type.
		if conversion !in [`s`, `I`, `L`] {
			// A local, because -autofree does not free the string of a rune in an
			// interpolation.
			specifier := conversion.str()
			return sqlstate_22023('FORMAT: unrecognized type specifier "${specifier}", use %% for a single %')
		}

		mut width := spec.width
		if spec.has_width_argument {
			if spec.width_position > 0 {
				next = spec.width_position - 1
			}
			if next >= values.len {
				return format_too_few_arguments()
			}
			// A reference, because -autofree frees the value of
			// "x := a[i] or { ... }", and values owns the value.
			width_value := unsafe { &values[next] }
			next++
			width = format_width(mut conn, *width_value)!
		}

		if spec.position > 0 {
			next = spec.position - 1
		}
		if next >= values.len {
			return format_too_few_arguments()
		}
		// A reference, because -autofree frees a copy, and values owns the
		// value.
		value := unsafe { &values[next] }
		next++

		text := format_conversion(conversion, *value)!
		write_format_padded(mut result, text, width, spec.left_align)!
	}

	s := result.str()
	if s.len_utf8() > max_character_length {
		return sqlstate_22001(new_type('CHARACTER VARYING', max_character_length, 0))
	}

	return new_varchar_value(s)
}

// FormatSpecifier is a specifier of FORMAT, without its type. position and
// width_position are from 1, or 0 when there is none.
struct FormatSpecifier {
	position           int
	left_align         bool
	width              i64
	has_width_argument bool
	width_position     int
	// end is the index of the type, after the specifier.
	end int
}

// parse_format_specifier reads the specifier that starts at i (after the %).
// A number that is not followed by $ is the width, and then there is no flag.
// There is always a character after the specifier, else it is an error.
fn parse_format_specifier(template []rune, start int) !FormatSpecifier {
	mut i := start
	mut position := 0
	mut width := i64(0)
	first, n := parse_format_digits(template, i)!
	if first != i {
		if template[first] != `$` {
			return FormatSpecifier{
				width: n
				end:   first
			}
		}
		position = check_format_position(n)!
		i = format_advance(template, first)!
	}

	mut left_align := false
	for template[i] == `-` {
		left_align = true
		i = format_advance(template, i)!
	}

	mut has_width_argument := false
	mut width_position := 0
	if template[i] == `*` {
		has_width_argument = true
		i = format_advance(template, i)!
		end, wn := parse_format_digits(template, i)!
		if end != i {
			if template[end] != `$` {
				return sqlstate_22023('FORMAT: the position of a width argument must end with "$"')
			}
			width_position = check_format_position(wn)!
			i = format_advance(template, end)!
		}
	} else {
		i, width = parse_format_digits(template, i)!
	}

	return FormatSpecifier{
		position:           position
		left_align:         left_align
		width:              width
		has_width_argument: has_width_argument
		width_position:     width_position
		end:                i
	}
}

// parse_format_digits reads the digits from i. It returns the index after
// them (i when there is none) and their value. The value must fit in an
// INTEGER, like PostgreSQL.
fn parse_format_digits(template []rune, start int) !(int, i64) {
	mut i := start
	mut n := i64(0)
	for template[i] >= `0` && template[i] <= `9` {
		n = n * 10 + i64(template[i] - `0`)
		if n > max_i32 {
			return sqlstate_22003()
		}
		i = format_advance(template, i)!
	}

	return i, n
}

// check_format_position returns a position, which counts the arguments after
// the template from 1.
fn check_format_position(n i64) !int {
	if n == 0 {
		return sqlstate_22023('FORMAT: the arguments are numbered from 1, not 0')
	}

	return int(n)
}

// format_advance returns the index after i. The template must not end in a
// specifier.
fn format_advance(template []rune, i int) !int {
	if i + 1 >= template.len {
		return sqlstate_22023('FORMAT: unterminated type specifier, use %% for a single %')
	}

	return i + 1
}

fn format_too_few_arguments() IError {
	return sqlstate_22023('FORMAT: too few arguments')
}

// format_width is the width from an argument (for *). A NULL is 0. A
// character string is cast to an integer.
fn format_width(mut conn Connection, v Value) !i64 {
	if v.is_null {
		return 0
	}
	if v.typ.typ in [.is_smallint, .is_integer, .is_bigint] {
		return v.int_value()
	}
	if v.typ.typ.is_string() {
		return cast_specification(mut conn, v, Type{ typ: .is_bigint })!.int_value()
	}

	return sqlstate_22023('FORMAT: a width must be an integer, not ${v.typ}')
}

// format_conversion is the text of v for the type of a specifier:
//
// - s is the value as text, as vsql shows it (see Value.str). This is
//   PostgreSQL's text: a datetime or interval has no keyword (unlike a CAST),
//   and a binary string is hexadecimal digits. A NULL is an empty string.
// - I is the text as a delimited identifier, like QUOTE_IDENT. A NULL is an
//   error.
// - L is a literal, like QUOTE. A NULL is the word NULL.
fn format_conversion(conversion rune, v Value) !string {
	if conversion == `L` {
		return v.literal()
	}

	if v.is_null {
		if conversion == `I` {
			return sqlstate_22004('FORMAT: an identifier cannot be NULL')
		}

		return ''
	}

	if conversion == `I` {
		return quote_identifier_text('FORMAT', v.str())
	}

	return v.str()
}

// write_format_padded writes text with spaces before it, or after it for a
// left_align or a negative width, so that it has at least width characters.
fn write_format_padded(mut result strings.Builder, text string, width i64, left_align bool) ! {
	size := if width < 0 { -width } else { width }
	if size > max_character_length {
		return sqlstate_22001(new_type('CHARACTER VARYING', max_character_length, 0))
	}

	padding := ' '.repeat(int(size) - text.len_utf8())
	if left_align || width < 0 {
		result.write_string(text)
		result.write_string(padding)
	} else {
		result.write_string(padding)
		result.write_string(text)
	}
}
