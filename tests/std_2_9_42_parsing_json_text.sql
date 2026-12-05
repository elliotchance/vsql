-- # The literals true, false and null (General Rules, 1.a.iii.3.A.I-III), with
-- # white space around them. Only space, tab, line feed and carriage return
-- # are white space in JSON text.
VALUES JSON(' true '), JSON('false'), JSON(U&'\000A\0009\000Dnull ');
-- COL1: true
-- COL1: false
-- COL1: null

VALUES JSON('tru');
-- error 22032: invalid JSON text: expected true at position 1

VALUES JSON('nul');
-- error 22032: invalid JSON text: expected null at position 1

VALUES JSON('falsy');
-- error 22032: invalid JSON text: expected false at position 1

VALUES JSON('True');
-- error 22032: invalid JSON text: expected a JSON value at position 1

-- # The text must be one JSON value, with only white space after it.
VALUES JSON('');
-- error 22032: invalid JSON text: expected a JSON value at position 1

VALUES JSON('   ');
-- error 22032: invalid JSON text: expected a JSON value at position 4

VALUES JSON('1 2');
-- error 22032: invalid JSON text: unexpected text after the JSON value at position 3

VALUES JSON(U&'\00A01');
-- error 22032: invalid JSON text: expected a JSON value at position 1

-- # A number is the value of the <signed numeric literal> with the same
-- # characters (General Rules, 1.a.iii.3.A.IV). An integer or a number with a
-- # fraction is exact, and keeps its digits. A number with an exponent is
-- # approximate, so it is shown with an exponent.
VALUES JSON('[0, -0, 7, -123, 9223372036854775807, -9223372036854775808]');
-- COL1: [0,-0,7,-123,9223372036854775807,-9223372036854775808]

VALUES JSON('[9223372036854775808, -9223372036854775809, 123456789012345678901234567890]');
-- COL1: [9223372036854775808,-9223372036854775809,123456789012345678901234567890]

VALUES JSON('[0.5, -1.250, 10.0, 0.000001]');
-- COL1: [0.5,-1.250,10.0,0.000001]

VALUES JSON('[1e2, 1E+2, 1.5e-3, -2E0, 0e0, 1.7976931348623157e308]');
-- COL1: [100.0e0,100.0e0,0.0015e0,-2.0e0,0.0e0,1.7976931348623157e+308]

-- # A number that is too large for a DOUBLE PRECISION is out of range, as for
-- # a literal.
VALUES JSON('1e309');
-- error 22003: numeric value out of range

-- # An exact number must fit in a NUMERIC, so it can have up to 1000 digits
-- # (6.1, Syntax Rules, 25), as for a literal. The 0 before the point doesn't
-- # count, but the zeros after it do, because they're part of the scale.
SELECT j IS NULL FROM (VALUES JSON(REPEAT('9', 1000))) AS t (j);
SELECT j IS NULL FROM (VALUES JSON('-0.' || REPEAT('9', 1000))) AS t (j);
SELECT j IS NULL FROM (VALUES JSON('-0.0' || REPEAT('9', 1000))) AS t (j);
SELECT j IS NULL FROM (VALUES JSON(REPEAT('9', 999) || '.99')) AS t (j);
SELECT j IS NULL FROM (VALUES JSON(REPEAT('9', 1001))) AS t (j);
-- COL1: FALSE
-- COL1: FALSE
-- error 22003: numeric value out of range
-- error 22003: numeric value out of range
-- error 22003: numeric value out of range

-- # RFC 8259 doesn't allow a + sign, a leading zero, a decimal point without
-- # digits on both sides, or an exponent without digits.
VALUES JSON('+1');
-- error 22032: invalid JSON text: expected a JSON value at position 1

VALUES JSON('01');
-- error 22032: invalid JSON text: unexpected text after the JSON value at position 2

VALUES JSON('-');
-- error 22032: invalid JSON text: expected a digit at position 2

VALUES JSON('-a');
-- error 22032: invalid JSON text: expected a digit at position 2

VALUES JSON('.5');
-- error 22032: invalid JSON text: expected a JSON value at position 1

VALUES JSON('1.');
-- error 22032: invalid JSON text: expected a digit at position 3

VALUES JSON('1.e1');
-- error 22032: invalid JSON text: expected a digit at position 3

VALUES JSON('1e');
-- error 22032: invalid JSON text: expected a digit at position 3

VALUES JSON('1e+');
-- error 22032: invalid JSON text: expected a digit at position 4

