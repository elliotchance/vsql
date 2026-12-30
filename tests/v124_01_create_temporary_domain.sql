-- # A temporary domain is in a schema, and the schema cannot have a different
-- # domain with the same name.
/* extensions V124-01 */
CREATE DOMAIN p AS VARCHAR(5);
CREATE TEMPORARY DOMAIN p AS INTEGER;
CREATE TEMPORARY DOMAIN d AS NUMERIC(5, 2);
CREATE DOMAIN d AS INTEGER;
CREATE TEMPORARY DOMAIN d AS INTEGER;
VALUES CAST(12 AS d);
VALUES CAST(12 AS public.d);
CREATE TEMPORARY DOMAIN e AS d;
CREATE SCHEMA s;
CREATE TEMPORARY DOMAIN s.d AS VARCHAR(5);
VALUES CAST(12 AS s.d) || 'x';
CREATE TEMPORARY DOMAIN nope.d AS INTEGER;
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
DROP DOMAIN d;
DROP DOMAIN d;
VALUES CAST(12 AS d);
-- msg: CREATE DOMAIN 1
-- error 42710: duplicate domain: ":memory:".PUBLIC.P
-- msg: CREATE DOMAIN 1
-- error 42710: duplicate domain: ":memory:".PUBLIC.D
-- error 42710: duplicate domain: ":memory:".PUBLIC.D
-- COL1: 12.00
-- COL1: 12.00
-- error 42601: syntax error: unexpected identifier at line 1, column 30 near "DOMAIN e AS d"
-- msg: CREATE SCHEMA 1
-- msg: CREATE DOMAIN 1
-- COL1: 12x
-- error 3F000: invalid schema name: NOPE
-- error 2BP01: dependent objects still exist on S
-- msg: DROP SCHEMA 1
-- msg: DROP DOMAIN 1
-- error 42704: no such domain: ":memory:".PUBLIC.D
-- error 42704: no such data type: D

-- # The definition of a permanent view or function, and an expression of a
-- # permanent table, does not find a temporary domain.
/* extensions V124-01 */
CREATE TEMPORARY DOMAIN d AS NUMERIC(5, 2);
CREATE TABLE t (x INTEGER CHECK (CAST(x AS d) > 0));
CREATE VIEW v (x) AS VALUES CAST(1 AS d);
CREATE FUNCTION f(a INTEGER) RETURNS NUMERIC(5, 2) CONTAINS SQL RETURN CAST(a AS d);
-- msg: CREATE DOMAIN 1
-- error 42704: no such data type: D
-- error 42704: no such data type: D
-- error 42704: no such data type: D

-- # A column of a permanent table can use a temporary domain, but it only keeps the
-- # data type. Thus, DROP DOMAIN does not find the table.
/* extensions V013-01 V124-01 */
CREATE TEMPORARY DOMAIN d AS NUMERIC(5, 2);
CREATE TABLE t (x d);
ALTER TABLE t ADD COLUMN y d;
SHOW CREATE TABLE t;
DROP DOMAIN d;
INSERT INTO t VALUES (1, 2);
SELECT * FROM t;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: ALTER TABLE 1
-- DEFINITION: CREATE TABLE "PUBLIC"."T" (
--   "X" NUMERIC(5, 2),
--   "Y" NUMERIC(5, 2)
-- );
-- msg: DROP DOMAIN 1
-- msg: INSERT 1
-- X: 1.00 Y: 2.00

-- # A temporary table, view and function can use a temporary domain and a
-- # permanent domain.
/* extensions V013-01 V103-04 V104-01 V119-01 V122-02 V123-01 V124-01 */
CREATE DOMAIN p AS VARCHAR(5);
CREATE TEMPORARY DOMAIN d AS NUMERIC(5, 2);
CREATE TEMPORARY TABLE t (x d, y p);
INSERT INTO t VALUES (1, 'a');
SELECT * FROM t;
SHOW CREATE TABLE t;
ALTER TABLE t ADD COLUMN z d;
DROP DOMAIN d;
DROP DOMAIN d CASCADE;
SELECT * FROM t;
CREATE TEMPORARY DOMAIN d AS NUMERIC(5, 1);
ALTER TABLE t ADD CHECK (CAST(x AS d) < 10);
INSERT INTO t VALUES (9.96, 'a', 1);
ALTER TABLE t ADD CHECK (CAST(x AS nope) < 10);
DROP DOMAIN d;
DROP TABLE t;
CREATE TEMPORARY VIEW v (x, y) AS VALUES ROW(CAST(1 AS d), CAST(1 AS p));
SELECT * FROM v;
DROP DOMAIN d;
DROP VIEW v;
CREATE TEMPORARY FUNCTION f(a INTEGER) RETURNS NUMERIC(5, 1) CONTAINS SQL RETURN CAST(a AS d);
VALUES f(3);
DROP DOMAIN d CASCADE;
DROP FUNCTION f RESTRICT;
DROP DOMAIN d;
-- msg: CREATE DOMAIN 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 1.00 Y: a
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."T" (
--   "X" "PUBLIC"."D",
--   "Y" CHARACTER VARYING(5)
-- );
-- msg: ALTER TABLE 1
-- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.D: table ":memory:".PUBLIC.T
-- msg: DROP DOMAIN 1
-- X: 1.00 Y: a Z: NULL
-- msg: CREATE DOMAIN 1
-- msg: ALTER TABLE 1
-- msg: INSERT 1
-- error 42704: no such data type: NOPE
-- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.D: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: CREATE VIEW 1
-- X: 1.0 Y: 1
-- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.D: view PUBLIC.V
-- msg: DROP VIEW 1
-- msg: CREATE FUNCTION 1
-- COL1: 3.0
-- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.D: function ":memory:".PUBLIC.F
-- msg: DROP FUNCTION 1
-- msg: DROP DOMAIN 1

