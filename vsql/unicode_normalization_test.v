module vsql

import os

// code_point returns the string of one code point.
fn code_point(value int) string {
	return rune(value).str()
}

fn test_normalize_nfc_and_nfd() {
	assert normalize_nfc('e' + code_point(0x301)) == 'é'
	assert normalize_nfd('é') == 'e' + code_point(0x301)

	// Canonical ordering: the acute accent (class 230) is before the dot
	// below (class 220), so it comes after it in NFD.
	assert normalize_nfd('a' + code_point(0x301) + code_point(0x323)) == 'a' +
		code_point(0x323) + code_point(0x301)

	// A Hangul syllable is decomposed into its parts, and composed again.
	assert normalize_nfd(code_point(0xAC00)) == code_point(0x1100) + code_point(0x1161)
	assert normalize_nfc(code_point(0x1100) + code_point(0x1161)) == code_point(0xAC00)
}

fn test_normalize_nfkc_and_nfkd() {
	assert normalize_nfkc(code_point(0xFB01)) == 'fi'
	assert normalize_nfkd(code_point(0x00BD)) == '1' + code_point(0x2044) + '2'

	// NFKC composes again after the compatibility decomposition: U+1E9B is
	// "s" and a dot above, which is U+1E61.
	assert normalize_nfkc(code_point(0x1E9B)) == code_point(0x1E61)

	// ASCII is in every normal form.
	assert normalize_nfkc('abc') == 'abc'
	assert normalize_nfkd('abc') == 'abc'

	// A Hangul syllable has no table, also in the compatibility forms.
	assert normalize_nfkd(code_point(0xAC00)) == code_point(0x1100) + code_point(0x1161)
	assert normalize_nfkc(code_point(0x1100) + code_point(0x1161)) == code_point(0xAC00)
}

// normalization_test_string returns the string of a field of
// NormalizationTest.txt, which is a sequence of code points in hexadecimal.
fn normalization_test_string(field string) string {
	mut runes := []rune{}
	for hex in field.split(' ') {
		if hex != '' {
			runes << rune(hex.parse_uint(16, 32) or { panic('bad code point: ${hex}') })
		}
	}

	return runes.string()
}

// test_normalization_test_txt checks the official Unicode NormalizationTest.txt
// when NORMALIZATION_TEST is its path. Each line has the source, NFC, NFD, NFKC
// and NFKD forms, and the file defines the invariants that they must satisfy
// (https://www.unicode.org/reports/tr15/).
fn test_normalization_test_txt() {
	path := $env('NORMALIZATION_TEST')
	if path == '' || !os.exists(path) {
		return
	}

	mut checked := 0
	for line in os.read_lines(path)! {
		if line == '' || line.starts_with('#') || line.starts_with('@') {
			continue
		}
		fields := line.all_before('#').split(';')
		if fields.len < 5 {
			continue
		}
		c1 := normalization_test_string(fields[0])
		c2 := normalization_test_string(fields[1])
		c3 := normalization_test_string(fields[2])
		c4 := normalization_test_string(fields[3])
		c5 := normalization_test_string(fields[4])
		assert normalize_nfc(c1) == c2
		assert normalize_nfc(c2) == c2
		assert normalize_nfc(c3) == c2
		assert normalize_nfc(c4) == c4
		assert normalize_nfc(c5) == c4
		assert normalize_nfd(c1) == c3
		assert normalize_nfd(c2) == c3
		assert normalize_nfd(c3) == c3
		assert normalize_nfd(c4) == c5
		assert normalize_nfd(c5) == c5
		assert normalize_nfkc(c1) == c4
		assert normalize_nfkc(c2) == c4
		assert normalize_nfkc(c3) == c4
		assert normalize_nfkc(c4) == c4
		assert normalize_nfkc(c5) == c4
		assert normalize_nfkd(c1) == c5
		assert normalize_nfkd(c2) == c5
		assert normalize_nfkd(c3) == c5
		assert normalize_nfkd(c4) == c5
		assert normalize_nfkd(c5) == c5
		checked++
	}
	assert checked > 0
}
