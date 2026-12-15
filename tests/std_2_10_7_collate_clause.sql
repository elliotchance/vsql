-- # UCS_BASIC compares code points, with the PAD SPACE characteristic.
VALUES ('a' = 'A', 'a' = 'a  ', 'a' COLLATE UCS_BASIC = 'a ');
-- COL1: FALSE COL2: TRUE COL3: TRUE

-- # UCS_BASIC_NO_PAD is the same, but trailing spaces are not removed.
VALUES ('a' COLLATE UCS_BASIC_NO_PAD = 'a ', 'a' COLLATE UCS_BASIC_NO_PAD < 'a ',
  'a' COLLATE UCS_BASIC_NO_PAD = 'a');
-- COL1: FALSE COL2: TRUE COL3: TRUE

-- # UCS_BASIC_CI compares the characters after the simple case folding.
VALUES ('abc' COLLATE UCS_BASIC_CI = 'ABC', 'ÄÖ' COLLATE UCS_BASIC_CI = 'äö ',
  'a' COLLATE UCS_BASIC_CI < 'B', 'a' < 'B');
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: FALSE

-- # A collation can have a schema, INFORMATION_SCHEMA.
VALUES 'a' COLLATE information_schema.ucs_basic_ci = 'A';
-- COL1: TRUE

-- # A collation that does not exist.
VALUES 'a' COLLATE foo = 'A';
VALUES 'a' COLLATE public.foo = 'A';
-- error 42704: no such collation: INFORMATION_SCHEMA.FOO
-- error 42704: no such collation: PUBLIC.FOO

-- # COLLATE needs a character string.
VALUES 1 COLLATE ucs_basic;
-- error 42804: data type mismatch COLLATE needs a character string: expected CHARACTER VARYING but got INTEGER

-- # The same explicit collation twice is the same collation.
VALUES ('a' COLLATE ucs_basic_ci = 'A' COLLATE ucs_basic_ci,
  ('a' COLLATE ucs_basic_ci) COLLATE ucs_basic_ci = 'A');
-- COL1: TRUE COL2: TRUE

-- # Two different explicit collations are an error.
VALUES 'a' COLLATE ucs_basic_ci = 'A' COLLATE ucs_basic;
-- error 42601: syntax error: conflicting collations: "INFORMATION_SCHEMA"."UCS_BASIC_CI" and "INFORMATION_SCHEMA"."UCS_BASIC"

-- # The explicit collation is used instead of an implicit collation.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
INSERT INTO t (x) VALUES ('a'), ('B'), ('A'), ('b ');
SELECT x FROM t WHERE x = 'A';
SELECT x FROM t WHERE x COLLATE ucs_basic = 'A';
SELECT x FROM t ORDER BY x COLLATE ucs_basic, x;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- X: a
-- X: A
-- X: A
-- X: A
-- X: B
-- X: a
-- X: b

-- # A column of a collation compares, orders and groups with it.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
INSERT INTO t (x) VALUES ('a'), ('B'), ('A'), ('b ');
SELECT COUNT(*) AS c FROM t GROUP BY x;
SELECT COUNT(DISTINCT x) FROM t;
SELECT MIN(x), MAX(UPPER(x)) FROM t;
SELECT x FROM t WHERE x LIKE 'b%';
SELECT x FROM t WHERE x IN ('B');
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- C: 2
-- C: 2
-- COL1: 2
-- COL1: a COL2: B
-- X: B
-- X: b
-- X: B
-- X: b

-- # Two different implicit collations cannot be compared.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci, y VARCHAR(10) COLLATE ucs_basic_no_pad);
SELECT * FROM t WHERE x = y;
SELECT * FROM t WHERE x = y COLLATE ucs_basic;
-- msg: CREATE TABLE 1
-- error 42601: syntax error: cannot compare values with different collations: "INFORMATION_SCHEMA"."UCS_BASIC_CI" and "INFORMATION_SCHEMA"."UCS_BASIC_NO_PAD"

-- # A CAST can have a collation, which is explicit.
/* extensions V303-02 */
VALUES CAST('a' AS VARCHAR(10) COLLATE ucs_basic_ci) = 'A';
VALUES CAST('a' AS VARCHAR(10) COLLATE ucs_basic_ci) = 'A' COLLATE ucs_basic;
-- COL1: TRUE
-- COL1: FALSE

-- # In a data type, a user collation is only for a column or a CAST.
/* extensions V303-02 */
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
VALUES 'a' COLLATE public.ci = 'A';
VALUES CAST('a' AS VARCHAR(10) COLLATE public.ci) = 'A';
VALUES CAST('a' AS VARCHAR(10) COLLATE public.foo) = 'A';
CREATE FUNCTION f (x VARCHAR(10) COLLATE public.ci) RETURNS INT RETURN 1;
-- msg: CREATE COLLATION 1
-- COL1: TRUE
-- COL1: TRUE
-- error 42704: no such collation: PUBLIC.FOO
-- error 0A000: the collation PUBLIC.CI is not supported here

-- # The result of a function or a concatenation has the collation of its
-- # operand.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
INSERT INTO t (x) VALUES ('a');
SELECT x FROM t WHERE UPPER(x) = 'a';
SELECT x FROM t WHERE x || 'b' = 'AB';
SELECT x FROM t WHERE TRIM(x) = 'A';
SELECT x FROM t WHERE SUBSTRING(x FROM 1) = 'A';
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: a
-- X: a
-- X: a
-- X: a