-- # A permanent table that copies the column of a temporary table does not keep the
-- # temporary domain. A temporary table does not keep a permanent domain.
/* extensions V013-01 V103-04 V124-01 */
CREATE DOMAIN p AS INTEGER;
CREATE TABLE s (x p);
CREATE TEMPORARY DOMAIN d AS VARCHAR(5);
CREATE TEMPORARY TABLE t (x d);
CREATE TABLE u (LIKE t);
CREATE TABLE v AS (SELECT x FROM t) WITH NO DATA;
CREATE TEMPORARY TABLE w (LIKE s);
CREATE TEMPORARY TABLE x (LIKE t);
SHOW CREATE TABLE u;
SHOW CREATE TABLE v;
SHOW CREATE TABLE w;
SHOW CREATE TABLE x;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- DEFINITION: CREATE TABLE "PUBLIC"."U" (
--   "X" CHARACTER VARYING(5)
-- );
-- DEFINITION: CREATE TABLE "PUBLIC"."V" (
--   "X" CHARACTER VARYING(5)
-- );
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."W" (
--   "X" INTEGER
-- );
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."X" (
--   "X" CHARACTER VARYING(5)
-- );

-- # A ROLLBACK.
/* extensions V124-01 */
START TRANSACTION;
CREATE TEMPORARY DOMAIN d AS INTEGER;
VALUES CAST('1' AS d);
ROLLBACK;
VALUES CAST('1' AS d);
-- msg: START TRANSACTION
-- msg: CREATE DOMAIN 1
-- COL1: 1
-- msg: ROLLBACK
-- error 42704: no such data type: D

-- # The default character set of the schema.
/* extensions V124-01 */
CREATE SCHEMA s DEFAULT CHARACTER SET sql_character;
CREATE TEMPORARY DOMAIN s.d AS VARCHAR(5);
VALUES CAST('é' AS s.d);
-- msg: CREATE SCHEMA 1
-- msg: CREATE DOMAIN 1
-- error 22021: character not in repertoire: U+00E9 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER

-- # A different connection cannot create a permanent domain with the name.
/* extensions V124-01 */
/* connection 1 */
CREATE TEMPORARY DOMAIN d AS INTEGER;
/* connection 2 */
CREATE DOMAIN d AS INTEGER;
CREATE TEMPORARY DOMAIN d AS NUMERIC(5, 2);
VALUES CAST(1 AS d);
/* connection 1 */
VALUES CAST(1 AS d);
-- 1: msg: CREATE DOMAIN 1
-- 2: error 42710: duplicate domain: "test".PUBLIC.D is a temporary object of another connection
-- 2: msg: CREATE DOMAIN 1
-- 2: COL1: 1.00
-- 1: COL1: 1

-- # A temporary domain does not wait for the transaction of a different connection,
-- # because it does not change the file.
/* extensions V124-01 */
/* connection 1 */
CREATE TABLE t (x INTEGER);
START TRANSACTION;
INSERT INTO t VALUES (1);
/* connection 2 */
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
CREATE TEMPORARY DOMAIN d AS INTEGER;
COMMIT;
VALUES CAST('1' AS d);
/* connection 1 */
COMMIT;
CREATE DOMAIN d AS INTEGER;
-- 1: msg: CREATE TABLE 1
-- 1: msg: START TRANSACTION
-- 1: msg: INSERT 1
-- 2: msg: START TRANSACTION
-- 2: msg: CREATE DOMAIN 1
-- 2: msg: COMMIT
-- 2: COL1: 1
-- 1: msg: COMMIT
-- 1: error 42710: duplicate domain: "test".PUBLIC.D is a temporary object of another connection

-- # The DOMAINS and COLUMNS views have the temporary domains of the connection.
/* extensions V103-04 V124-01 */
CREATE TEMPORARY DOMAIN d AS NUMERIC(5, 2);
CREATE DOMAIN p AS INTEGER;
CREATE TEMPORARY TABLE t (x d);
SELECT domain_schema, domain_name, data_type FROM information_schema.domains;
SELECT column_name, domain_schema, domain_name FROM information_schema.columns WHERE table_name = 'T';
-- msg: CREATE DOMAIN 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- DOMAIN_SCHEMA: PUBLIC DOMAIN_NAME: P DATA_TYPE: INTEGER
-- DOMAIN_SCHEMA: PUBLIC DOMAIN_NAME: D DATA_TYPE: NUMERIC
-- COLUMN_NAME: X DOMAIN_SCHEMA: PUBLIC DOMAIN_NAME: D

-- # The flagger.
/* extensions V124-01 */
/* flags */
CREATE TEMPORARY DOMAIN d AS INTEGER;
-- #flags F251, V124-01
-- msg: CREATE DOMAIN 1
