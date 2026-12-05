-- # UPPER and LOWER have the type of their argument, including its length
-- # (Syntax Rules, 9).
/* types */
VALUES UPPER('Hello');
-- COL1: HELLO (CHARACTER(5))

/* types */
VALUES LOWER('Hello');
-- COL1: hello (CHARACTER(5))

/* extensions V001-01 */
CREATE TABLE t (a VARCHAR(10));
INSERT INTO t (a) VALUES ('Hello');
EXPLAIN SELECT UPPER(a), LOWER(a) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (A CHARACTER VARYING(10))
-- EXPLAIN: EXPR (COL1 CHARACTER VARYING(10), COL2 CHARACTER VARYING(10))

-- # The argument must be one character string.
VALUES UPPER(123);
VALUES LOWER(TRUE);
VALUES UPPER();
VALUES LOWER('abc', 123);
-- error 42883: function does not exist: UPPER(INTEGER)
-- error 42883: function does not exist: LOWER(BOOLEAN)
-- error 42601: syntax error: unexpected ")" at line 1, column 14 near "VALUES UPPER()"
-- error 42601: syntax error: unexpected "," at line 1, column 19 near "LOWER('abc', 123"

-- # The result of a string in NFC is also in NFC (General Rules, 7.e.i). The
-- # upper case of U+0390 is three characters, which become two in NFC. The upper
-- # case of "i" followed by a combining dot above becomes one character.
VALUES CHAR_LENGTH(UPPER(CAST(U&'\0390' AS VARCHAR(5))));
VALUES UPPER(CAST(U&'\0390' AS VARCHAR(5))) = U&'\03AA\0301';
VALUES CHAR_LENGTH(UPPER(CAST(U&'i\0307' AS VARCHAR(5))));
-- COL1: 2
-- COL1: TRUE
-- COL1: 1

-- # If the string is not in NFC, vsql does not normalize the result (General
-- # Rules, 7.e.ii). REVERSE gives "e" followed by a combining acute accent, which
-- # is not in NFC.
VALUES CHAR_LENGTH(UPPER(REVERSE(U&'\0301e')));
VALUES CHAR_LENGTH(LOWER(REVERSE(U&'\0301E')));
-- COL1: 2
-- COL1: 2
