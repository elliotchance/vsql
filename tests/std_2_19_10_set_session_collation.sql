-- # SET COLLATION sets the collation of the comparisons without an explicit
-- # collation.
/* flags */
SET COLLATION 'ucs_basic_ci';
VALUES ('a' = 'A', 'a' COLLATE ucs_basic = 'A');
-- #flags F693
-- msg: SET COLLATION
-- #flags F641, F661, F690, T031
-- COL1: TRUE COL2: FALSE

-- # SET NO COLLATION removes it.
SET COLLATION 'ucs_basic_ci';
SET NO COLLATION;
VALUES 'a' = 'A';
-- msg: SET COLLATION
-- msg: SET COLLATION
-- COL1: FALSE

-- # FOR can name the character set, UTF8.
SET COLLATION 'ucs_basic_ci' FOR utf8;
VALUES 'a' = 'A';
SET NO COLLATION FOR information_schema.utf8, utf8;
VALUES 'a' = 'A';
-- msg: SET COLLATION
-- COL1: TRUE
-- msg: SET COLLATION
-- COL1: FALSE

-- # A different character set.
SET COLLATION 'ucs_basic_ci' FOR latin1;
-- error 2C000: invalid character set name: LATIN1

-- # It is used for the columns of a table, but not for an explicit collation.
CREATE TABLE t (x VARCHAR(10));
INSERT INTO t (x) VALUES ('a'), ('B'), ('A'), ('b');
SET COLLATION 'ucs_basic_ci';
SELECT x FROM t WHERE x = 'a';
SELECT x FROM t WHERE x COLLATE ucs_basic = 'a';
SELECT x FROM t WHERE x LIKE 'b%';
SELECT x FROM t ORDER BY x, x COLLATE ucs_basic;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- msg: SET COLLATION
-- X: a
-- X: A
-- X: a
-- X: B
-- X: b
-- X: A
-- X: a
-- X: B
-- X: b

-- # A key of a different collation is not used.
CREATE TABLE t (x VARCHAR(10) PRIMARY KEY);
INSERT INTO t (x) VALUES ('a'), ('B'), ('A'), ('b');
SET COLLATION 'ucs_basic_ci';
SELECT x FROM t WHERE x = 'b';
SET COLLATION 'ucs_basic';
SELECT x FROM t WHERE x = 'b';
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- msg: SET COLLATION
-- X: B
-- X: b
-- msg: SET COLLATION
-- X: b

-- # A collation of a schema.
CREATE COLLATION public.ci FOR utf8 FROM ucs_basic_ci NO PAD;
SET COLLATION 'public.ci';
VALUES ('a' = 'A', 'a' = 'a ');
-- msg: CREATE COLLATION 1
-- msg: SET COLLATION
-- COL1: TRUE COL2: FALSE

-- # A delimited name.
SET COLLATION '"INFORMATION_SCHEMA"."UCS_BASIC_CI"';
VALUES 'a' = 'A';
-- msg: SET COLLATION
-- COL1: TRUE

-- # A name that is not a collation.
SET COLLATION 'foo';
SET COLLATION 'public.foo';
SET COLLATION 'a.b.c';
SET COLLATION '';
SET COLLATION '"x';
-- error 2H000: invalid collation name: foo
-- error 2H000: invalid collation name: public.foo
-- error 2H000: invalid collation name: a.b.c
-- error 2H000: invalid collation name:
-- error 2H000: invalid collation name: "x

-- # The value must be a character string.
SET COLLATION 123;
-- error 42804: data type mismatch for SET COLLATION: expected character string but got INTEGER

-- # It is not a part of the transaction.
START TRANSACTION;
SET COLLATION 'ucs_basic_ci';
ROLLBACK;
VALUES 'a' = 'A';
-- msg: START TRANSACTION
-- msg: SET COLLATION
-- msg: ROLLBACK
-- COL1: TRUE

-- # It cannot be explained.
EXPLAIN SET COLLATION 'ucs_basic_ci';
-- error 42601: syntax error: Cannot EXPLAIN SET COLLATION

-- # GROUP BY, DISTINCT, MIN, MAX, UNION and joins use it too.
CREATE TABLE t (x VARCHAR(10));
INSERT INTO t (x) VALUES ('a'), ('A'), ('b');
SET COLLATION 'ucs_basic_ci';
SELECT COUNT(*) AS c FROM t GROUP BY x;
SELECT DISTINCT x FROM t;
SELECT MIN(x) AS m, MAX(x) AS n FROM t;
SELECT x FROM t UNION SELECT 'B' FROM t;
SELECT COUNT(*) AS c FROM t a JOIN t b ON a.x = b.x;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: SET COLLATION
-- C: 2
-- C: 1
-- X: a
-- X: b
-- M: a N: b
-- X: a
-- X: b
-- C: 5

-- # The value can be a parameter.
/* params 'ucs_basic_ci' */
SET COLLATION ?;
VALUES 'a' = 'A';
-- #params SET COLLATION 'ucs_basic_ci'
-- msg: SET COLLATION
-- COL1: TRUE
