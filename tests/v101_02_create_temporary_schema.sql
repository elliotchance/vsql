-- # An object in a temporary schema must be TEMPORARY, and the statement must have
-- # the word.
/* extensions V101-02 V103-01 V103-04 */
CREATE TEMPORARY SCHEMA tmp;
CREATE TABLE tmp.t (x INTEGER);
CREATE VIEW tmp.v AS SELECT x FROM (VALUES 1) AS t (x);
CREATE SEQUENCE tmp.s;
CREATE FUNCTION tmp.f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN a;
CREATE DOMAIN tmp.d AS INTEGER;
CREATE COLLATION tmp.c FOR utf8 FROM ucs_basic_ci;
CREATE CHARACTER SET tmp.latin GET utf8;
CREATE TRANSLATION tmp.tr FOR utf8 TO utf8 FROM TRANSLATE_NFC;
CREATE TEMPORARY TABLE tmp.t (x INTEGER);
CREATE TEMPORARY TABLE tmp.t (x INTEGER);
CREATE TEMPORARY TABLE IF NOT EXISTS tmp.t (x INTEGER);
CREATE TABLE tmp.t (x INTEGER);
INSERT INTO tmp.t VALUES (1);
SELECT tmp.t.x FROM tmp.t;
SELECT * FROM t;
-- msg: CREATE SCHEMA 1
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.T
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.V
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.S
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.F
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.D
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.C
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.LATIN
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.TR
-- msg: CREATE TABLE 1
-- error 42P07: duplicate table: ":memory:".TMP.T
-- msg: CREATE TABLE 0
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.T
-- msg: INSERT 1
-- X: 1
-- error 42P01: no such table: ":memory:".PUBLIC.T

-- # The name of the schema.
/* extensions V008-01 V101-01 V101-02 V103-04 */
CREATE SCHEMA s;
CREATE TEMPORARY SCHEMA tmp;
CREATE TEMPORARY SCHEMA tmp;
CREATE TEMPORARY SCHEMA IF NOT EXISTS tmp;
CREATE TEMPORARY SCHEMA public;
CREATE TEMPORARY SCHEMA information_schema;
CREATE TEMPORARY SCHEMA ":memory:".x;
CREATE TEMPORARY SCHEMA nope.x;
CREATE TEMPORARY SCHEMA s;
CREATE TEMPORARY SCHEMA IF NOT EXISTS s;
CREATE SCHEMA tmp;
CREATE SCHEMA IF NOT EXISTS tmp;
CREATE TEMPORARY TABLE s.t (x INTEGER);
SELECT catalog_name, schema_name, default_character_set_name FROM information_schema.schemata;
SHOW SCHEMAS;
DROP SCHEMA public CASCADE;
CREATE TEMPORARY SCHEMA public DEFAULT CHARACTER SET sql_character;
SELECT schema_name, default_character_set_name FROM information_schema.schemata;
/* out */
-- msg: CREATE SCHEMA 1
-- msg: CREATE SCHEMA 1
-- error 42P06: duplicate schema: TMP
-- msg: CREATE SCHEMA 0
-- error 42P06: duplicate schema: PUBLIC
-- error 42P06: duplicate schema: INFORMATION_SCHEMA
-- msg: CREATE SCHEMA 1
-- error 3D000: invalid catalog name: NOPE
-- error 42P06: duplicate schema: S
-- msg: CREATE SCHEMA 0
-- error 42P06: duplicate schema: TMP
-- msg: CREATE SCHEMA 0
-- msg: CREATE TABLE 1
-- CATALOG_NAME: :memory: SCHEMA_NAME: INFORMATION_SCHEMA DEFAULT_CHARACTER_SET_NAME: UTF8
-- CATALOG_NAME: :memory: SCHEMA_NAME: PUBLIC DEFAULT_CHARACTER_SET_NAME: UTF8
-- CATALOG_NAME: :memory: SCHEMA_NAME: S DEFAULT_CHARACTER_SET_NAME: UTF8
-- CATALOG_NAME: :memory: SCHEMA_NAME: VSQL DEFAULT_CHARACTER_SET_NAME: UTF8
-- CATALOG_NAME: :memory: SCHEMA_NAME: TMP DEFAULT_CHARACTER_SET_NAME: UTF8
-- CATALOG_NAME: :memory: SCHEMA_NAME: X DEFAULT_CHARACTER_SET_NAME: UTF8
-- SCHEMA_NAME: INFORMATION_SCHEMA
-- SCHEMA_NAME: PUBLIC
-- SCHEMA_NAME: S
-- SCHEMA_NAME: TMP
-- SCHEMA_NAME: VSQL
-- SCHEMA_NAME: X
-- msg: DROP SCHEMA 1
-- msg: CREATE SCHEMA 1
-- SCHEMA_NAME: INFORMATION_SCHEMA DEFAULT_CHARACTER_SET_NAME: UTF8
-- SCHEMA_NAME: S DEFAULT_CHARACTER_SET_NAME: UTF8
-- SCHEMA_NAME: VSQL DEFAULT_CHARACTER_SET_NAME: UTF8
-- SCHEMA_NAME: PUBLIC DEFAULT_CHARACTER_SET_NAME: SQL_CHARACTER
-- SCHEMA_NAME: TMP DEFAULT_CHARACTER_SET_NAME: UTF8
-- SCHEMA_NAME: X DEFAULT_CHARACTER_SET_NAME: UTF8
-- #out CREATE SCHEMA "S";

