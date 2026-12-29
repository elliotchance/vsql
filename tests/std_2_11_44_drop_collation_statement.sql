-- # The collation must exist (Syntax Rules, 2), and a collation of
-- # INFORMATION_SCHEMA cannot be dropped (Syntax Rules, 3).
DROP COLLATION ci RESTRICT;
DROP COLLATION information_schema.ucs_basic RESTRICT;
DROP COLLATION foo.ci CASCADE;
EXPLAIN DROP COLLATION ci RESTRICT;
-- error 42704: no such collation: ":memory:".PUBLIC.CI
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only
-- error 3F000: invalid schema name: FOO
-- error 42601: syntax error: Cannot EXPLAIN DROP COLLATION

CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
DROP COLLATION ci RESTRICT;
DROP COLLATION ci RESTRICT;
-- msg: CREATE COLLATION 1
-- msg: DROP COLLATION 1
-- error 42704: no such collation: ":memory:".PUBLIC.CI

-- # A column of the collation gets the default collation (General Rules, 2).
-- # Thus, the rows and the keys of the column change.
/* extensions V002-01 */
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE TABLE t (x VARCHAR(10) COLLATE public.ci PRIMARY KEY, y INT);
CREATE INDEX t_y ON t (y);
INSERT INTO t (x, y) VALUES ('a', 1), ('B', 2);
DROP COLLATION ci RESTRICT;
INSERT INTO t (x, y) VALUES ('A', 3);
SELECT x FROM t WHERE x = 'A';
SELECT x FROM t ORDER BY x;
SELECT collation_schema, collation_name FROM information_schema.columns
WHERE table_name = 'T' AND column_name = 'X';
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: INSERT 2
-- msg: DROP COLLATION 1
-- msg: INSERT 1
-- X: A
-- X: A
-- X: B
-- X: a
-- COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC

-- # RESTRICT is an error when a view or a CHECK constraint uses the collation
-- # (Syntax Rules, 4.c and 4.d).
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE VIEW v AS SELECT 'a' COLLATE public.ci AS x FROM (VALUES 1) AS t;
DROP COLLATION ci RESTRICT;
-- msg: CREATE COLLATION 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on PUBLIC.CI

CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE TABLE t (x VARCHAR(10), CHECK (x COLLATE public.ci <> 'a'));
DROP COLLATION ci RESTRICT;
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on PUBLIC.CI

-- # CASCADE drops them, and a view that uses a dropped view (General Rules,
-- # 3).
/* extensions V303-02 */
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE VIEW v AS SELECT CAST('a' AS VARCHAR(10) COLLATE public.ci) AS x FROM (VALUES 1) AS t;
CREATE VIEW w AS SELECT * FROM v;
CREATE TABLE t (x VARCHAR(10), CHECK (x COLLATE public.ci <> 'a'));
CREATE VIEW u AS SELECT 'a' COLLATE ucs_basic AS x FROM (VALUES 1) AS t;
DROP COLLATION ci CASCADE;
SELECT table_name FROM information_schema.views WHERE table_schema = 'PUBLIC';
INSERT INTO t (x) VALUES ('A');
SELECT * FROM v;
-- msg: CREATE COLLATION 1
-- msg: CREATE VIEW 1
-- msg: CREATE VIEW 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: DROP COLLATION 1
-- TABLE_NAME: U
-- msg: INSERT 1
-- error 42P01: no such table: ":memory:".PUBLIC.V

-- # DROP SCHEMA drops its collations, like DROP COLLATION CASCADE.
CREATE SCHEMA s;
CREATE COLLATION s.ci FOR utf8 FROM ucs_basic_ci;
DROP SCHEMA s RESTRICT;
CREATE TABLE t (x VARCHAR(10) COLLATE s.ci);
INSERT INTO t (x) VALUES ('a');
DROP SCHEMA s CASCADE;
SELECT x FROM t WHERE x = 'A';
SELECT * FROM information_schema.collations WHERE collation_schema = 'S';
-- msg: CREATE SCHEMA 1
-- msg: CREATE COLLATION 1
-- error 2BP01: dependent objects still exist on S
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: DROP SCHEMA 1

