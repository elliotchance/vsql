-- # A Unicode string has escapes for any character (F393). The default escape
-- # character is a backslash.
VALUES ROW(U&'\0041bc', u&'d\0061t\+000061', U&'a\\b', U&'no escapes');
-- COL1: Abc COL2: data COL3: a\b COL4: no escapes

-- # An escape is one character, however many bytes it takes in UTF-8, and
-- # U+0000 is an ordinary character. A doubled quote is still one quote.
VALUES ROW(U&'caf\00e9', CHAR_LENGTH(U&'caf\00e9'), OCTET_LENGTH(U&'caf\00e9'));
VALUES ROW(CHAR_LENGTH(U&'\+01F600'), OCTET_LENGTH(U&'\+01F600'));
VALUES ROW(CHAR_LENGTH(U&'a\0000b'), OCTET_LENGTH(U&'a\0000b'));
VALUES U&'it''s';
-- COL1: café COL2: 4 COL3: 5
-- COL1: 1 COL2: 4
-- COL1: 3 COL2: 3
-- COL1: it's

-- # UESCAPE chooses another escape character.
VALUES ROW(U&'!0041 \0041' UESCAPE '!', U&'x!!y' uescape'!', U&'x\' UESCAPE '!');
-- COL1: A \0041 COL2: x!y COL3: x\

-- # Strings separated by a new line are one string.
VALUES 'a'
  'b';
-- COL1: ab

-- # The parts are joined into one literal (5.3, Syntax Rules, 2), so UESCAPE
-- # applies to all of them and the backslashes are plain text.
VALUES U&'\0041'
  '\0042!0043' UESCAPE '!';
-- COL1: \0041\0042C

-- # The separator between the parts must contain a new line (5.3, Syntax
-- # Rules, 7), and there can't be one between the U, the & and the quote (5.3,
-- # Syntax Rules, 11).
VALUES 'a' 'b';
VALUES U & 'x';
-- error 42601: syntax error: unexpected string at line 1, column 12 near "VALUES 'a' 'b'"; hint: is a "," missing before 'b'?
-- error 42601: syntax error: invalid character: &

-- # Invalid escapes.
VALUES U&'\004';
VALUES U&'\00G1';
VALUES U&'\+00004';
VALUES U&'\+110000';
VALUES U&'\D800';
-- error 42601: syntax error: invalid Unicode escape: \004
-- error 42601: syntax error: invalid Unicode escape: \00G1
-- error 42601: syntax error: invalid Unicode escape: \+00004
-- error 42601: syntax error: invalid Unicode code point: \+110000
-- error 42601: syntax error: invalid Unicode code point: \D800

-- # The escape character can't be a hexit, plus sign, quote, double quote or
-- # white space (Syntax Rules, 16), and it must be exactly one character.
VALUES U&'x' UESCAPE '+';
VALUES U&'x' UESCAPE 'a';
VALUES U&'x' UESCAPE ' ';
VALUES U&'x' UESCAPE '"';
VALUES U&'x' UESCAPE '';
VALUES U&'x' UESCAPE 'ab';
VALUES U&'x' UESCAPE;
VALUES U&'x' UESCAPEX;
-- error 42601: syntax error: invalid Unicode escape character: '+'
-- error 42601: syntax error: invalid Unicode escape character: 'a'
-- error 42601: syntax error: invalid Unicode escape character: ' '
-- error 42601: syntax error: invalid Unicode escape character: '"'
-- error 42601: syntax error: UESCAPE must be followed by a single character in quotes
-- error 42601: syntax error: UESCAPE must be followed by a single character in quotes
-- error 42601: syntax error: UESCAPE must be followed by a single character in quotes
-- error 42601: syntax error: unexpected identifier at line 1, column 14 near "VALUES U&'x' UESCAPEX"; hint: is a "," missing before UESCAPEX?

-- # A noncharacter can't be in a character string.
VALUES U&'\FFFF';
VALUES U&'\FFFE';
VALUES U&'\FDD0';
VALUES U&'\FDEF';
VALUES CHAR_LENGTH(U&'\+10FFFF');
VALUES CHAR_LENGTH(U&'\+01FFFE');
VALUES '<U+FFFF>';
-- error 22029: non-character in character string
-- error 22029: non-character in character string
-- error 22029: non-character in character string
-- error 22029: non-character in character string
-- error 22029: non-character in character string
-- error 22029: non-character in character string
-- error 22029: non-character in character string

/* params '￿' */
VALUES CAST(? AS VARCHAR(10));
-- #params VALUES CAST('￿' AS VARCHAR(10))
-- error 22029: non-character in character string

-- # The characters around them are allowed.
VALUES CHAR_LENGTH(U&'\FDCF\FDF0\FFFD\+01FFFD');
-- COL1: 4

/* params 'ok' */
VALUES CAST(? AS VARCHAR(10));
-- #params VALUES CAST('ok' AS VARCHAR(10))
-- COL1: ok

-- # A Unicode delimited identifier has the same escapes (F392).
CREATE TABLE U&"t\00e4ble" (U&"c\006fl" INT);
INSERT INTO U&"t\00e4ble" (U&"c\006fl") VALUES (1);
SELECT U&"c\006fl" FROM "täble";
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- col: 1

-- # A doubled quote is one quote, and an escape can be a quote.
CREATE TABLE U&"a""b\0022" (x INT);
INSERT INTO "a""b""" (x) VALUES (2);
SELECT x FROM U&"a""b\0022";
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 2

-- # The body is normalized to NFC, like a delimited identifier.
CREATE TABLE U&"e\0301" (y INT);
INSERT INTO "é" (y) VALUES (3);
SELECT y FROM U&"e\0301";
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- Y: 3

-- # UESCAPE chooses another escape character.
CREATE TABLE U&"!0041" UESCAPE '!' (z INT);
INSERT INTO "A" (z) VALUES (4);
SELECT z FROM "A";
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- Z: 4

-- # A literal non-ASCII character with an escape uses the name, also when the
-- # text is already in NFC, with and without UESCAPE.
CREATE TABLE U&"é\0041" (x INT);
INSERT INTO "éA" (x) VALUES (5);
SELECT x FROM "éA";
CREATE TABLE U&"ü!0042" UESCAPE '!' (y INT);
INSERT INTO "üB" (y) VALUES (6);
SELECT y FROM "üB";
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 5
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- Y: 6

-- # Invalid escapes and escape characters.
CREATE TABLE U&"\004" (x INT);
CREATE TABLE U&"x" UESCAPE 'a' (x INT);
CREATE TABLE U&"" (x INT);
-- error 42601: syntax error: invalid Unicode escape: \004
-- error 42601: syntax error: invalid Unicode escape character: 'a'
-- error 42601: syntax error: a delimited identifier cannot be empty