-- # SET SCHEMA. A new temporary object without a schema is in the temporary schema.
/* extensions V101-02 V103-04 V123-01 */
CREATE TEMPORARY SCHEMA tmp;
CREATE TABLE t (y INTEGER);
INSERT INTO t VALUES (2);
SET SCHEMA 'tmp';
CREATE TABLE t (x INTEGER);
CREATE TEMPORARY TABLE t (x INTEGER);
INSERT INTO t VALUES (1);
VALUES ROW(CURRENT_CATALOG, CURRENT_SCHEMA);
SELECT * FROM t;
SELECT * FROM tmp.t;
SELECT * FROM public.t;
CREATE TEMPORARY VIEW v AS SELECT x FROM t;
SET SCHEMA 'public';
SELECT * FROM t;
SELECT * FROM tmp.v;
SET SCHEMA '":memory:".tmp';
DROP SCHEMA tmp CASCADE;
SELECT * FROM t;
CREATE TEMPORARY TABLE t (x INTEGER);
SET SCHEMA 'tmp';
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: SET SCHEMA 1
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.T
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: :memory: COL2: TMP
-- X: 1
-- X: 1
-- Y: 2
-- msg: CREATE VIEW 1
-- msg: SET SCHEMA 1
-- Y: 2
-- X: 1
-- msg: SET SCHEMA 1
-- msg: DROP SCHEMA 1
-- error 3F000: invalid schema name: TMP
-- error 3F000: invalid schema name: TMP
-- error 3F000: invalid schema name: TMP

-- # DROP SCHEMA, also with an object in a different schema that uses the schema.
/* extensions V101-02 V102-01 V103-04 V123-01 */
CREATE TEMPORARY SCHEMA tmp;
CREATE TEMPORARY TABLE tmp.t (x INTEGER);
CREATE TEMPORARY VIEW v AS SELECT x FROM tmp.t;
DROP SCHEMA tmp RESTRICT;
DROP SCHEMA tmp CASCADE;
DROP SCHEMA tmp CASCADE;
DROP SCHEMA IF EXISTS tmp CASCADE;
SELECT * FROM tmp.t;
SELECT * FROM v;
CREATE SCHEMA tmp;
CREATE TABLE tmp.t (x INTEGER);
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on TMP
-- msg: DROP SCHEMA 1
-- error 3F000: invalid schema name: TMP
-- msg: DROP SCHEMA 0
-- error 3F000: invalid schema name: TMP
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1

