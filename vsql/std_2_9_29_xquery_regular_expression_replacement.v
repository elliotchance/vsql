module vsql

// ISO/IEC 9075-2:2023, 9.29, XQuery regular expression replacement

// XqueryReplacementPart is a part of an XQuery replacement string. It is text,
// or the number of a capture group (0 is the whole match) if group is 0 or
// more.
struct XqueryReplacementPart {
	text  string
	group int
}

// parse_xquery_replacement returns the parts of an XQuery replacement string,
// as fn:replace() does:
//
// - "\\" is a "\" and "\$" is a "$".
// - "$" and digits is a capture group. vsql adds the next digit only if the
//   number is not more than the number of groups. A group that is not in the
//   pattern is an empty string.
// - Each other "\" or "$" is an error.
// - With the "q" flag, the replacement is text.
//
// ISO/IEC 9075-2:2023, 9.29, General Rules, 4.a and 5
fn (r XqueryRegex) parse_replacement(replacement string) ![]XqueryReplacementPart {
	if r.flags.literal {
		return [XqueryReplacementPart{replacement, -1}]
	}

	chars := replacement.runes()
	mut parts := []XqueryReplacementPart{}
	mut text := []rune{}
	mut i := 0
	for i < chars.len {
		c := chars[i]
		next := if i + 1 < chars.len { chars[i + 1] } else { rune(0) }
		if c == `\\` {
			if next != `\\` && next != `$` {
				return sqlstate_2201v('"\\" must be before "\\" or "$"')
			}
			text << next
			i += 2
			continue
		}
		if c != `$` {
			text << c
			i++
			continue
		}
		if next < `0` || next > `9` {
			return sqlstate_2201v('"$" must be before a digit')
		}
		mut group := int(next - `0`)
		i += 2
		for i < chars.len && chars[i] >= `0` && chars[i] <= `9`
			&& group * 10 + int(chars[i] - `0`) <= r.groups {
			group = group * 10 + int(chars[i] - `0`)
			i++
		}
		parts << XqueryReplacementPart{text.string(), -1}
		text = []rune{}
		if group <= r.groups {
			parts << XqueryReplacementPart{'', group}
		}
	}
	parts << XqueryReplacementPart{text.string(), -1}

	return parts
}

// replace returns the characters with each match replaced. The matches must be
// in ascending order, and they must not overlap. For each match, it is the
// same as fn:replace() on the characters of the match:
//
// - An empty match is an error (2201U).
// - fn:replace() does not let a pattern match an empty string. Thus, this is
//   also an error (2201U).
// - The replacement must be an XQuery replacement string (2201V).
//
// The standard replaces each match from the last to the first, so that the
// positions of the matches do not change. vsql makes the result from the
// first to the last, which gives the same result.
//
// ISO/IEC 9075-2:2023, 9.29, XQuery regular expression replacement
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 9.b.iv.2.B.I
fn (r XqueryRegex) replace(chars []rune, matches []XqueryMatch, replacement string) ![]rune {
	if matches.len == 0 {
		return chars
	}

	// ISO/IEC 9075-2:2023, 9.29, General Rules, 2 and 3
	if matches.any(it.end == it.start) {
		return sqlstate_2201u()
	}

	// ISO/IEC 9075-2:2023, 9.29, General Rules, 5
	parts := r.parse_replacement(replacement)!

	// ISO/IEC 9075-2:2023, 9.29, General Rules, 9.a
	if _ := r.find([]rune{}, 0) {
		return sqlstate_2201u()
	}

	// ISO/IEC 9075-2:2023, 9.29, General Rules, 6 to 10
	mut out := []rune{cap: chars.len}
	mut pos := 0
	for m in matches {
		out << chars[pos..m.start]
		out << r.replace_all(chars[m.start..m.end], parts)
		pos = m.end
	}
	out << chars[pos..]

	return out
}

// replace_all is fn:replace() for a pattern that cannot match an empty string.
// It replaces each match in the characters with the parts.
fn (r XqueryRegex) replace_all(chars []rune, parts []XqueryReplacementPart) []rune {
	mut out := []rune{}
	mut pos := 0
	for m in r.match_vectors(chars, 0) {
		out << chars[pos..m.start]
		for part in parts {
			if part.group < 0 {
				out << part.text.runes()
			} else if part.group == 0 {
				out << chars[m.start..m.end]
			} else if m.groups[2 * part.group - 2] >= 0 {
				out << chars[m.groups[2 * part.group - 2]..m.groups[2 * part.group - 1]]
			}
		}
		pos = m.end
	}
	out << chars[pos..]

	return out
}
