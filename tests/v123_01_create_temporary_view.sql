-- # A temporary view is in a schema, and the schema cannot have a different table
-- # or view with the same name.
/* extensions V011-01 V011-03 V103-04 V123-01 */
CREATE TABLE t (x INTEGER);
INSERT INTO t VALUES (1), (2);
CREATE VIEW v AS SELECT x FROM t;
CREATE TEMPORARY VIEW v AS SELECT x FROM t;
CREATE TEMPORARY VIEW t AS SELECT x FROM t;
CREATE TEMPORARY VIEW w AS SELECT x * 10 AS x FROM v;
CREATE TEMPORARY VIEW w AS SELECT x FROM t;
CREATE VIEW w AS SELECT x FROM t;
CREATE TABLE w (x INTEGER);
CREATE TEMPORARY TABLE w (x INTEGER);
SELECT * FROM w;
SELECT w.x, w.* FROM public.w WHERE w.x > 10;
SELECT p.x, w.x AS y FROM v AS p JOIN w ON p.x * 10 = w.x;
SELECT * FROM w WHERE x / 10 IN (SELECT x FROM w JOIN t ON t.x = 1);
CREATE SCHEMA s;
CREATE TEMPORARY VIEW s.w AS SELECT x + 1 AS x FROM public.t;
CREATE TEMPORARY VIEW nope.w AS SELECT x FROM t;
SELECT w.x FROM s.w;
SHOW VIEWS;
SHOW VIEWS IN s;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: CREATE VIEW 1
-- error 42P07: duplicate table: ":memory:".PUBLIC.V
-- error 42P07: duplicate table: ":memory:".PUBLIC.T
-- msg: CREATE VIEW 1
-- error 42P07: duplicate table: ":memory:".PUBLIC.W
-- error 42P07: duplicate table: ":memory:".PUBLIC.W
-- error 42P07: duplicate table: ":memory:".PUBLIC.W
-- error 42P07: duplicate table: ":memory:".PUBLIC.W
-- X: 10
-- X: 20
-- X: 20 X: 20
-- X: 1 Y: 10
-- X: 2 Y: 20
-- error 42702: ambiguous column: X
-- msg: CREATE SCHEMA 1
-- msg: CREATE VIEW 1
-- error 3F000: invalid schema name: NOPE
-- error 42703: no such column: ":memory:".PUBLIC.W.X
-- TABLE_NAME: V
-- TABLE_NAME: W
-- TABLE_NAME: W