-- # The other types of objects.
/* extensions V002-01 V003-01 V013-01 V020-04 V101-02 V103-04 V106-02 V122-01 V122-02 V124-01 V125-01 V126-01 */
CREATE TEMPORARY SCHEMA a;
CREATE TEMPORARY SEQUENCE a.s;
CREATE TABLE n (x INTEGER);
INSERT INTO n VALUES (NEXT VALUE FOR a.s);
VALUES CURRVAL('a.s');
ALTER SEQUENCE a.s RESTART WITH 7;
INSERT INTO n VALUES (NEXT VALUE FOR a.s);
SELECT * FROM n;
CREATE TEMPORARY FUNCTION a.f(p INTEGER) RETURNS INTEGER CONTAINS SQL RETURN p + 1;
VALUES a.f(2);
CREATE TEMPORARY FUNCTION g(p INTEGER) RETURNS INTEGER CONTAINS SQL RETURN a.f(p) * 10;
CREATE OR REPLACE TEMPORARY FUNCTION a.f(p INTEGER) RETURNS INTEGER CONTAINS SQL RETURN p + 2;
VALUES g(1);
DROP FUNCTION a.f RESTRICT;
DROP FUNCTION a.f CASCADE;
VALUES g(1);
CREATE TEMPORARY DOMAIN a.d AS INTEGER;
VALUES CAST('6' AS a.d);
CREATE TABLE q (x a.d);
SHOW CREATE TABLE q;
CREATE TEMPORARY TABLE r (x a.d);
SHOW CREATE TABLE r;
DROP DOMAIN a.d CASCADE;
CREATE TEMPORARY TABLE a.i (x INTEGER);
CREATE INDEX i ON a.i (x);
COMMENT ON INDEX a.i IS 'index';
DROP INDEX a.i;
DROP INDEX a.i;
CREATE TEMPORARY COLLATION a.ci FOR utf8 FROM ucs_basic_ci;
VALUES 'a' COLLATE a.ci = 'A';
CREATE TABLE t (x VARCHAR(5) COLLATE a.ci);
DROP COLLATION a.ci CASCADE;
CREATE TEMPORARY CHARACTER SET a.latin GET utf8;
VALUES CAST('abc' AS VARCHAR(10) CHARACTER SET a.latin);
CREATE TABLE t (x VARCHAR(5) CHARACTER SET a.latin);
DROP CHARACTER SET a.latin;
-- msg: CREATE SCHEMA 1
-- msg: CREATE SEQUENCE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: 1
-- msg: ALTER SEQUENCE 1
-- msg: INSERT 1
-- X: 1
-- X: 7
-- msg: CREATE FUNCTION 1
-- COL1: 3
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: 30
-- error 2BP01: dependent objects still exist on ":memory:".A.F
-- msg: DROP FUNCTION 1
-- error 42883: function does not exist: G(INTEGER)
-- msg: CREATE DOMAIN 1
-- COL1: 6
-- msg: CREATE TABLE 1
-- DEFINITION: CREATE TABLE "PUBLIC"."Q" (
--   "X" INTEGER
-- );
-- msg: CREATE TABLE 1
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."R" (
--   "X" "A"."D"
-- );
-- msg: DROP DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: COMMENT
-- msg: DROP INDEX 1
-- error 42704: no such index: ":memory:".A.I
-- msg: CREATE COLLATION 1
-- COL1: TRUE
-- error 42704: no such collation: A.CI
-- msg: DROP COLLATION 1
-- msg: CREATE CHARACTER SET 1
-- COL1: abc
-- error 2C000: invalid character set name: A.LATIN
-- msg: DROP CHARACTER SET 1

