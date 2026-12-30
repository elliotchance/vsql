-- # A <large object length> can have a <multiplier>: K is 1024, M is 1048576
-- # and G is 1073741824 (6.1, Syntax Rules, 11.b). It can be written after the
-- # number with or without a space, in either case.
/* types */
CREATE TABLE t (a CLOB(2K), b BLOB(3 m), c NCLOB(1G), d BLOB(1k), e CLOB(2147483647));
INSERT INTO t VALUES ('a', X'01', 'c', X'02', 'e');
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: a (CHARACTER LARGE OBJECT(2048)) B: 01 (BINARY LARGE OBJECT(3145728)) C: c (CHARACTER LARGE OBJECT(1073741824)) D: 02 (BINARY LARGE OBJECT(1024)) E: e (CHARACTER LARGE OBJECT(2147483647))

/* types */
VALUES CAST('abc' AS CLOB(1K));
-- COL1: abc (CHARACTER LARGE OBJECT(1024))

-- # T is 1099511627776.
/* types */
CREATE TABLE t (a CLOB(1T), b BLOB(1023 t));
INSERT INTO t VALUES ('a', X'01');
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: a (CHARACTER LARGE OBJECT(1099511627776)) B: 01 (BINARY LARGE OBJECT(1124800395214848))

-- # The multiplier T is Feature T043 (5.2, Conformance Rules, 5).
/* flags */
VALUES CAST('a' AS CLOB(2T));
-- #flags F641, F661, T043, T046
-- COL1: a

-- # A length that is longer than the maximum INTEGER is the maximum INTEGER in
-- # the INFORMATION_SCHEMA.
CREATE TABLE t (a CLOB(1T), b BLOB(2G), c CLOB(1T OCTETS), d CLOB(3G));
SELECT column_name, character_maximum_length, character_octet_length FROM information_schema.columns WHERE table_name = 'T' ORDER BY ordinal_position;
-- msg: CREATE TABLE 1
-- COLUMN_NAME: A CHARACTER_MAXIMUM_LENGTH: 2147483647 CHARACTER_OCTET_LENGTH: 2147483647
-- COLUMN_NAME: B CHARACTER_MAXIMUM_LENGTH: 2147483647 CHARACTER_OCTET_LENGTH: 2147483647
-- COLUMN_NAME: C CHARACTER_MAXIMUM_LENGTH: 2147483647 CHARACTER_OCTET_LENGTH: 2147483647
-- COLUMN_NAME: D CHARACTER_MAXIMUM_LENGTH: 2147483647 CHARACTER_OCTET_LENGTH: 2147483647

-- # P is 1125899906842624, so the longest length with P is 8191P.
/* types */
CREATE TABLE t (a CLOB(1P), b BLOB(8191 p), c BLOB(9223372036854775807));
INSERT INTO t VALUES ('a', X'01', X'02');
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: a (CHARACTER LARGE OBJECT(1125899906842624)) B: 01 (BINARY LARGE OBJECT(9222246136947933184)) C: 02 (BINARY LARGE OBJECT(9223372036854775807))

-- # The multiplier P is Feature T044 (5.2, Conformance Rules, 6).
/* flags */
VALUES CAST(X'01' AS BLOB(2P));
-- #flags F641, F661, T021, T044, T045
-- COL1: 01

-- # A concatenation is never longer than the maximum length.
/* types */
VALUES CAST('a' AS CLOB(8191P)) || CAST('b' AS CLOB(8191P));
VALUES CAST(X'01' AS BLOB(8191P)) || CAST(X'02' AS BLOB(1P));
VALUES CAST('a' AS CLOB(1P)) || CAST('b' AS CLOB(1P));
-- COL1: ab (CHARACTER LARGE OBJECT)
-- COL1: 0102 (BINARY LARGE OBJECT)
-- COL1: ab (CHARACTER LARGE OBJECT(2251799813685248))

-- # The length can't be more than 9223372036854775807 (6.1, Syntax Rules, 17).
CREATE TABLE t (a CLOB(8192P));
-- error 42601: syntax error: CHARACTER LARGE OBJECT length must not be greater than 9223372036854775807

CREATE TABLE t (a BLOB(9223372036854775808));
-- error 42601: syntax error: BINARY LARGE OBJECT length must not be greater than 9223372036854775807

CREATE TABLE t (a BLOB(99999P));
-- error 42601: syntax error: BINARY LARGE OBJECT length must not be greater than 9223372036854775807

CREATE TABLE t (a CLOB(99999999999999999999));
-- error 42601: syntax error: CHARACTER LARGE OBJECT length must not be greater than 9223372036854775807

CREATE TABLE t (a CLOB(99999999999999999999K));
-- error 42601: syntax error: CHARACTER LARGE OBJECT length must not be greater than 9223372036854775807

-- # The length must be at least 1 (6.1, Syntax Rules, 12), and only K, M, G, T
-- # and P are multipliers.
CREATE TABLE t (a CLOB(0K));
-- error 42601: syntax error: CHARACTER LARGE OBJECT length must be greater than 0

CREATE TABLE t (a CLOB(1X));
-- error 42601: syntax error: unexpected identifier at line 1, column 25 near "CLOB(1X)"

CREATE TABLE t (a CLOB(1 "K"));
-- error 42601: syntax error: unexpected identifier at line 1, column 26 near "CLOB(1 "K")"
