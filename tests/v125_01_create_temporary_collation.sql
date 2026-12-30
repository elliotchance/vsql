-- # A temporary collation is in a schema, and the schema cannot have a different
-- # collation with the same name. A COLLATE without a schema does not find it.
/* extensions V020-09 V125-01 V303-02 */
CREATE COLLATION p FOR utf8 FROM ucs_basic;
CREATE TEMPORARY COLLATION p FOR utf8 FROM ucs_basic;
CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci NO PAD;
CREATE COLLATION ci FOR utf8 FROM ucs_basic;
CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic;
VALUES 'a' COLLATE public.ci = 'A';
VALUES 'a' COLLATE ci = 'A';
VALUES COLLATION FOR ('a' COLLATE public.ci);
VALUES 'a' COLLATE public.ci = 'a ';
VALUES CAST('a' AS VARCHAR(5) COLLATE public.ci) = 'A';
VALUES CAST('a' AS VARCHAR(5) COLLATE public.nope) = 'A';
CREATE TEMPORARY COLLATION copy1 FOR utf8 FROM public.p;
CREATE TEMPORARY COLLATION copy2 FOR utf8 FROM public.ci PAD SPACE;
VALUES ROW('a' COLLATE public.copy1 = 'A', 'a' COLLATE public.copy2 = 'A ');
CREATE COLLATION copy3 FOR utf8 FROM public.copy2;
COMMENT ON COLLATION ci IS 'c';
SELECT object_name, character_value FROM vsql.object_properties;
SELECT collation_schema, collation_name, pad_attribute FROM information_schema.collations WHERE collation_schema = 'PUBLIC';
CREATE SCHEMA s;
CREATE TEMPORARY COLLATION s.ci FOR utf8 FROM ucs_basic;
VALUES 'a' COLLATE s.ci = 'A';
CREATE TEMPORARY COLLATION nope.ci FOR utf8 FROM ucs_basic;
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
DROP COLLATION ci RESTRICT;
DROP COLLATION ci RESTRICT;
VALUES 'a' COLLATE public.ci = 'A';
-- msg: CREATE COLLATION 1
-- error 42710: duplicate collation: ":memory:".PUBLIC.P
-- msg: CREATE COLLATION 1
-- error 42710: duplicate collation: ":memory:".PUBLIC.CI
-- error 42710: duplicate collation: ":memory:".PUBLIC.CI
-- COL1: TRUE
-- error 42704: no such collation: INFORMATION_SCHEMA.CI
-- COL1: PUBLIC.CI
-- COL1: FALSE
-- COL1: TRUE
-- error 42704: no such collation: PUBLIC.NOPE
-- msg: CREATE COLLATION 1
-- msg: CREATE COLLATION 1
-- COL1: FALSE COL2: TRUE
-- error 42704: no such collation: PUBLIC.COPY2
-- msg: COMMENT
-- OBJECT_NAME: "PUBLIC"."CI" CHARACTER_VALUE: c
-- COLLATION_SCHEMA: PUBLIC COLLATION_NAME: P PAD_ATTRIBUTE: PAD SPACE
-- COLLATION_SCHEMA: PUBLIC COLLATION_NAME: CI PAD_ATTRIBUTE: NO PAD
-- COLLATION_SCHEMA: PUBLIC COLLATION_NAME: COPY1 PAD_ATTRIBUTE: PAD SPACE
-- COLLATION_SCHEMA: PUBLIC COLLATION_NAME: COPY2 PAD_ATTRIBUTE: PAD SPACE
-- msg: CREATE SCHEMA 1
-- msg: CREATE COLLATION 1
-- COL1: FALSE
-- error 3F000: invalid schema name: NOPE
-- error 2BP01: dependent objects still exist on S
-- msg: DROP SCHEMA 1
-- msg: DROP COLLATION 1
-- error 42704: no such collation: ":memory:".PUBLIC.CI
-- error 42704: no such collation: PUBLIC.CI

-- # The definition of a permanent object cannot use a temporary collation.
/* extensions V125-01 V303-02 */
CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE TABLE t (x VARCHAR(5) COLLATE public.ci);
CREATE TABLE t (x VARCHAR(5) CHECK (x COLLATE public.ci = 'A'));
CREATE TABLE t (x VARCHAR(5) CHECK (CAST(x AS VARCHAR(5) COLLATE public.ci) = 'A'));
CREATE VIEW v (x) AS VALUES 'a' COLLATE public.ci = 'A';
CREATE FUNCTION f(a VARCHAR(5)) RETURNS BOOLEAN CONTAINS SQL RETURN a COLLATE public.ci = 'A';
CREATE TABLE t (x VARCHAR(5));
ALTER TABLE t ADD COLUMN y VARCHAR(5) COLLATE public.ci;
ALTER TABLE t ALTER COLUMN x SET DATA TYPE VARCHAR(6) COLLATE public.ci;
-- msg: CREATE COLLATION 1
-- error 42704: no such collation: PUBLIC.CI
-- error 42704: no such collation: PUBLIC.CI
-- error 42704: no such collation: PUBLIC.CI
-- error 42704: no such collation: PUBLIC.CI
-- error 42704: no such collation: PUBLIC.CI
-- msg: CREATE TABLE 1
-- error 42704: no such collation: PUBLIC.CI
-- error 42704: no such collation: PUBLIC.CI

