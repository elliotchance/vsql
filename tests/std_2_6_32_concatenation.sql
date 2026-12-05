-- # Both operands must be character strings (Syntax Rules, 1). The lengths are
-- # added. The result is a CHARACTER VARYING if either operand is one, and
-- # otherwise a CHARACTER (Syntax Rules, 3.b).
/* types */
VALUES 'foo' || 'bar';
-- COL1: foobar (CHARACTER(6))

VALUES 123 || 'bar';
-- error 42883: operator does not exist: INTEGER || CHARACTER

/* extensions V001-01 */
CREATE TABLE t (a VARCHAR(10), b CHAR(4));
INSERT INTO t (a, b) VALUES ('hello', 'abcd');
EXPLAIN SELECT a || b, b || b, a || 'xy' FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (A CHARACTER VARYING(10), B CHARACTER(4))
-- EXPLAIN: EXPR (COL1 CHARACTER VARYING(14), COL2 CHARACTER(8), COL3 CHARACTER VARYING(12))

-- # A NULL operand gives NULL (General Rules, 2.b.i), still with the combined
-- # type.
/* types */
VALUES 'foo' || CAST(NULL AS VARCHAR(5));
-- COL1: NULL (CHARACTER VARYING(8))

-- # The result can't be longer than the maximum length of a character string,
-- # so a CHARACTER VARYING has the maximum length, and a CHARACTER is an error.
/* extensions V001-01 */
CREATE TABLE t (a VARCHAR(10485760), b CHAR(10485760), c CHAR(5242880));
EXPLAIN SELECT a || a, c || c FROM t;
SELECT b || b FROM t;
SELECT b || 'x' FROM t;
-- msg: CREATE TABLE 1
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (A CHARACTER VARYING(10485760), B CHARACTER(10485760), C CHARACTER(5242880))
-- EXPLAIN: EXPR (COL1 CHARACTER VARYING(10485760), COL2 CHARACTER(10485760))
-- error 42601: syntax error: CHARACTER(20971520) is longer than the maximum length of 10485760
-- error 42601: syntax error: CHARACTER(10485761) is longer than the maximum length of 10485760

-- # 10485760 characters is the longest value, and only spaces are removed from
-- # the end of one that's longer.
SELECT CHAR_LENGTH(a) FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (VALUES CAST('xxxxxxxxxx' AS VARCHAR(10))) AS t0 (a)) AS t1 (a)) AS t2 (a)) AS t3 (a)) AS t4 (a)) AS s (a);
SELECT CHAR_LENGTH(a) FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (VALUES CAST('xxxxxxxxxé' AS VARCHAR(10))) AS t0 (a)) AS t1 (a)) AS t2 (a)) AS t3 (a)) AS t4 (a)) AS s (a);
SELECT CHAR_LENGTH(a || '  ') FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (VALUES CAST('xxxxxxxxxx' AS VARCHAR(10))) AS t0 (a)) AS t1 (a)) AS t2 (a)) AS t3 (a)) AS t4 (a)) AS s (a);
SELECT CHAR_LENGTH(a || 'x') FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (VALUES CAST('xxxxxxxxxx' AS VARCHAR(10))) AS t0 (a)) AS t1 (a)) AS t2 (a)) AS t3 (a)) AS t4 (a)) AS s (a);
SELECT CHAR_LENGTH(a || '  x') FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (SELECT a || a || a || a || a || a || a || a || a || a || a || a || a || a || a || a FROM (VALUES CAST('xxxxxxxxxx' AS VARCHAR(10))) AS t0 (a)) AS t1 (a)) AS t2 (a)) AS t3 (a)) AS t4 (a)) AS s (a);
-- COL1: 10485760
-- COL1: 10485760
-- COL1: 10485760
-- error 22001: string data right truncation for CHARACTER VARYING(10485760)
-- error 22001: string data right truncation for CHARACTER VARYING(10485760)

-- # The result of two strings in NFC is also in NFC (General Rules, 2.b.ii.2.A).
-- # Here "e" followed by a combining acute accent becomes one character. A
-- # CHARACTER result keeps its length, so it is padded with a space.
VALUES CHAR_LENGTH(CAST('e' AS VARCHAR(5)) || U&'\0301');
VALUES CAST('e' AS VARCHAR(5)) || U&'\0301' = U&'\00E9';
VALUES OCTET_LENGTH('e' || U&'\0301');
-- COL1: 1
-- COL1: TRUE
-- COL1: 3

-- # If one of the strings is not in NFC, vsql does not normalize the result
-- # (General Rules, 2.b.ii.2.B). REVERSE gives "e" followed by a combining
-- # acute accent, which is not in NFC.
VALUES CHAR_LENGTH(REVERSE(U&'\0301e') || 'x');
-- COL1: 3
