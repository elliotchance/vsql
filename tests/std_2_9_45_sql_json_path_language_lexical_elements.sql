-- # White space (space, tab, line feed, carriage return, vertical tab and form
-- # feed) can be between the tokens of a path (Syntax Rules, 2).
VALUES JSON_VALUE(JSON('{"a": 1}'), U&'\0009lax\000A$\000D.\000Ba\000C ');
-- COL1: 1

-- # A name has letters, digits, "_" and "$", and any character that is not
-- # ASCII. Key words are names, so they can be keys.
VALUES JSON_VALUE(JSON('{"a_1$": 1, "café": 2, "lax": 3, "last": 4}'), 'lax $.a_1$ + $.café + $.lax + $.last');
-- COL1: 10

-- # A number is the value of the <signed numeric literal> with the same
-- # characters (General Rules, 1.a). A number with an exponent is approximate,
-- # and other numbers are exact. A number can start or end with a point.
VALUES (JSON_VALUE(JSON('1'), 'lax 0'), JSON_VALUE(JSON('1'), 'lax 12.50'), JSON_VALUE(JSON('1'), 'lax .5'), JSON_VALUE(JSON('1'), 'lax 3.'));
-- COL1: 0 COL2: 12.50 COL3: 0.5 COL4: 3

VALUES (JSON_VALUE(JSON('1'), 'lax 1e2'), JSON_VALUE(JSON('1'), 'lax 1.5E+2'), JSON_VALUE(JSON('1'), 'lax 25e-1'));
-- COL1: 1.0E2 COL2: 1.5E2 COL3: 2.5E0

VALUES JSON_VALUE(JSON('1'), 'lax 1e');
-- error 42601: syntax error: expected a digit at position 7 of SQL/JSON path

-- # A number can't be followed by a digit or a letter, so a number can't start
-- # with 0.
VALUES JSON_VALUE(JSON('1'), 'lax 01');
-- error 42601: syntax error: unexpected character after a number at position 6 of SQL/JSON path

-- # A hexadecimal integer starts with 0x or 0X, and needs Feature T840. It's
-- # an exact number, and can be larger than a BIGINT.
/* flags */
VALUES JSON_VALUE(JSON('1'), 'lax 0x1F');
-- #flags F641, F661, T801, T821, T840
-- COL1: 31

VALUES (JSON_VALUE(JSON('1'), 'lax 0XfF + 0x0'), JSON_VALUE(JSON('1'), 'lax 0x10000000000000000' RETURNING DECIMAL(30, 0)), JSON_VALUE(JSON('[1, 2]'), 'lax $[0x1]'));
-- COL1: 255 COL2: 18446744073709551616 COL3: 2

VALUES JSON_VALUE(JSON('1'), 'lax 0x');
-- error 42601: syntax error: expected a hexadecimal digit at position 7 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax 0x1G');
-- error 42601: syntax error: unexpected character after a number at position 8 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax 0x1.5');
-- error 42601: syntax error: unexpected ".5" at position 8 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax 1a');
-- error 42601: syntax error: unexpected character after a number at position 6 of SQL/JSON path

-- # A string is in double quotes or single quotes, and can have the escapes of
-- # JavaScript (General Rules, 1.b): \b, \f, \n, \r, \t, \v, \0, \xHH, \uHHHH
-- # (a pair for a character outside of the Basic Multilingual Plane), and a
-- # backslash before any other character, which is that character.
VALUES (JSON_VALUE(JSON('1'), 'lax "a''b"'), JSON_VALUE(JSON('1'), 'lax ''a"b'''), JSON_VALUE(JSON('1'), 'lax ""'));
-- COL1: a'b COL2: a"b COL3:

VALUES JSON_VALUE(JSON('{"\b\f\n\r\t\u000b": 1, "AB\u00e9\ud83d\ude00z/\"''": 2}'), 'lax $."\b\f\n\r\t\v" + $."\x41\u0042\u00E9\uD83D\uDE00\z\/\"\''"');
-- COL1: 3

VALUES OCTET_LENGTH(JSON_VALUE(JSON('1'), 'lax "\0"'));
-- COL1: 1

VALUES JSON_VALUE(JSON('1'), 'lax "abc');
-- error 42601: syntax error: unterminated string at position 5 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), U&'lax "a\000Ab"');
-- error 42601: syntax error: unterminated string at position 5 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax "a\');
-- error 42601: syntax error: unterminated string at position 5 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax "\x4"');
-- error 42601: syntax error: expected 2 hexadecimal digits at position 8 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax "\u12');
-- error 42601: syntax error: expected 4 hexadecimal digits at position 8 of SQL/JSON path

-- # A surrogate must be in a pair, and a noncharacter is not a character.
VALUES JSON_VALUE(JSON('1'), 'lax "\uD83D"');
-- error 42601: syntax error: expected a surrogate pair at position 6 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax "\uD83D\u0041"');
-- error 42601: syntax error: expected a surrogate pair at position 6 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax "\uDE00"');
-- error 42601: syntax error: expected a surrogate pair at position 6 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax "\uFFFF"');
-- error 22029: non-character in character string

-- # Any other character is a punctuator, which the path must expect.
VALUES JSON_VALUE(JSON('1'), 'lax $ #');
-- error 42601: syntax error: unexpected "#" at position 7 of SQL/JSON path
