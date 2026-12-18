-- # CREATE TYPE defines a distinct data type, and DROP TYPE drops it. A
-- # distinct type is a different data type from its source type.

CREATE TYPE euros AS NUMERIC(10, 2);
CREATE TYPE euros AS INTEGER;
CREATE TABLE t (x euros, y INTEGER);
INSERT INTO t VALUES (1, 1);
INSERT INTO t VALUES (CAST(1 AS euros), 1);
SELECT * FROM t;
SELECT x = 1 FROM t;
SELECT x = CAST(1 AS euros) FROM t;
SELECT CAST(x AS INTEGER) FROM t;
SELECT CAST(x AS NUMERIC(10, 2)) FROM t;
SELECT CAST(2 AS euros);
SELECT x + 1 FROM t;
DROP TYPE euros;
DROP TYPE euros CASCADE;
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- error 42P07: duplicate type: ":memory:".PUBLIC.EUROS
-- msg: CREATE TABLE 1
-- error 42846: cannot coerce INTEGER to "PUBLIC"."EUROS"
-- msg: INSERT 1
-- X: 1.00 Y: 1
-- error 42883: cannot compare "PUBLIC"."EUROS" and INTEGER
-- COL1: TRUE
-- error 42846: cannot coerce "PUBLIC"."EUROS" to INTEGER
-- COL1: 1.00
-- COL1: 2.00
-- error 42883: no operator for "PUBLIC"."EUROS" and INTEGER
-- error 2BP01: dependent objects still exist on column PUBLIC.T.X uses type ":memory:".PUBLIC.EUROS
-- msg: DROP TYPE 1
-- Y: 1

-- # Two distinct types are not the same, also if they have the same source
-- # type.
CREATE TYPE a AS INTEGER;
CREATE TYPE b AS INTEGER;
SELECT CAST(1 AS a) = CAST(1 AS b);
SELECT CAST(1 AS a) = CAST(1 AS a);
SELECT CAST(1 AS a) = 1;
SELECT CAST(CAST(1 AS a) AS b);
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- error 42883: cannot compare "PUBLIC"."A" and "PUBLIC"."B"
-- COL1: TRUE
-- error 42883: cannot compare "PUBLIC"."A" and INTEGER
-- error 42846: cannot coerce "PUBLIC"."A" to "PUBLIC"."B"

-- # A distinct type is an element of CREATE SCHEMA, and DROP SCHEMA drops it.
-- # The element must be in the schema that is created.
CREATE SCHEMA s CREATE TYPE s.t AS INTEGER;
CREATE SCHEMA s2 CREATE TYPE public.x AS INTEGER;
SELECT user_defined_type_schema, user_defined_type_name FROM information_schema.user_defined_types
WHERE user_defined_type_schema = 'S';
DROP SCHEMA s CASCADE;
SELECT COUNT(*) FROM information_schema.user_defined_types;
-- msg: CREATE SCHEMA 1
-- error 42601: syntax error: PUBLIC.X must be in schema S2
-- USER_DEFINED_TYPE_SCHEMA: S USER_DEFINED_TYPE_NAME: T
-- msg: DROP SCHEMA 1
-- COL1: 0

-- # The COLUMNS view has the type as USER-DEFINED, and the USER_DEFINED_TYPES
-- # view has the source type.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d);
SELECT data_type, udt_schema, udt_name FROM information_schema.columns
WHERE table_name = 'T';
SELECT user_defined_type_schema, user_defined_type_name, user_defined_type_category, data_type
FROM information_schema.user_defined_types;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- DATA_TYPE: USER-DEFINED UDT_SCHEMA: PUBLIC UDT_NAME: D
-- USER_DEFINED_TYPE_SCHEMA: PUBLIC USER_DEFINED_TYPE_NAME: D USER_DEFINED_TYPE_CATEGORY: DISTINCT DATA_TYPE: INTEGER

-- # A domain and a distinct type have the same namespace, and a domain is not
-- # based on a distinct type.
CREATE TYPE n AS INTEGER;
CREATE DOMAIN n AS INTEGER;
CREATE DOMAIN m AS INTEGER;
CREATE TYPE m AS INTEGER;
CREATE DOMAIN dm AS n;
-- msg: CREATE TYPE 1
-- error 42P07: duplicate type: ":memory:".PUBLIC.N
-- msg: CREATE DOMAIN 1
-- error 42P07: duplicate domain: ":memory:".PUBLIC.M
-- error 42601: syntax error: the data type of a domain must be a predefined type

