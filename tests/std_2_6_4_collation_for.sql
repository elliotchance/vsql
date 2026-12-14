-- # COLLATION FOR is the name of the collation of a character string.
/* flags */
VALUES COLLATION FOR ('a');
-- #flags F641, F661, F693
-- COL1: INFORMATION_SCHEMA.UCS_BASIC

-- # It is the collation of a column, a CAST or a COLLATE.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci, y CHAR(3));
INSERT INTO t (x, y) VALUES ('a', 'b');
SELECT COLLATION FOR (x) AS a, COLLATION FOR (y) AS b,
  COLLATION FOR (x COLLATE ucs_basic_no_pad) AS c, COLLATION FOR (UPPER(x)) AS d
FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: INFORMATION_SCHEMA.UCS_BASIC_CI B: INFORMATION_SCHEMA.UCS_BASIC C: INFORMATION_SCHEMA.UCS_BASIC_NO_PAD D: INFORMATION_SCHEMA.UCS_BASIC_CI

-- # A collation of a schema.
CREATE COLLATION public.ci FOR utf8 FROM ucs_basic_ci;
VALUES COLLATION FOR ('a' COLLATE public.ci);
-- msg: CREATE COLLATION 1
-- COL1: PUBLIC.CI

-- # A NULL has a collation too.
VALUES COLLATION FOR (CAST(NULL AS VARCHAR(10)));
-- COL1: INFORMATION_SCHEMA.UCS_BASIC

-- # The SQL-session collation does not change it.
SET COLLATION 'ucs_basic_ci';
VALUES COLLATION FOR ('a');
-- msg: SET COLLATION
-- COL1: INFORMATION_SCHEMA.UCS_BASIC

-- # It needs a character string.
VALUES COLLATION FOR (123);
-- error 42804: data type mismatch COLLATION FOR needs a character string: expected CHARACTER VARYING but got INTEGER

-- # A value with two different implicit collations.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci, y VARCHAR(10) COLLATE ucs_basic_no_pad);
INSERT INTO t (x, y) VALUES ('a', 'b');
SELECT COLLATION FOR (CASE WHEN TRUE THEN x ELSE y END) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 42601: syntax error: COLLATION FOR of a value with an indeterminate collation, use COLLATE to choose one