-- # The names in the query are in the schema of the view, which is the same for a
-- # permanent view.
/* extensions V103-04 V123-01 */
CREATE TABLE t (x INTEGER);
INSERT INTO t VALUES (1);
CREATE TEMPORARY TABLE u (x INTEGER);
INSERT INTO u VALUES (2);
CREATE FUNCTION twice(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN a * 2;
CREATE TEMPORARY VIEW v AS SELECT twice(t.x) AS x, u.x AS y FROM t, u;
CREATE SCHEMA s CREATE TABLE t (z INTEGER);
CREATE TEMPORARY VIEW s.v AS SELECT z FROM t;
SET SCHEMA 'S';
SELECT v.x, v.y FROM public.v;
SELECT * FROM v;
CREATE VIEW saved AS SELECT x FROM public.v;
SET SCHEMA 'PUBLIC';
CREATE VIEW saved AS SELECT x FROM v;
SELECT * FROM v WHERE EXISTS (SELECT 1 FROM u WHERE u.x = v.y);
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE VIEW 1
-- msg: CREATE SCHEMA 1
-- msg: CREATE VIEW 1
-- msg: SET SCHEMA 1
-- error 42703: no such column: ":memory:".S.V.X
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- msg: SET SCHEMA 1
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- X: 2 Y: 2

-- # An updatable view.
/* extensions V103-04 V123-01 */
CREATE TABLE t (x INTEGER);
CREATE TEMPORARY TABLE u (x INTEGER);
CREATE TEMPORARY VIEW v AS SELECT x FROM t WHERE x < 10 WITH CHECK OPTION;
CREATE TEMPORARY VIEW w AS SELECT x FROM u;
INSERT INTO v VALUES (1), (2);
INSERT INTO v VALUES (10);
UPDATE v SET x = 3 WHERE v.x = 1;
DELETE FROM v WHERE x = 2;
INSERT INTO w VALUES (5);
SELECT * FROM t;
SELECT * FROM u;
SELECT table_name, is_updatable FROM information_schema.views WHERE table_schema = 'PUBLIC';
SELECT table_catalog, table_name FROM information_schema.view_table_usage;
SELECT table_catalog, table_name, column_name FROM information_schema.view_column_usage;
SELECT table_name, column_name FROM information_schema.columns WHERE table_name = 'V';
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: CREATE VIEW 1
-- msg: INSERT 2
-- error 44000: with check option violation: ":memory:".PUBLIC.V
-- msg: UPDATE 1
-- msg: DELETE 1
-- msg: INSERT 1
-- X: 3
-- X: 5
-- TABLE_NAME: V IS_UPDATABLE: YES
-- TABLE_NAME: W IS_UPDATABLE: YES
-- TABLE_CATALOG: :memory: TABLE_NAME: T
-- TABLE_CATALOG: :memory: TABLE_NAME: U
-- TABLE_CATALOG: :memory: TABLE_NAME: T COLUMN_NAME: X
-- TABLE_CATALOG: :memory: TABLE_NAME: U COLUMN_NAME: X
-- TABLE_NAME: V COLUMN_NAME: X

-- # DROP VIEW and DROP TABLE.
/* extensions V103-04 V104-01 V123-01 */
CREATE TABLE t (x INTEGER);
CREATE TEMPORARY VIEW a AS SELECT x FROM t;
CREATE TEMPORARY VIEW b AS SELECT x FROM a;
DROP TABLE a;
DROP VIEW a RESTRICT;
DROP VIEW public.a CASCADE;
SELECT * FROM b;
CREATE TEMPORARY TABLE u (x INTEGER);
CREATE TEMPORARY VIEW b AS SELECT x FROM u;
DROP TABLE u RESTRICT;
DROP TABLE u CASCADE;
SELECT * FROM b;
DROP VIEW b CASCADE;
CREATE TEMPORARY VIEW c AS SELECT x FROM t;
DROP TABLE t RESTRICT;
SELECT * FROM c;
CREATE SCHEMA s;
CREATE TEMPORARY VIEW s.v (a) AS VALUES 1;
CREATE TEMPORARY VIEW d AS SELECT * FROM s.v;
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
SELECT * FROM d;
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: CREATE VIEW 1
-- error 42601: syntax error: ":memory:".PUBLIC.A is a view, not a table
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.A
-- msg: DROP VIEW 1
-- error 42P01: no such table: ":memory:".PUBLIC.B
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.U
-- msg: DROP TABLE 1
-- error 42P01: no such table: ":memory:".PUBLIC.B
-- error 42P01: no such view: ":memory:".PUBLIC.B
-- msg: CREATE VIEW 1
-- msg: DROP TABLE 1
-- error 42P01: no such table: ":memory:".PUBLIC.T
-- msg: CREATE SCHEMA 1
-- msg: CREATE VIEW 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on S
-- msg: DROP SCHEMA 1
-- error 42P01: no such table: ":memory:".PUBLIC.D

-- # COMMENT, SHOW CREATE VIEW, the properties, RECURSIVE and a ROLLBACK.
/* extensions V014-01 V020-03 V123-01 */
CREATE TEMPORARY VIEW v (a) AS VALUES 1;
COMMENT ON VIEW v IS 'c';
SHOW CREATE VIEW v;
SELECT object_type, object_name, character_value FROM vsql.object_properties;
CREATE TEMPORARY RECURSIVE VIEW r (n) AS VALUES 1 UNION ALL SELECT n + 1 FROM r WHERE n < 3;
SELECT * FROM r;
START TRANSACTION;
DROP VIEW v CASCADE;
CREATE TEMPORARY VIEW v (b) AS VALUES 2;
SELECT * FROM v;
ROLLBACK;
SELECT * FROM v;
EXPLAIN CREATE TEMPORARY VIEW x AS SELECT n FROM r;
/* out */
-- msg: CREATE VIEW 1
-- msg: COMMENT
-- DEFINITION: CREATE TEMPORARY VIEW "PUBLIC"."V" ("A") AS VALUES 1;
-- OBJECT_TYPE: VIEW OBJECT_NAME: "PUBLIC"."V" CHARACTER_VALUE: c
-- msg: CREATE VIEW 1
-- N: 1
-- N: 2
-- N: 3
-- msg: START TRANSACTION
-- msg: DROP VIEW 1
-- msg: CREATE VIEW 1
-- B: 2
-- msg: ROLLBACK
-- A: 1
-- error 42601: syntax error: Cannot EXPLAIN CREATE VIEW

-- # A different connection cannot create a permanent table or view with the name.
/* extensions V103-04 V123-01 */
/* connection 1 */
CREATE TEMPORARY VIEW v (a) AS VALUES 1;
/* connection 2 */
CREATE VIEW v (a) AS VALUES 2;
CREATE TABLE v (x INTEGER);
CREATE TEMPORARY TABLE v (x INTEGER);
/* connection 1 */
SELECT * FROM v;
-- 1: msg: CREATE VIEW 1
-- 2: error 42P07: duplicate table: "test".PUBLIC.V is a temporary object of another connection
-- 2: error 42P07: duplicate table: "test".PUBLIC.V is a temporary object of another connection
-- 2: msg: CREATE TABLE 1
-- 1: A: 1

-- # A temporary view does not wait for the transaction of a different connection,
-- # because it does not change the file.
/* extensions V123-01 */
/* connection 1 */
CREATE TABLE t (x INTEGER);
START TRANSACTION;
INSERT INTO t VALUES (1);
/* connection 2 */
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
CREATE TEMPORARY VIEW v AS SELECT x FROM t;
COMMIT;
/* connection 1 */
COMMIT;
CREATE VIEW v (a) AS VALUES 2;
/* connection 2 */
SELECT * FROM v;
-- 1: msg: CREATE TABLE 1
-- 1: msg: START TRANSACTION
-- 1: msg: INSERT 1
-- 2: msg: START TRANSACTION
-- 2: msg: CREATE VIEW 1
-- 2: msg: COMMIT
-- 1: msg: COMMIT
-- 1: error 42P07: duplicate table: "test".PUBLIC.V is a temporary object of another connection
-- 2: X: 1

-- # The flagger.
/* extensions V123-01 */
/* flags */
CREATE TEMPORARY VIEW v (a) AS VALUES 1;
-- #flags F641, F661, V123-01
-- msg: CREATE VIEW 1