-- # ALTER TABLE can add a column of a distinct type. Only NULL is a default of
-- # a distinct type, which has no literals.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x INTEGER);
ALTER TABLE t ADD COLUMN y d;
INSERT INTO t (y) VALUES (CAST(2 AS d));
SELECT * FROM t;
CREATE TABLE t2 (x d DEFAULT NULL);
INSERT INTO t2 DEFAULT VALUES;
SELECT * FROM t2;
CREATE TABLE t3 (x d DEFAULT 1);
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: ALTER TABLE 1
-- msg: INSERT 1
-- X: NULL Y: 2
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: NULL
-- error 42601: syntax error: DEFAULT 1 is not valid for column X "PUBLIC"."D"

-- # The dump has the distinct types, before the tables that use them, and
-- # loading it keeps them.
CREATE TYPE d AS INTEGER;
CREATE TYPE e AS INTEGER;
CREATE TABLE t (x d);
INSERT INTO t VALUES (CAST(1 AS d));
/* out */
/* in */
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- #out CREATE TYPE "PUBLIC"."D" AS INTEGER;
-- #out CREATE TYPE "PUBLIC"."E" AS INTEGER;
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "X" "PUBLIC"."D"
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("X") VALUES (CAST(1 AS "PUBLIC"."D"));
-- X: 1

-- # CREATE TYPE, a distinct type as a data type and DROP TYPE are flagged
-- # with S011.
/* flags */
CREATE TYPE d AS INTEGER;
/* flags */
CREATE TABLE t (x d, y INTEGER);
/* flags */
DROP TYPE d CASCADE;
-- #flags S011
-- msg: CREATE TYPE 1
-- #flags S011
-- msg: CREATE TABLE 1
-- #flags S011
-- msg: DROP TYPE 1

-- # A distinct type has the operations of the same type: comparison, ORDER
-- # BY, GROUP BY and aggregates. A combination with another type is an error.
/* extensions V103-02 V103-03 V002-01 */
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d, y INTEGER);
INSERT INTO t VALUES (CAST(2 AS d), 1), (CAST(1 AS d), 1), (CAST(2 AS d), 2);
SELECT x, COUNT(*) FROM t GROUP BY x ORDER BY x;
SELECT DISTINCT x FROM t ORDER BY x;
SELECT MAX(x), MIN(x), COUNT(x) FROM t;
SELECT ABS(x) FROM t;
SELECT SUM(x) FROM t;
CREATE TABLE t4 (x d);
INSERT INTO t4 SELECT MAX(x) FROM t;
SELECT * FROM t4;
SELECT * FROM (VALUES (CAST(2 AS d)), (CAST(1 AS d))) v ORDER BY COL1;
SELECT CASE WHEN y = 1 THEN x ELSE CAST(0 AS d) END FROM t ORDER BY y, x;
SELECT * FROM (VALUES (CAST(1 AS d)), (1)) v;
SELECT CAST(1 AS d) UNION SELECT 1;
UPDATE t SET x = 1;
CREATE VIEW v AS SELECT x FROM t;
SELECT * FROM v;
CREATE TABLE t2 AS SELECT x FROM t;
SELECT * FROM t2;
CREATE TABLE t3 (x d PRIMARY KEY);
INSERT INTO t3 VALUES (CAST(1 AS d)), (CAST(2 AS d));
INSERT INTO t3 VALUES (CAST(1 AS d));
CREATE INDEX i ON t3 (x);
SELECT * FROM t3 WHERE x = CAST(1 AS d);
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- X: 1 COL2: 1
-- X: 2 COL2: 2
-- X: 1
-- X: 2
-- COL1: 2 COL2: 1 COL3: 3
-- error 42883: function does not exist: ABS("PUBLIC"."D")
-- error 42883: function does not exist: SUM("PUBLIC"."D")
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 2
-- COL1: 1
-- COL1: 2
-- COL1: 1
-- COL1: 2
-- COL1: 0
-- error 42804: data type mismatch in row 2, column 1 of VALUES: expected "PUBLIC"."D" but got INTEGER
-- error 42804: data type mismatch in column 1 of UNION: expected "PUBLIC"."D" but got INTEGER
-- error 42846: cannot coerce INTEGER to "PUBLIC"."D"
-- msg: CREATE VIEW 1
-- X: 2
-- X: 1
-- X: 2
-- msg: CREATE TABLE 1
-- X: 2
-- X: 1
-- X: 2
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T3
-- msg: CREATE INDEX 1
-- X: 1
-- # A distinct type is not an identity column, a sequence, or the type of a
-- # foreign key column.
CREATE TYPE d3 AS INTEGER;
CREATE TABLE ta (x d3 GENERATED ALWAYS AS IDENTITY);
CREATE SEQUENCE sq AS d3;
CREATE TABLE tb (x d3 PRIMARY KEY);
CREATE TABLE tc (y INTEGER REFERENCES tb (x));
-- msg: CREATE TYPE 1
-- error 42601: syntax error: identity column X must be a predefined exact numeric type, not "PUBLIC"."D3"
-- error 42601: syntax error: sequence data type must be a predefined exact numeric type with a scale of 0, not "PUBLIC"."D3"
-- msg: CREATE TABLE 1
-- error 42804: data type mismatch in FOREIGN KEY: expected "PUBLIC"."D3" but got INTEGER