-- # CASE and UNION combine the collations of their values.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci, y VARCHAR(10) COLLATE ucs_basic_no_pad);
INSERT INTO t (x, y) VALUES ('a', 'b');
SELECT x FROM t WHERE CASE WHEN TRUE THEN x ELSE 'z' END = 'A';
SELECT CASE WHEN TRUE THEN x ELSE y END AS c FROM t;
SELECT x FROM t WHERE CASE WHEN TRUE THEN x ELSE y END = 'A';
SELECT x FROM t WHERE CASE WHEN TRUE THEN x ELSE y END COLLATE ucs_basic_ci = 'A';
SELECT * FROM (SELECT x FROM t UNION SELECT 'A' FROM t) AS u;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: a
-- C: a
-- error 42601: syntax error: cannot compare a value with an indeterminate collation, use COLLATE to choose one
-- X: a
-- X: a

-- # A PRIMARY KEY or UNIQUE key uses the collation of its column.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci PRIMARY KEY);
INSERT INTO t (x) VALUES ('a');
INSERT INTO t (x) VALUES ('A ');
INSERT INTO t (x) VALUES ('ä'), ('Ä');
CREATE TABLE u (x VARCHAR(10) COLLATE ucs_basic_no_pad UNIQUE);
INSERT INTO u (x) VALUES ('a'), ('a '), ('a');
INSERT INTO u (x) VALUES ('a'), ('a '), ('ab');
SELECT x || '.' AS x FROM u WHERE x = 'a ';
SELECT x FROM t WHERE x = 'Ä';
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- msg: CREATE TABLE 1
-- error 23505: violates unique constraint: UNIQUE (X) on ":memory:".PUBLIC.U
-- msg: INSERT 3
-- X: a .

-- # A foreign key finds the referenced key with the collation. The columns
-- # must have the same collation (9.15, Syntax Rules, 4.a).
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci PRIMARY KEY);
CREATE TABLE v (x VARCHAR(10) REFERENCES t (x));
CREATE TABLE u (x VARCHAR(10) COLLATE ucs_basic_ci REFERENCES t (x));
INSERT INTO t (x) VALUES ('a');
INSERT INTO u (x) VALUES ('A');
INSERT INTO u (x) VALUES ('b');
-- msg: CREATE TABLE 1
-- error 42601: syntax error: FOREIGN KEY column X has the collation "INFORMATION_SCHEMA"."UCS_BASIC" but X has "INFORMATION_SCHEMA"."UCS_BASIC_CI"
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- error 23503: violates foreign key constraint: FOREIGN KEY (X) REFERENCES ":memory:".PUBLIC.T (X) on ":memory:".PUBLIC.U

-- # A join and a DISTINCT use the collation.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
CREATE TABLE u (y VARCHAR(10) COLLATE ucs_basic_ci);
INSERT INTO t (x) VALUES ('a'), ('B');
INSERT INTO u (y) VALUES ('A'), ('b');
SELECT x, y FROM t JOIN u ON x = y;
SELECT DISTINCT x FROM (SELECT x FROM t UNION ALL SELECT y FROM u) AS v;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 2
-- X: a Y: A
-- X: B Y: b
-- X: a
-- X: B

-- # SET DATA TYPE keeps the collation of the column, or changes it.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
INSERT INTO t (x) VALUES ('a');
ALTER TABLE t ALTER COLUMN x SET DATA TYPE VARCHAR(20);
SELECT x FROM t WHERE x = 'A';
ALTER TABLE t ALTER COLUMN x SET DATA TYPE VARCHAR(20) COLLATE ucs_basic;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: ALTER TABLE 1
-- X: a
-- error 42601: syntax error: cannot change the collation of column X from "INFORMATION_SCHEMA"."UCS_BASIC_CI" to "INFORMATION_SCHEMA"."UCS_BASIC"

-- # The data type of a column shows its collation.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
SELECT collation_schema, collation_name FROM information_schema.columns
WHERE table_name = 'T';
-- msg: CREATE TABLE 1
-- COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC_CI

-- # A simple CASE compares with the collation of its operand.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
INSERT INTO t (x) VALUES ('a');
SELECT CASE x WHEN 'A' THEN 'yes' ELSE 'no' END AS c FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- C: yes

-- # COALESCE has the collation of its values.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
INSERT INTO t (x) VALUES ('a');
SELECT x FROM t WHERE COALESCE(x, 'z') = 'A';
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: a

-- # COLLATE, CREATE COLLATION and DROP COLLATION are Feature F690.
/* flags */
VALUES 'a' COLLATE ucs_basic = 'a';
-- #flags F641, F661, F690
-- COL1: TRUE

/* flags */
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
DROP COLLATION ci RESTRICT;
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
DROP COLLATION ci CASCADE;
-- #flags F690
-- msg: CREATE COLLATION 1
-- #flags F690
-- msg: DROP COLLATION 1
-- #flags F690
-- msg: CREATE COLLATION 1
-- #flags F032, F690
-- msg: DROP COLLATION 1

-- # A COLLATE in the data type of a CAST is a vsql extension (V303-02). After
-- # x::type, COLLATE is the explicit collation of the CAST.
/* flags */
/* extensions V303-01 V303-02 */
VALUES (CAST('a' AS VARCHAR(10) COLLATE ucs_basic_ci) = 'A', 'a'::VARCHAR(10) COLLATE ucs_basic_ci = 'A');
-- #flags F641, F661, F690, T031, V303-01, V303-02
-- COL1: TRUE COL2: TRUE

-- # A character string type can have both a character set and a collation, in
-- # that order (6.1). A COLLATE in a CAST is V303-02.
/* extensions V303-02 */
CREATE TABLE cs (x VARCHAR(10) CHARACTER SET utf8 COLLATE ucs_basic_ci PRIMARY KEY);
INSERT INTO cs (x) VALUES ('a');
SELECT * FROM cs WHERE x = 'A';
VALUES CAST('a' AS VARCHAR(10) CHARACTER SET utf8 COLLATE ucs_basic_ci) = 'A';
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: a
-- COL1: TRUE