-- # A temporary table, view and function, and DROP with dependents.
/* extensions V013-01 V103-04 V122-02 V123-01 V125-01 */
CREATE COLLATION p FOR utf8 FROM ucs_basic_ci;
CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE TEMPORARY TABLE t (x VARCHAR(5) COLLATE public.ci PRIMARY KEY, y VARCHAR(5) CHECK (y COLLATE public.ci <> 'bad'));
CREATE TEMPORARY TABLE u (x VARCHAR(5) COLLATE public.p);
CREATE TEMPORARY TABLE u (x VARCHAR(5) CHECK (x COLLATE public.p <> 'bad'));
INSERT INTO u VALUES ('Bad');
INSERT INTO t VALUES ('a', 'b');
INSERT INTO t VALUES ('A', 'b');
INSERT INTO t VALUES ('c', 'BAD');
SELECT * FROM t WHERE x = 'A';
SHOW CREATE TABLE t;
SELECT collation_catalog, collation_schema, collation_name FROM information_schema.columns WHERE table_name = 'T' AND column_name = 'X';
CREATE TEMPORARY VIEW v (x) AS VALUES 'a' COLLATE public.ci = 'A';
CREATE TEMPORARY FUNCTION f(a VARCHAR(5)) RETURNS BOOLEAN CONTAINS SQL RETURN a COLLATE public.ci = 'A';
SELECT * FROM v;
VALUES f('a');
START TRANSACTION;
CREATE TEMPORARY COLLATION other FOR utf8 FROM ucs_basic_ci;
ROLLBACK;
VALUES 'a' COLLATE public.other = 'A';
SELECT * FROM t WHERE x = 'A';
DROP COLLATION ci RESTRICT;
DROP COLLATION ci CASCADE;
SELECT * FROM t WHERE x = 'A';
SELECT * FROM v;
VALUES f('a');
-- msg: CREATE COLLATION 1
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- error 42704: no such collation: PUBLIC.P
-- msg: CREATE TABLE 1
-- error 23514: violates check constraint: CHECK (X COLLATE "PUBLIC"."P" <> 'bad') on ":memory:".PUBLIC.U
-- msg: INSERT 1
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- error 23514: violates check constraint: CHECK (Y COLLATE "PUBLIC"."CI" <> 'bad') on ":memory:".PUBLIC.T
-- X: a Y: b
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."T" (
--   "X" CHARACTER VARYING(5) COLLATE "PUBLIC"."CI" NOT NULL,
--   "Y" CHARACTER VARYING(5),
--   PRIMARY KEY ("X"),
--   CHECK (Y COLLATE "PUBLIC"."CI" <> 'bad')
-- );
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: PUBLIC COLLATION_NAME: CI
-- msg: CREATE VIEW 1
-- msg: CREATE FUNCTION 1
-- X: TRUE
-- COL1: TRUE
-- msg: START TRANSACTION
-- msg: CREATE COLLATION 1
-- msg: ROLLBACK
-- error 42704: no such collation: PUBLIC.OTHER
-- X: a Y: b
-- error 2BP01: dependent objects still exist on PUBLIC.CI
-- msg: DROP COLLATION 1
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- error 42883: function does not exist: F(CHARACTER(1))

-- # A new table can copy a column only when it can use the collation.
/* extensions V013-01 V103-04 V125-01 */
CREATE COLLATION p FOR utf8 FROM ucs_basic_ci;
CREATE TABLE s (x VARCHAR(5) COLLATE public.p, y INTEGER);
CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE TEMPORARY TABLE t (x VARCHAR(5) COLLATE public.ci, y VARCHAR(5) COLLATE ucs_basic_ci);
CREATE TABLE u AS (SELECT x FROM t) WITH NO DATA;
CREATE TABLE u (LIKE t);
CREATE TABLE u AS (SELECT y FROM t) WITH NO DATA;
CREATE TEMPORARY TABLE v AS (SELECT x FROM t) WITH NO DATA;
CREATE TEMPORARY TABLE mixed AS (SELECT CASE WHEN x IS NULL THEN x ELSE y END AS z FROM t) WITH NO DATA;
SHOW CREATE TABLE mixed;
CREATE TEMPORARY TABLE w AS (SELECT x FROM s) WITH NO DATA;
CREATE TEMPORARY TABLE w AS (SELECT y FROM s) WITH NO DATA;
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- error 42704: no such collation: PUBLIC.CI
-- error 42704: no such collation: PUBLIC.CI
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."MIXED" (
--   "Z" CHARACTER VARYING(5)
-- );
-- error 42704: no such collation: PUBLIC.P
-- msg: CREATE TABLE 1

-- # SET COLLATION.
/* extensions V125-01 */
CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci;
SET COLLATION 'public.ci';
VALUES 'a' = 'A';
SET COLLATION 'ci';
SET COLLATION 'public.nope';
-- msg: CREATE COLLATION 1
-- msg: SET COLLATION
-- COL1: TRUE
-- error 2H000: invalid collation name: ci
-- error 2H000: invalid collation name: public.nope

-- # A different connection cannot create a permanent collation with the name.
/* extensions V125-01 */
/* connection 1 */
CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci;
/* connection 2 */
CREATE COLLATION ci FOR utf8 FROM ucs_basic;
CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic;
VALUES 'a' COLLATE public.ci = 'A';
/* connection 1 */
VALUES 'a' COLLATE public.ci = 'A';
-- 1: msg: CREATE COLLATION 1
-- 2: error 42710: duplicate collation: "test".PUBLIC.CI is a temporary object of another connection
-- 2: msg: CREATE COLLATION 1
-- 2: COL1: FALSE
-- 1: COL1: TRUE

-- # The flagger.
/* extensions V125-01 */
/* flags */
CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci;
-- #flags F690, V125-01
-- msg: CREATE COLLATION 1