-- # Constraints, ALTER TABLE, VACUUM, COMMENT, SHOW CREATE and CREATE TABLE AS.
/* extensions V004-01 V010-01 V010-03 V013-01 V020-01 V020-05 V101-02 V103-04 */
CREATE TEMPORARY SCHEMA a;
CREATE TEMPORARY TABLE a.t (x INTEGER PRIMARY KEY, CHECK (x < 10));
CREATE TEMPORARY TABLE a.u (x INTEGER REFERENCES a.t, CONSTRAINT dd UNIQUE (x) DEFERRABLE);
INSERT INTO a.t VALUES (2), (3);
INSERT INTO a.t VALUES (20);
INSERT INTO a.u VALUES (9);
START TRANSACTION;
SET CONSTRAINTS a.dd DEFERRED;
SET CONSTRAINTS dd DEFERRED;
COMMIT;
SHOW CREATE TABLE a.u;
CREATE TEMPORARY TABLE a.c AS (SELECT x FROM a.t) WITH DATA;
SELECT * FROM a.c;
ALTER TABLE a.t ADD COLUMN y INTEGER DEFAULT 1;
UPDATE a.t SET y = 5 WHERE a.t.x = 3;
DELETE FROM a.t WHERE x = 2;
SELECT * FROM a.t;
VACUUM ON SCHEMA a;
VACUUM ON TABLE a.t;
COMMENT ON SCHEMA a IS 'schema a';
COMMENT ON SCHEMA nope IS 'no schema';
COMMENT ON TABLE a.t IS 'table t';
SELECT object_type, object_name, character_value FROM vsql.object_properties WHERE property_name = 'COMMENT';
SELECT table_schema, table_name, table_type FROM information_schema.tables WHERE table_schema = 'A';
SHOW TABLES IN a;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- error 23514: violates check constraint: CHECK (X < 10) on ":memory:".A.T
-- error 23503: violates foreign key constraint: FOREIGN KEY (X) REFERENCES ":memory:".A.T (X) on ":memory:".A.U
-- msg: START TRANSACTION
-- msg: SET CONSTRAINTS
-- error 42704: no such constraint: DD
-- msg: COMMIT
-- DEFINITION: CREATE TEMPORARY TABLE "A"."U" (
--   "X" INTEGER,
--   CONSTRAINT "DD" UNIQUE ("X") DEFERRABLE,
--   FOREIGN KEY ("X") REFERENCES "A"."T" ("X")
-- );
-- msg: CREATE TABLE 1
-- X: 2
-- X: 3
-- msg: ALTER TABLE 1
-- msg: UPDATE 1
-- msg: DELETE 1
-- X: 3 Y: 5
-- msg: VACUUM 2 0
-- msg: VACUUM 1 0
-- msg: COMMENT
-- error 3F000: invalid schema name: NOPE
-- msg: COMMENT
-- OBJECT_TYPE: TABLE OBJECT_NAME: "A"."T" CHARACTER_VALUE: table t
-- OBJECT_TYPE: SCHEMA OBJECT_NAME: "A" CHARACTER_VALUE: schema a
-- TABLE_SCHEMA: A TABLE_NAME: C TABLE_TYPE: LOCAL TEMPORARY
-- TABLE_SCHEMA: A TABLE_NAME: T TABLE_TYPE: LOCAL TEMPORARY
-- TABLE_SCHEMA: A TABLE_NAME: U TABLE_TYPE: LOCAL TEMPORARY
-- TABLE_NAME: C
-- TABLE_NAME: T
-- TABLE_NAME: U

-- # The definition of a permanent object cannot use a temporary schema.
/* extensions V101-02 V103-04 V122-02 */
CREATE TEMPORARY SCHEMA a;
CREATE TEMPORARY TABLE a.t (x INTEGER);
CREATE TEMPORARY FUNCTION a.f() RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE VIEW v AS SELECT * FROM a.t;
CREATE FUNCTION g() RETURNS INTEGER CONTAINS SQL RETURN a.f();
CREATE TABLE r (x INTEGER REFERENCES a.t);
CREATE TABLE r (x INTEGER, CHECK (a.f() = x));
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE FUNCTION 1
-- error 3F000: invalid schema name: A
-- error 3F000: invalid schema name: A
-- error 0A000: FOREIGN KEY cannot be between a temporary table and a permanent table: ":memory:".A.T
-- error 3F000: invalid schema name: A

-- # The elements of CREATE TEMPORARY SCHEMA must also be TEMPORARY.
/* extensions V101-02 V103-04 V106-02 V123-01 V124-01 V125-01 V126-01 */
CREATE TEMPORARY SCHEMA a CREATE TABLE t (x INTEGER);
SELECT * FROM a.t;
CREATE TEMPORARY SCHEMA a DEFAULT CHARACTER SET sql_character CREATE TEMPORARY TABLE t (x INTEGER REFERENCES u, y VARCHAR(5)) CREATE TEMPORARY TABLE u (x INTEGER PRIMARY KEY) CREATE TEMPORARY VIEW v AS SELECT x FROM u CREATE TEMPORARY SEQUENCE s CREATE TEMPORARY DOMAIN d AS VARCHAR(5) CREATE TEMPORARY CHARACTER SET latin GET utf8 CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci;
INSERT INTO a.t VALUES (1, 'a');
INSERT INTO a.u VALUES (1);
INSERT INTO a.t VALUES (1, 'a');
INSERT INTO a.t VALUES (1, 'é');
ALTER TABLE a.t ADD COLUMN z VARCHAR(5);
INSERT INTO a.t VALUES (1, 'a', 'é');
VALUES CAST('é' AS a.d);
SELECT * FROM a.v;
VALUES 'a' COLLATE a.ci = 'A';
CREATE TEMPORARY SCHEMA b CREATE TEMPORARY TABLE a.x (x INTEGER);
CREATE TEMPORARY SCHEMA b CREATE TRANSLATION t FOR utf8 TO utf8 FROM TRANSLATE_NFC;
CREATE SCHEMA b CREATE TEMPORARY TABLE t (x INTEGER);
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".A.T
-- error 3F000: invalid schema name: A
-- msg: CREATE SCHEMA 1
-- error 23503: violates foreign key constraint: FOREIGN KEY (X) REFERENCES ":memory:".A.U (X) on ":memory:".A.T
-- msg: INSERT 1
-- msg: INSERT 1
-- error 22021: character not in repertoire: U+00E9 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER
-- msg: ALTER TABLE 1
-- error 22021: character not in repertoire: U+00E9 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER
-- error 22021: character not in repertoire: U+00E9 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER
-- X: 1
-- COL1: TRUE
-- error 42601: syntax error: A.X must be in schema B
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".B.T
-- error 42601: syntax error: unexpected CREATE at line 1, column 17 near "CREATE SCHEMA b CREATE TEMPORARY"