-- # A distinct type is not the source type of another distinct type, and a
-- # missing type or schema is an error.
CREATE TYPE d4 AS INTEGER;
CREATE TYPE d5 AS d4;
DROP TYPE missing;
CREATE TYPE nope.d6 AS INTEGER;
DROP TYPE d4;
CREATE DOMAIN dd AS INTEGER;
CREATE TYPE d8 AS dd;
EXPLAIN CREATE TYPE d7 AS INTEGER;
EXPLAIN DROP TYPE d4;
-- msg: CREATE TYPE 1
-- error 42601: syntax error: the source type of a distinct type must be a predefined type
-- error 42P01: no such type: ":memory:".PUBLIC.MISSING
-- error 3F000: invalid schema name: NOPE
-- msg: DROP TYPE 1
-- msg: CREATE DOMAIN 1
-- error 42601: syntax error: the source type of a distinct type must be a predefined type
-- error 42601: syntax error: Cannot EXPLAIN CREATE TYPE
-- error 42601: syntax error: Cannot EXPLAIN DROP TYPE

-- # A distinct type can be cast only to and from its source type, not to a
-- # character string or another type.
CREATE TYPE s AS VARCHAR(5);
SELECT CAST(CAST('abc' AS VARCHAR(5)) AS s);
SELECT CAST(CAST(CAST('abc' AS VARCHAR(5)) AS s) AS VARCHAR(5));
SELECT CAST(CAST(CAST('abc' AS VARCHAR(5)) AS s) AS VARCHAR(10));
SELECT CAST(CAST(CAST('abc' AS VARCHAR(5)) AS s) AS s);
-- msg: CREATE TYPE 1
-- COL1: abc
-- COL1: abc
-- error 42846: cannot coerce "PUBLIC"."S" to CHARACTER VARYING(10)
-- COL1: abc
-- # DROP TYPE CASCADE also drops a generated column that uses the type.
CREATE TYPE dg AS INTEGER;
CREATE TABLE tg (a dg, b dg GENERATED ALWAYS AS (a), c INTEGER);
DROP TYPE dg CASCADE;
SELECT column_name FROM information_schema.columns WHERE table_name = 'TG';
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: DROP TYPE 1
-- COLUMN_NAME: C
-- # A ROLLBACK removes a distinct type that the transaction created.
START TRANSACTION;
CREATE TYPE rt AS INTEGER;
ROLLBACK;
SELECT COUNT(*) FROM information_schema.user_defined_types WHERE user_defined_type_name = 'RT';
-- msg: START TRANSACTION
-- msg: CREATE TYPE 1
-- msg: ROLLBACK
-- COL1: 0
-- # A cast to a distinct type is only from its source type, and a cast from
-- # it is only to its source type. A type that has the source type in its
-- # precedence list, such as SMALLINT for INTEGER, is also fine.
CREATE TYPE d AS INTEGER;
VALUES CAST('7' AS d);
VALUES CAST(CAST(7 AS d) AS VARCHAR(5));
VALUES CAST(CAST(7 AS d) AS BIGINT);
VALUES CAST(CAST(7 AS d) AS INTEGER);
VALUES CAST(CAST(7 AS SMALLINT) AS d);
-- msg: CREATE TYPE 1
-- error 42846: cannot coerce CHARACTER(1) to "PUBLIC"."D"
-- error 42846: cannot coerce "PUBLIC"."D" to CHARACTER VARYING(5)
-- error 42846: cannot coerce "PUBLIC"."D" to BIGINT
-- COL1: 7
-- COL1: 7

-- # FINAL is accepted for a distinct type, where it is implicit.
CREATE TYPE fin AS INTEGER FINAL;
CREATE TYPE not_fin AS INTEGER NOT FINAL;
DROP TYPE fin;
-- msg: CREATE TYPE 1
-- error 42601: syntax error: unexpected NOT at line 1, column 32 near "not_fin AS INTEGER NOT FINAL"
-- msg: DROP TYPE 1

-- # COALESCE keeps the distinct type of its arguments.
CREATE TYPE d AS INTEGER;
VALUES COALESCE(CAST(1 AS d), CAST(2 AS d));
VALUES COALESCE(CAST(NULL AS d), CAST(2 AS d));
VALUES COALESCE(CAST(1 AS d), 2);
-- msg: CREATE TYPE 1
-- COL1: 1
-- COL1: 2
-- error 42804: data type mismatch in argument 2 of COALESCE: expected "PUBLIC"."D" but got INTEGER
