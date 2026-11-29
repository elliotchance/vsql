-- # TRANSLATE(s, from, to) is a vsql extension (V404-18) that replaces each
-- # character of s that's in from with the character at the same position in
-- # to. A character with no partner in to is removed.

/* setup */
CREATE TABLE t (id INT, s VARCHAR(10), c CHARACTER(5));
INSERT INTO t (id, s, c) VALUES (1, 'a-b_c', 'a b'), (2, '', 'xyz'), (3, NULL, NULL);

/* types */
VALUES TRANSLATE('12345', '143', 'ax');
-- COL1: a2x5 (CHARACTER VARYING(5))

VALUES TRANSLATE('a-b_c', '-_', '  ');
-- COL1: a b c

-- # It works on characters, not octets.
VALUES ROW(TRANSLATE('😊£ab', '😊b', '£😊'), TRANSLATE('héllo', 'é', 'e'), TRANSLATE('abc', 'b', '€'));
-- COL1: ££a😊 COL2: hello COL3: a€c

-- # A character that's in from more than once uses its first position. Extra
-- # characters in to aren't used.
VALUES ROW(TRANSLATE('aaa', 'aa', 'xy'), TRANSLATE('abc', 'a', 'xyz'));
-- COL1: xxx COL2: xbc

-- # An empty from or to.
VALUES ROW(TRANSLATE('abc', '', 'x'), TRANSLATE('abc', 'ac', ''), TRANSLATE('', 'a', 'b'));
-- COL1: abc COL2: b COL3:

-- # It's a CHARACTER VARYING with the length of the string. The padding of a
-- # CHARACTER is kept. NULL in any argument is NULL.
/* types */
SELECT id, TRANSLATE(s, '-_', '+'), TRANSLATE(c, ' ', '.') FROM t ORDER BY id;
-- ID: 1 (INTEGER) COL2: a+bc (CHARACTER VARYING(10)) COL3: a.b.. (CHARACTER VARYING(5))
-- ID: 2 (INTEGER) COL2:  (CHARACTER VARYING(10)) COL3: xyz.. (CHARACTER VARYING(5))
-- ID: 3 (INTEGER) COL2: NULL (CHARACTER VARYING(10)) COL3: NULL (CHARACTER VARYING(5))

VALUES ROW(TRANSLATE(CAST(NULL AS VARCHAR(1)), 'a', 'b'), TRANSLATE('a', CAST(NULL AS VARCHAR(1)), 'b'), TRANSLATE('a', 'a', CAST(NULL AS VARCHAR(1))));
-- COL1: NULL COL2: NULL COL3: NULL

-- # It's a routine of the VSQL schema, but it has to be quoted.
VALUES VSQL."TRANSLATE"('abc', 'b', 'x');
-- COL1: axc

-- # A dynamic parameter is a CHARACTER VARYING.
/* types */
/* params 'abc' */
VALUES TRANSLATE(?, 'b', 'x');
-- sql: VALUES TRANSLATE('abc', 'b', 'x')
-- COL1: axc (CHARACTER VARYING(10485760))

-- # A number isn't a string.
VALUES TRANSLATE(123, '1', '2');
-- error 42883: function does not exist: TRANSLATE(INTEGER, CHARACTER(1), CHARACTER(1))

-- # It needs three arguments.
VALUES TRANSLATE('abc', 'b');
-- error 42601: syntax error: unexpected ")" at line 1, column 28 near "'abc', 'b')", expecting "," or "||"

-- # The standard's TRANSLATE(s USING name) (F695) isn't supported.
VALUES TRANSLATE('abc' USING x);
-- error 42601: syntax error: unexpected USING at line 1, column 24 near "TRANSLATE('abc' USING x", expecting "," or "||"

-- # The flagger.
/* flags */
SELECT TRANSLATE(s, '-', '+') FROM t WHERE id = 1;
-- flags: V404-18
-- COL1: a+b_c