-- # A string has its characters without the quotes and escapes (General
-- # Rules, 1.a.iii.3.A.V). The escapes of RFC 8259 are \", \\, \/, \b, \f,
-- # \n, \r, \t and \u followed by four hexadecimal digits.
VALUES JSON('["", "a", "\"\\\/", "\u0041\u00e9\u20AC", "\ud83d\ude00", "😀"]');
-- COL1: ["","a","\"\\/","Aé€","😀","😀"]

VALUES JSON('"\b\f\n\r\t\u0001\u001F"');
-- COL1: "\b\f\n\r\t\u0001\u001f"

VALUES JSON('"\x"');
-- error 22032: invalid JSON text: unknown escape \x at position 4

VALUES JSON('"\u00G0"');
-- error 22032: invalid JSON text: expected four hexadecimal digits at position 4

VALUES JSON('"\u00"');
-- error 22032: invalid JSON text: expected four hexadecimal digits at position 4

VALUES JSON('"abc');
-- error 22032: invalid JSON text: expected " at the end of the string at position 5

VALUES JSON('"abc\');
-- error 22032: invalid JSON text: expected " at the end of the string at position 6

-- # A control character must be escaped in a string.
VALUES JSON(U&'"a\0009b"');
-- error 22032: invalid JSON text: control characters must be escaped in a string at position 3

-- # A character outside of the Basic Multilingual Plane is a surrogate pair.
-- # A surrogate that isn't in a pair is not a character.
VALUES JSON('"\ud83d"');
-- error 22032: invalid JSON text: expected a surrogate pair at position 8

VALUES JSON('"\ud83d\u0041"');
-- error 22032: invalid JSON text: expected a surrogate pair at position 14

VALUES JSON('"\ude00\ud83d"');
-- error 22032: invalid JSON text: expected a surrogate pair at position 8

-- # A character string cannot have a Unicode noncharacter (6.1, General Rules,
-- # 2), so neither can a JSON string.
VALUES JSON('"\uFDD0"');
-- error 22029: non-character in character string

VALUES JSON('"\udbff\udfff"');
-- error 22029: non-character in character string

-- # An array has its elements in order (General Rules, 1.a.iii.3.A.VI).
VALUES JSON(' [ 1 , "a" , [ ] , { } , [ null ] ] ');
-- COL1: [1,"a",[],{},[null]]

VALUES JSON('[');
-- error 22032: invalid JSON text: expected a JSON value at position 2

VALUES JSON('[1');
-- error 22032: invalid JSON text: expected , or ] at position 3

VALUES JSON('[1,]');
-- error 22032: invalid JSON text: expected a JSON value at position 4

VALUES JSON('[1 2]');
-- error 22032: invalid JSON text: expected , or ] at position 4

-- # An object keeps all of its members (General Rules, 1.a.iii.3.A.VII and
-- # 1.a.iii.3.A.VIII). vsql keeps the members in the order of the text, and
-- # also keeps members with the same key (General Rules, 1.a.iii.3.A.VIII.2).
VALUES JSON('{ "b" : 1 , "a" : [ ] , "" : { "c" : null } }');
-- COL1: {"b":1,"a":[],"":{"c":null}}

VALUES JSON('{"a": 1, "b": 2, "a": 3, "a": 4}');
-- COL1: {"a":1,"b":2,"a":3,"a":4}

VALUES JSON('{"\u0061": "x", "😀": "y", "é": "z"}');
-- COL1: {"a":"x","😀":"y","é":"z"}

VALUES JSON('{');
-- error 22032: invalid JSON text: expected a string for the key at position 2

VALUES JSON('{a: 1}');
-- error 22032: invalid JSON text: expected a string for the key at position 2

VALUES JSON('{"a" 1}');
-- error 22032: invalid JSON text: expected : at position 6

VALUES JSON('{"a"');
-- error 22032: invalid JSON text: expected : at position 5

VALUES JSON('{"a": 1,}');
-- error 22032: invalid JSON text: expected a string for the key at position 9

VALUES JSON('{"a": 1');
-- error 22032: invalid JSON text: expected , or } at position 8

VALUES JSON('{"a": }');
-- error 22032: invalid JSON text: expected a JSON value at position 7

