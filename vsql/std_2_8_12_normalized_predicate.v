module vsql

// ISO/IEC 9075-2:2023, 8.12, <normalized predicate>
//
// This file contains IS NORMALIZED, which is true when a character string is
// in a Unicode normalization form.

// NormalizedPredicate is "x IS [ NOT ] [ form ] NORMALIZED". form is NFC when
// the predicate does not have one.
//
// ISO/IEC 9075-2:2023, 8.12, <normalized predicate>, Syntax Rules, 2.a and 2.b
struct NormalizedPredicate {
	expr RowValueConstructorPredicand
	not  bool
	form NormalForm
}

fn (e NormalizedPredicate) pstr(params map[string]Value) string {
	not := if e.not { 'NOT ' } else { '' }

	return '${e.expr.pstr(params)} IS ${not}${e.form.str()} NORMALIZED'
}

// The value must be a character string. vsql has only UTF8.
//
// ISO/IEC 9075-2:2023, 8.12, <normalized predicate>, Syntax Rules, 1
fn (e NormalizedPredicate) compile(mut c Compiler) !BoundExpr {
	compiled := e.expr.compile(mut c)!
	if !compiled.typ.typ.is_string() {
		return sqlstate_42804('IS NORMALIZED needs a character string', 'CHARACTER VARYING',
			compiled.typ.str())
	}

	not := if e.not { 'NOT ' } else { '' }
	return bound_expr('IS ${not}${e.form.str()} NORMALIZED', new_type('BOOLEAN', 0, 0), [
		compiled,
	], NormalizedData{e.not, e.form}, eval_normalized_predicate)
}

// NormalizedData is the BoundData of IS NORMALIZED. form is the normal form,
// which is NFC if the predicate does not have one.
struct NormalizedData {
	not  bool
	form NormalForm
}

// eval_normalized_predicate is UNKNOWN for NULL. IS NOT is the same as NOT of
// IS.
//
// ISO/IEC 9075-2:2023, 8.12, <normalized predicate>, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 8.12, <normalized predicate>, General Rules, 1, 1.a, 1.b and 1.c
fn eval_normalized_predicate(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!
	if value.is_null {
		return new_unknown_value()
	}

	normalized := e.data as NormalizedData
	s := value.string_value()
	result := match normalized.form {
		.nfc { is_normalized_nfc(s) }
		.nfd { normalize_nfd(s) == s }
		.nfkc { normalize_nfkc(s) == s }
		.nfkd { normalize_nfkd(s) == s }
	}

	return new_boolean_value(result != normalized.not)
}

// at_normalized_predicate is true if the next tokens are IS [ NOT ] [ form ]
// NORMALIZED.
fn (mut p Parser) at_normalized_predicate() bool {
	mut n := 1
	if p.peek_at(n) == token_not {
		n++
	}
	if p.peek_at(n) in [token_nfc, token_nfd, token_nfkc, token_nfkd] {
		n++
	}

	return p.peek_at(n) == token_normalized
}

// normalized_predicate_part_2 is the rest of a <normalized predicate>, which is
// flagged with T061. A <normal form> is also flagged with F394.
//
// ISO/IEC 9075-2:2023, 8.12, <normalized predicate>, Conformance Rules, 1 and 2
fn (mut p Parser) normalized_predicate_part_2(left RowValueConstructorPredicand) !NormalizedPredicate {
	p.expect(token_is)!
	not := p.accept(token_not)
	form := match p.peek() {
		token_nfd { NormalForm.nfd }
		token_nfkc { NormalForm.nfkc }
		token_nfkd { NormalForm.nfkd }
		else { NormalForm.nfc }
	}
	if p.peek() in [token_nfc, token_nfd, token_nfkc, token_nfkd] {
		p.pos++
		p.flag('F394')
	}
	p.expect(token_normalized)!
	p.flag('T061')

	return NormalizedPredicate{left, not, form}
}
