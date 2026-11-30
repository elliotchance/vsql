// ISO/IEC 9075-2:2023, 10.1, <interval qualifier>

module vsql

// interval_qualifier is an <interval qualifier>: a single field, or a range of
// fields with TO.
fn (mut p Parser) interval_qualifier() !IntervalQualifier {
	if p.accept(token_second) {
		if !p.accept(token_operator_left_paren) {
			return parse_interval_qualifier(.second, .second, -1, -1)!
		}
		leading := p.unsigned_integer()!.int()
		mut fractional := -1
		if p.accept(token_operator_comma) {
			fractional = p.unsigned_integer()!.int()
		}
		p.expect(token_operator_right_paren)!
		return parse_interval_qualifier(.second, .second, leading, fractional)!
	}

	field := p.non_second_primary_datetime_field()!
	mut leading := -1
	if p.accept(token_operator_left_paren) {
		leading = p.unsigned_integer()!.int()
		p.expect(token_operator_right_paren)!
	}
	if !p.accept(token_to) {
		return parse_interval_qualifier(field, field, leading, -1)!
	}

	start := IntervalFieldPrecision{field, leading}
	if !p.accept(token_second) {
		return parse_interval_range(start, IntervalFieldPrecision{p.non_second_primary_datetime_field()!, -1})!
	}
	mut fractional := -1
	if p.accept(token_operator_left_paren) {
		fractional = p.unsigned_integer()!.int()
		p.expect(token_operator_right_paren)!
	}

	return parse_interval_range(start, IntervalFieldPrecision{.second, fractional})!
}

// non_second_primary_datetime_field is a <non-second primary datetime field>.
fn (mut p Parser) non_second_primary_datetime_field() !IntervalField {
	field := match p.peek() {
		token_year { 'YEAR' }
		token_month { 'MONTH' }
		token_day { 'DAY' }
		token_hour { 'HOUR' }
		token_minute { 'MINUTE' }
		else { return unhandled() }
	}
	p.pos++

	return interval_field_from_string(field)
}