-- # The column changes in a single transaction, which can roll back.
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE TABLE t (x VARCHAR(10) COLLATE public.ci UNIQUE);
INSERT INTO t (x) VALUES ('a');
START TRANSACTION;
DROP COLLATION ci CASCADE;
INSERT INTO t (x) VALUES ('A');
ROLLBACK;
INSERT INTO t (x) VALUES ('A');
SELECT * FROM t;
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: START TRANSACTION
-- msg: DROP COLLATION 1
-- msg: INSERT 1
-- msg: ROLLBACK
-- error 23505: violates unique constraint: UNIQUE (X) on ":memory:".PUBLIC.T
-- X: a

-- # A NO PAD collation that becomes PAD SPACE can make duplicates, which is an
-- # error.
CREATE COLLATION np FOR utf8 FROM ucs_basic_no_pad;
CREATE TABLE t (x VARCHAR(10) COLLATE public.np UNIQUE);
INSERT INTO t (x) VALUES ('a'), ('a ');
DROP COLLATION np CASCADE;
SELECT * FROM t;
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- error 23505: violates unique constraint: UNIQUE INDEX T_UNIQUE_1 on ":memory:".PUBLIC.T
-- X: a
-- X: a

-- # RESTRICT is an error when a function uses the collation. CASCADE drops the
-- # function, and the functions and views that use it.
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE FUNCTION f(x VARCHAR(10)) RETURNS BOOLEAN CONTAINS SQL RETURN x COLLATE public.ci = 'A';
CREATE FUNCTION g(x VARCHAR(10)) RETURNS BOOLEAN CONTAINS SQL RETURN f(x);
CREATE FUNCTION other(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x + 1;
CREATE VIEW v AS SELECT g('a') AS y FROM (VALUES 1) AS t (z);
DROP COLLATION ci RESTRICT;
SELECT y FROM v;
DROP COLLATION ci CASCADE;
SELECT y FROM v;
VALUES f('a');
VALUES g('a');
VALUES other(1);
-- msg: CREATE COLLATION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on PUBLIC.CI
-- Y: TRUE
-- msg: DROP COLLATION 1
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- error 42883: function does not exist: F(CHARACTER(1))
-- error 42883: function does not exist: G(CHARACTER(1))
-- COL1: 2

-- # A table that calls the function is an error, also with CASCADE.
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE FUNCTION f(x VARCHAR(10)) RETURNS BOOLEAN DETERMINISTIC CONTAINS SQL RETURN x COLLATE public.ci = 'A';
CREATE TABLE t (x VARCHAR(10), CHECK (f(x)));
DROP COLLATION ci CASCADE;
INSERT INTO t (x) VALUES ('a');
DROP TABLE t RESTRICT;
DROP COLLATION ci CASCADE;
VALUES f('a');
-- msg: CREATE COLLATION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.F: table ":memory:".PUBLIC.T
-- msg: INSERT 1
-- msg: DROP TABLE 1
-- msg: DROP COLLATION 1
-- error 42883: function does not exist: F(CHARACTER(1))

-- # DROP SCHEMA drops a function in a different schema that uses a collation of
-- # the schema.
CREATE SCHEMA s;
CREATE COLLATION s.ci FOR utf8 FROM ucs_basic_ci;
CREATE FUNCTION public.f(x VARCHAR(10)) RETURNS BOOLEAN CONTAINS SQL RETURN x COLLATE s.ci = 'A';
CREATE FUNCTION s.f(x VARCHAR(10)) RETURNS BOOLEAN CONTAINS SQL RETURN x COLLATE s.ci = 'A';
DROP SCHEMA s CASCADE;
VALUES public.f('a');
-- msg: CREATE SCHEMA 1
-- msg: CREATE COLLATION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: DROP SCHEMA 1
-- error 42883: function does not exist: PUBLIC.F(CHARACTER(1))