-- # Transactions and savepoints.
/* extensions V101-02 V103-04 */
START TRANSACTION;
CREATE TEMPORARY SCHEMA b;
CREATE TEMPORARY TABLE b.t (x INTEGER);
SAVEPOINT p;
DROP SCHEMA b CASCADE;
SELECT * FROM b.t;
ROLLBACK TO SAVEPOINT p;
SELECT COUNT(*) FROM b.t;
ROLLBACK;
SELECT * FROM b.t;
CREATE SCHEMA b;
CREATE TEMPORARY TABLE b.t (x INTEGER);
CREATE TABLE b.u (x INTEGER);
-- msg: START TRANSACTION
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: SAVEPOINT
-- msg: DROP SCHEMA 1
-- error 3F000: invalid schema name: B
-- msg: ROLLBACK
-- COL1: 0
-- msg: ROLLBACK
-- error 3F000: invalid schema name: B
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1

-- # Only the connection that creates the schema can use it. A different connection
-- # cannot create a permanent schema with the name.
/* extensions V101-02 V103-04 */
/* connection 1 */
CREATE TEMPORARY SCHEMA tmp;
CREATE TEMPORARY TABLE tmp.t (x INTEGER);
/* connection 2 */
SELECT * FROM tmp.t;
CREATE SCHEMA tmp;
CREATE TEMPORARY SCHEMA tmp;
CREATE TEMPORARY TABLE tmp.t (y INTEGER);
INSERT INTO tmp.t VALUES (1);
/* connection 1 */
SELECT COUNT(*) FROM tmp.t;
DROP SCHEMA tmp CASCADE;
CREATE SCHEMA tmp;
/* connection 2 */
DROP SCHEMA tmp CASCADE;
CREATE SCHEMA tmp;
-- 1: msg: CREATE SCHEMA 1
-- 1: msg: CREATE TABLE 1
-- 2: error 3F000: invalid schema name: TMP
-- 2: error 42P06: duplicate schema: TMP is a temporary schema of another connection
-- 2: msg: CREATE SCHEMA 1
-- 2: msg: CREATE TABLE 1
-- 2: msg: INSERT 1
-- 1: COL1: 0
-- 1: msg: DROP SCHEMA 1
-- 1: error 42P06: duplicate schema: TMP is a temporary schema of another connection
-- 2: msg: DROP SCHEMA 1
-- 2: msg: CREATE SCHEMA 1

-- # A transaction cannot create a temporary schema while a different transaction
-- # creates a permanent schema with the name.
/* extensions V101-02 */
/* connection 1 */
START TRANSACTION;
CREATE SCHEMA tmp;
/* connection 2 */
CREATE TEMPORARY SCHEMA tmp;
/* connection 1 */
ROLLBACK;
/* connection 2 */
CREATE TEMPORARY SCHEMA tmp;
-- 1: msg: START TRANSACTION
-- 1: msg: CREATE SCHEMA 1
-- 2: error 40001: serialization failure: another connection has a transaction that must finish first
-- 1: msg: ROLLBACK
-- 2: msg: CREATE SCHEMA 1

-- # The flagger.
/* extensions V101-02 */
/* flags */
CREATE TEMPORARY SCHEMA tmp;
-- #flags F171, V101-02
-- msg: CREATE SCHEMA 1