-- # Arrays and objects can be nested up to 1000 deep. The maximum is
-- # implementation-defined.
SELECT j IS NULL FROM (VALUES JSON(REPEAT('[', 1000) || REPEAT(']', 1000))) AS t (j);
SELECT j IS NULL FROM (VALUES JSON(REPEAT('{"a":', 999) || '[]' || REPEAT('}', 999))) AS t (j);
VALUES JSON(REPEAT('[', 1001) || REPEAT(']', 1001));
VALUES JSON(REPEAT('{"a":', 1001) || '1' || REPEAT('}', 1001));
-- COL1: FALSE
-- COL1: FALSE
-- error 54000: JSON text is nested deeper than 1000 arrays and objects
-- error 54000: JSON text is nested deeper than 1000 arrays and objects

-- # A binary string is JSON text in UTF8, UTF16 or UTF32. The ENCODING gives the
-- # encoding (General Rules, 3.a.i.2.A).
VALUES (JSON(X'5B315D' FORMAT JSON ENCODING UTF8), JSON(X'005B0031005D' FORMAT JSON ENCODING UTF16), JSON(X'0000005B000000310000005D' FORMAT JSON ENCODING UTF32));
-- COL1: [1] COL2: [1] COL3: [1]

-- # Without an ENCODING, the encoding is implementation-defined (General
-- # Rules, 3.a.i.2.B). vsql uses the zero octets in the first four octets, as
-- # RFC 4627 says, because the first two characters are ASCII.
VALUES (JSON(X'5B315D'), JSON(X'005B0031005D'), JSON(X'5B0031005D00'), JSON(X'0000005B000000310000005D'), JSON(X'5B000000310000005D000000'), JSON(X'31'), JSON(X'0031'), JSON(X'3100'));
-- COL1: [1] COL2: [1] COL3: [1] COL4: [1] COL5: [1] COL6: 1 COL7: 1 COL8: 1

-- # The byte order of UTF16 and UTF32 is not in the standard. A byte order mark
-- # gives it, and is not a part of the text. Without one, the zero octets of
-- # the first character give it. A UTF8 byte order mark is also not a part of
-- # the text.
VALUES (JSON(X'FEFF005B0031005D'), JSON(X'FFFE5B0031005D00'), JSON(X'0000FEFF0000005B000000310000005D'), JSON(X'FFFE00005B000000310000005D000000'), JSON(X'EFBBBF5B315D'), JSON(X'5B0031005D00' FORMAT JSON ENCODING UTF16), JSON(X'5B000000310000005D000000' FORMAT JSON ENCODING UTF32));
-- COL1: [1] COL2: [1] COL3: [1] COL4: [1] COL5: [1] COL6: [1] COL7: [1]

-- # A character after U+FFFF is a surrogate pair in UTF16.
VALUES (JSON(X'0022D83DDE000022' FORMAT JSON ENCODING UTF16), JSON(X'000000220001F60000000022' FORMAT JSON ENCODING UTF32));
-- COL1: "😀" COL2: "😀"

-- # Octets that are not valid in the encoding are a 22032 error: a UTF16 or
-- # UTF32 text with octets left over, a surrogate that is not in a pair, or a
-- # code point after U+10FFFF.
VALUES JSON(X'FF' FORMAT JSON ENCODING UTF8);
-- error 22032: invalid JSON text: not valid UTF8

VALUES JSON(X'005B00' FORMAT JSON ENCODING UTF16);
-- error 22032: invalid JSON text: not valid UTF16

VALUES JSON(X'0022D83D0022' FORMAT JSON ENCODING UTF16);
-- error 22032: invalid JSON text: not valid UTF16

VALUES JSON(X'0022D83D' FORMAT JSON ENCODING UTF16);
-- error 22032: invalid JSON text: not valid UTF16

VALUES JSON(X'0022DE000022' FORMAT JSON ENCODING UTF16);
-- error 22032: invalid JSON text: not valid UTF16

VALUES JSON(X'0000005B00' FORMAT JSON ENCODING UTF32);
-- error 22032: invalid JSON text: not valid UTF32

VALUES JSON(X'0011000000000022' FORMAT JSON ENCODING UTF32);
-- error 22032: invalid JSON text: not valid UTF32

VALUES JSON(X'0000D800' FORMAT JSON ENCODING UTF32);
-- error 22032: invalid JSON text: not valid UTF32

-- # The text in the encoding must be JSON text.
VALUES (JSON(X''), JSON(X'005B0031005D' FORMAT JSON ENCODING UTF8));
-- error 22032: invalid JSON text: expected a JSON value at position 1
