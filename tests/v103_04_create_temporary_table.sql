-- # A name with or without a schema finds a temporary table, the same as a
-- # permanent table.
/* extensions V103-04 V104-01 V201-01 */
CREATE TABLE p (x INTEGER);
INSERT INTO p VALUES (1);
CREATE TEMPORARY TABLE t (x VARCHAR(5), y INTEGER);
INSERT INTO t VALUES ('a', 1), ('b', 2);
SELECT * FROM t;
SELECT t.x, public.t.y, t.* FROM public.t WHERE t.x = 'a' ORDER BY t.y;
SELECT t.x FROM ":memory:".public.t WHERE ":memory:".public.t.y = 2;
SELECT p.x, t.x AS tx FROM p JOIN t ON p.x = t.y;
SELECT t.x FROM t AS q;
SELECT q.x FROM public.t AS q WHERE EXISTS (SELECT 1 FROM p WHERE p.x = q.y);
SELECT (SELECT t.x) AS a FROM t;
SELECT * FROM t, public.t;
SELECT t.z FROM t;
UPDATE t SET x = 'c', y = t.y + 1 WHERE t.y = 2;
UPDATE public.t SET y = 9 WHERE public.t.x = 'c';
DELETE FROM t WHERE t.y = 1;
SELECT * FROM t;
DROP TABLE public.t;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- X: a Y: 1
-- X: b Y: 2
-- X: a Y: 1 X: a Y: 1
-- X: b
-- X: 1 TX: a
-- error 42703: no such column: ":memory:".PUBLIC.T.X
-- X: a
-- A: a
-- A: b
-- error 42601: syntax error: table name ":memory:".PUBLIC.T specified more than once
-- error 42703: no such column: ":memory:".PUBLIC.T.Z
-- msg: UPDATE 1
-- msg: UPDATE 1
-- msg: DELETE 1
-- X: c Y: 9
-- msg: DROP TABLE 1
-- error 42P01: no such table: ":memory:".PUBLIC.T

-- # A schema cannot have a permanent object and a temporary object with the same
-- # name. A different schema can.
/* extensions V002-01 V103-01 V103-04 V104-01 */
CREATE TABLE t (x INTEGER);
CREATE VIEW v AS SELECT x FROM t;
CREATE INDEX i ON t (x);
CREATE TEMPORARY TABLE t (x INTEGER);
CREATE TEMPORARY TABLE IF NOT EXISTS t (x INTEGER);
CREATE TEMPORARY TABLE v (x INTEGER);
CREATE TEMPORARY TABLE a (x INTEGER);
CREATE TEMPORARY TABLE a (x INTEGER);
CREATE INDEX i ON a (x);
CREATE INDEX j ON a (x);
CREATE INDEX j ON t (x);
CREATE TABLE a (x INTEGER);
CREATE TABLE IF NOT EXISTS a (x INTEGER);
CREATE VIEW a AS SELECT x FROM t;
CREATE TEMPORARY TABLE a AS (SELECT * FROM a) WITH DATA;
CREATE SCHEMA s;
CREATE TEMPORARY TABLE s.t (y INTEGER);
CREATE TEMPORARY TABLE nope.t (y INTEGER);
CREATE TEMPORARY TABLE nope.s.t (y INTEGER);
CREATE TEMPORARY TABLE information_schema.t (y INTEGER);
INSERT INTO s.t VALUES (5);
SELECT * FROM t, s.t;
SET SCHEMA 'S';
SELECT t.y FROM t;
SELECT t.x FROM public.t;
CREATE TEMPORARY TABLE a (z INTEGER);
SELECT * FROM a;
DROP TABLE a;
DROP TABLE a;
DROP TABLE public.a;
CREATE TABLE public.a (x INTEGER);
CREATE SCHEMA s2 CREATE TEMPORARY TABLE t (x INTEGER);
CREATE GLOBAL TEMPORARY TABLE g (x INTEGER);
EXPLAIN CREATE TEMPORARY TABLE g (x INTEGER);
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: CREATE INDEX 1
-- error 42P07: duplicate table: ":memory:".PUBLIC.T
-- msg: CREATE TABLE 0
-- error 42P07: duplicate table: ":memory:".PUBLIC.V
-- msg: CREATE TABLE 1
-- error 42P07: duplicate table: ":memory:".PUBLIC.A
-- error 42P07: duplicate index: ":memory:".PUBLIC.I
-- msg: CREATE INDEX 1
-- error 42P07: duplicate index: ":memory:".PUBLIC.J
-- error 42P07: duplicate table: ":memory:".PUBLIC.A
-- msg: CREATE TABLE 0
-- error 42P07: duplicate table: ":memory:".PUBLIC.A
-- error 42P07: duplicate table: ":memory:".PUBLIC.A
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- error 3F000: invalid schema name: NOPE
-- error 3D000: invalid catalog name: NOPE
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only
-- msg: INSERT 1
-- msg: SET SCHEMA 1
-- Y: 5
-- error 42703: no such column: ":memory:".S.T.X
-- msg: CREATE TABLE 1
-- msg: DROP TABLE 1
-- error 42P01: no such table: ":memory:".S.A
-- msg: DROP TABLE 1
-- msg: CREATE TABLE 1
-- error 42601: syntax error: unexpected CREATE at line 1, column 18 near "CREATE SCHEMA s2 CREATE TEMPORARY"
-- error 42601: syntax error: unexpected GLOBAL at line 1, column 8 near "CREATE GLOBAL TEMPORARY"
-- error 42601: syntax error: Cannot EXPLAIN CREATE TABLE

-- # The constraints, indexes, identity and generated columns of a temporary
-- # table. A function without a schema is in the schema of the table.
/* extensions V002-01 V003-01 V004-01 V103-04 V104-01 */
CREATE SCHEMA s;
CREATE FUNCTION s.twice(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN a * 2;
SET SCHEMA 'S';
CREATE TEMPORARY TABLE t (id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY, x INTEGER, g INTEGER GENERATED ALWAYS AS (twice(x)), CHECK (twice(x) < 10));
CREATE TEMPORARY TABLE c (id INTEGER REFERENCES t);
SET SCHEMA 'PUBLIC';
INSERT INTO s.t (x) VALUES (3);
INSERT INTO s.t (x) VALUES (30);
SET SCHEMA 'S';
INSERT INTO c VALUES (1);
INSERT INTO c VALUES (2);
CREATE INDEX i ON t (x);
SELECT * FROM t WHERE x = 3;
VACUUM ON INDEX i;
VACUUM ON TABLE t;
VACUUM ON SCHEMA s;
VACUUM ON CATALOG ":memory:";
DROP INDEX i;
DROP INDEX i;
ALTER TABLE t ADD COLUMN z INTEGER DEFAULT 7;
SELECT z FROM t;
DROP TABLE t;
DROP TABLE c;
DROP TABLE t;
SELECT * FROM t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- msg: SET SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: SET SCHEMA 1
-- msg: INSERT 1
-- error 23514: violates check constraint: CHECK (TWICE(X) < 10) on ":memory:".S.T
-- msg: SET SCHEMA 1
-- msg: INSERT 1
-- error 23503: violates foreign key constraint: FOREIGN KEY (ID) REFERENCES ":memory:".S.T (ID) on ":memory:".S.C
-- msg: CREATE INDEX 1
-- ID: 1 X: 3 G: 6
-- msg: VACUUM 1 0
-- msg: VACUUM 2 0
-- msg: VACUUM 3 0
-- msg: VACUUM 12 3
-- msg: DROP INDEX 1
-- error 42704: no such index: ":memory:".S.I
-- msg: ALTER TABLE 1
-- Z: 7
-- error 2BP01: dependent objects still exist on ":memory:".S.T
-- msg: DROP TABLE 1
-- msg: DROP TABLE 1
-- error 42P01: no such table: ":memory:".S.T

-- # A FOREIGN KEY cannot be between a temporary table and a permanent table.
/* extensions V103-04 */
CREATE TABLE p (id INTEGER PRIMARY KEY);
CREATE TEMPORARY TABLE t (id INTEGER PRIMARY KEY);
CREATE TEMPORARY TABLE a (id INTEGER REFERENCES p);
CREATE TEMPORARY TABLE a (id INTEGER REFERENCES public.p);
CREATE TABLE a (id INTEGER REFERENCES t);
CREATE TABLE a (id INTEGER REFERENCES ":memory:".public.t);
CREATE TEMPORARY TABLE a (id INTEGER PRIMARY KEY, b INTEGER REFERENCES a, c INTEGER REFERENCES ":memory:".public.t);
SELECT * FROM ":temporary::memory:".public.t;
CREATE TEMPORARY TABLE ":temporary::memory:".public.u (x INTEGER);
SET CATALOG ':temporary::memory:';
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 0A000: FOREIGN KEY cannot be between a temporary table and a permanent table: ":memory:".PUBLIC.P
-- error 0A000: FOREIGN KEY cannot be between a temporary table and a permanent table: ":memory:".PUBLIC.P
-- error 0A000: FOREIGN KEY cannot be between a temporary table and a permanent table: ":memory:".PUBLIC.T
-- error 0A000: FOREIGN KEY cannot be between a temporary table and a permanent table: ":memory:".PUBLIC.T
-- msg: CREATE TABLE 1
-- error 3D000: invalid catalog name: :temporary::memory:
-- error 3D000: invalid catalog name: :temporary::memory:
-- error 3D000: invalid catalog name: :temporary::memory:

-- # SET CONSTRAINTS finds the constraints of temporary tables.
/* extensions V103-04 */
CREATE TABLE p (x INTEGER, CONSTRAINT pu UNIQUE (x) DEFERRABLE);
CREATE TEMPORARY TABLE t (x INTEGER, CONSTRAINT u UNIQUE (x) DEFERRABLE);
CREATE TEMPORARY TABLE t2 (x INTEGER, CONSTRAINT pu UNIQUE (x));
CREATE TABLE p2 (x INTEGER, CONSTRAINT u UNIQUE (x));
INSERT INTO t VALUES (1);
START TRANSACTION;
SET CONSTRAINTS u, pu DEFERRED;
INSERT INTO t VALUES (1);
SET CONSTRAINTS public.u IMMEDIATE;
SET CONSTRAINTS nope IMMEDIATE;
ROLLBACK;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 42710: duplicate constraint: PU
-- error 42710: duplicate constraint: U
-- msg: INSERT 1
-- msg: START TRANSACTION
-- msg: SET CONSTRAINTS
-- msg: INSERT 1
-- error 23505: violates unique constraint: UNIQUE (X) on ":memory:".PUBLIC.T
-- error 42704: no such constraint: NOPE
-- msg: ROLLBACK

-- # A ROLLBACK undoes the changes, also of a CREATE TEMPORARY TABLE. The
-- # transaction includes the other tables.
/* extensions V103-04 V104-01 */
CREATE TABLE p (x INTEGER);
START TRANSACTION;
INSERT INTO p VALUES (1);
CREATE TEMPORARY TABLE t (x INTEGER);
INSERT INTO t VALUES (1);
SAVEPOINT s;
INSERT INTO t VALUES (2);
ROLLBACK TO SAVEPOINT s;
SELECT * FROM t;
ROLLBACK;
SELECT * FROM t;
SELECT * FROM p;
CREATE TEMPORARY TABLE t (x INTEGER);
START TRANSACTION;
INSERT INTO t VALUES (3);
COMMIT;
SELECT * FROM t;
START TRANSACTION;
DROP TABLE t;
CREATE TABLE t (y INTEGER);
ROLLBACK;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: START TRANSACTION
-- msg: INSERT 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: SAVEPOINT
-- msg: INSERT 1
-- msg: ROLLBACK
-- X: 1
-- msg: ROLLBACK
-- error 42P01: no such table: ":memory:".PUBLIC.T
-- msg: CREATE TABLE 1
-- msg: START TRANSACTION
-- msg: INSERT 1
-- msg: COMMIT
-- X: 3
-- msg: START TRANSACTION
-- msg: DROP TABLE 1
-- msg: CREATE TABLE 1
-- msg: ROLLBACK
-- X: 3

-- # The definition of a view or function does not use a temporary object.
/* extensions V103-04 V104-01 */
CREATE TABLE t (x INTEGER);
INSERT INTO t VALUES (1), (2);
CREATE VIEW v AS SELECT x FROM t WHERE x < 10 WITH CHECK OPTION;
CREATE TEMPORARY TABLE only_temporary (z INTEGER);
INSERT INTO only_temporary VALUES (2);
CREATE VIEW v2 AS SELECT z FROM only_temporary;
CREATE VIEW v2 AS SELECT z FROM public.only_temporary;
SELECT * FROM v WHERE x IN (SELECT z FROM only_temporary);
INSERT INTO v SELECT z + 1 FROM only_temporary;
CREATE TABLE u AS (SELECT * FROM only_temporary) WITH DATA;
CREATE TEMPORARY TABLE w AS (SELECT x + 10 AS x FROM v) WITH DATA;
CREATE TEMPORARY TABLE n AS (SELECT * FROM n) WITH DATA;
DROP TABLE only_temporary;
SELECT * FROM u;
SELECT * FROM w;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: CREATE VIEW 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 42P01: no such table: ":memory:".PUBLIC.ONLY_TEMPORARY
-- error 42P01: no such table: ":memory:".PUBLIC.ONLY_TEMPORARY
-- X: 2
-- msg: INSERT 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 42P01: no such table: ":memory:".PUBLIC.N
-- msg: DROP TABLE 1
-- Z: 2
-- X: 11
-- X: 12
-- X: 13

-- # DROP SCHEMA includes the temporary objects of the connection.
/* extensions V103-04 V104-01 */
CREATE SCHEMA s;
CREATE TEMPORARY TABLE s.t (x INTEGER);
DROP SCHEMA s RESTRICT;
START TRANSACTION;
DROP SCHEMA s CASCADE;
SELECT * FROM s.t;
ROLLBACK;
SELECT * FROM s.t;
DROP SCHEMA s CASCADE;
SELECT * FROM s.t;
CREATE SCHEMA s;
SELECT * FROM s.t;
CREATE TEMPORARY TABLE s.t (y INTEGER);
DROP TABLE s.t;
DROP SCHEMA s RESTRICT;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on S
-- msg: START TRANSACTION
-- msg: DROP SCHEMA 1
-- error 3F000: invalid schema name: S
-- msg: ROLLBACK
-- msg: DROP SCHEMA 1
-- error 3F000: invalid schema name: S
-- msg: CREATE SCHEMA 1
-- error 42P01: no such table: ":memory:".S.T
-- msg: CREATE TABLE 1
-- msg: DROP TABLE 1
-- msg: DROP SCHEMA 1

-- # COMMENT finds a temporary table and its indexes. The INFORMATION_SCHEMA and
-- # VSQL.OBJECT_PROPERTIES have the temporary objects.
/* extensions V002-01 V010-01 V013-01 V013-02 V020-01 V020-02 V020-04 V103-02 V103-03 V103-04 */
CREATE TABLE p (x INTEGER);
CREATE TEMPORARY TABLE t AS SELECT 'a' AS x FROM (VALUES 1) AS v;
CREATE INDEX i ON t (x);
COMMENT ON TABLE t IS 'a';
COMMENT ON COLUMN t.x IS 'c';
COMMENT ON INDEX i IS 'b';
SELECT object_type, object_name, character_value FROM vsql.object_properties;
SELECT table_catalog, table_name, table_type, is_insertable_into, commit_action
FROM information_schema.tables WHERE table_schema = 'PUBLIC' ORDER BY table_name;
SELECT COUNT(*) FROM information_schema.tables WHERE table_name = 'TABLES';
SELECT schema_name FROM information_schema.schemata;
SELECT table_name, column_name FROM information_schema.columns WHERE table_schema = 'PUBLIC' ORDER BY table_name;
SHOW TABLES;
SHOW CREATE TABLE t;
SELECT * FROM t;
CREATE TEMPORARY TABLE a (id INTEGER PRIMARY KEY, CHECK (a.id > 0));
SHOW CREATE TABLE a;
CREATE TEMPORARY TABLE b (id INTEGER REFERENCES a, y VARCHAR(20) DEFAULT '"PUBLIC"."B"');
SHOW CREATE TABLE b;
SHOW CREATE TABLE b ONLY FOREIGN KEYS;
INSERT INTO a VALUES (0);
INSERT INTO b VALUES (1, 'x');
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- OBJECT_TYPE: TABLE OBJECT_NAME: "PUBLIC"."T" CHARACTER_VALUE: a
-- OBJECT_TYPE: COLUMN OBJECT_NAME: "PUBLIC"."T"."X" CHARACTER_VALUE: c
-- OBJECT_TYPE: INDEX OBJECT_NAME: "PUBLIC"."I" CHARACTER_VALUE: b
-- TABLE_CATALOG: :memory: TABLE_NAME: P TABLE_TYPE: BASE TABLE IS_INSERTABLE_INTO: YES COMMIT_ACTION: NULL
-- TABLE_CATALOG: :memory: TABLE_NAME: T TABLE_TYPE: LOCAL TEMPORARY IS_INSERTABLE_INTO: YES COMMIT_ACTION: PRESERVE
-- COL1: 1
-- SCHEMA_NAME: INFORMATION_SCHEMA
-- SCHEMA_NAME: PUBLIC
-- SCHEMA_NAME: VSQL
-- TABLE_NAME: P COLUMN_NAME: X
-- TABLE_NAME: T COLUMN_NAME: X
-- TABLE_NAME: P
-- TABLE_NAME: T
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."T" (
--   "X" CHARACTER(1)
-- );
-- CREATE INDEX "I" ON "PUBLIC"."T" ("X");
-- X: a
-- msg: CREATE TABLE 1
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."A" (
--   "ID" INTEGER NOT NULL,
--   PRIMARY KEY ("ID"),
--   CHECK (A.ID > 0)
-- );
-- msg: CREATE TABLE 1
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."B" (
--   "ID" INTEGER,
--   "Y" CHARACTER VARYING(20) DEFAULT '"PUBLIC"."B"',
--   FOREIGN KEY ("ID") REFERENCES "PUBLIC"."A" ("ID")
-- );
-- DEFINITION: ALTER TABLE "PUBLIC"."B" ADD CONSTRAINT "B_FOREIGN_KEY_1" FOREIGN KEY ("ID") REFERENCES "PUBLIC"."A" ("ID");
-- error 23514: violates check constraint: CHECK (A.ID > 0) on ":memory:".PUBLIC.A
-- error 23503: violates foreign key constraint: FOREIGN KEY (ID) REFERENCES ":memory:".PUBLIC.A (ID) on ":memory:".PUBLIC.B

-- # A READ ONLY transaction cannot create or change a temporary table.
/* extensions V103-04 */
CREATE TEMPORARY TABLE t (x INTEGER);
START TRANSACTION READ ONLY;
INSERT INTO t VALUES (1);
COMMIT;
START TRANSACTION READ ONLY;
CREATE TEMPORARY TABLE t2 (x INTEGER);
COMMIT;
-- msg: CREATE TABLE 1
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute INSERT
-- msg: COMMIT
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute CREATE TABLE
-- msg: COMMIT

-- # Each connection has its own temporary tables. No connection can create a
-- # permanent object with the name of one, until the last one is dropped.
/* extensions V103-01 V103-04 V104-01 */
/* connection 1 */
CREATE TEMPORARY TABLE t (x INTEGER);
INSERT INTO t VALUES (1);
/* connection 2 */
SELECT * FROM t;
CREATE TABLE t (x INTEGER);
CREATE TABLE IF NOT EXISTS t (x INTEGER);
CREATE VIEW t AS SELECT 1 AS x FROM (VALUES 1) AS v;
CREATE TEMPORARY TABLE t (x INTEGER);
INSERT INTO t VALUES (2);
SELECT * FROM t;
/* connection 1 */
SELECT * FROM t;
DROP TABLE t;
CREATE TABLE t (x INTEGER);
/* connection 2 */
DROP TABLE t;
/* connection 1 */
CREATE TABLE t (x INTEGER);
/* connection 2 */
CREATE TEMPORARY TABLE t (x INTEGER);
SELECT * FROM t;
-- 1: msg: CREATE TABLE 1
-- 1: msg: INSERT 1
-- 2: error 42P01: no such table: "test".PUBLIC.T
-- 2: error 42P07: duplicate table: "test".PUBLIC.T is a temporary object of another connection
-- 2: error 42P07: duplicate table: "test".PUBLIC.T is a temporary object of another connection
-- 2: error 42P07: duplicate table: "test".PUBLIC.T is a temporary object of another connection
-- 2: msg: CREATE TABLE 1
-- 2: msg: INSERT 1
-- 2: X: 2
-- 1: X: 1
-- 1: msg: DROP TABLE 1
-- 1: error 42P07: duplicate table: "test".PUBLIC.T is a temporary object of another connection
-- 2: msg: DROP TABLE 1
-- 1: msg: CREATE TABLE 1
-- 2: error 42P07: duplicate table: "test".PUBLIC.T

-- # A connection cannot drop a schema that has temporary objects of a different
-- # connection.
/* extensions V103-04 V104-01 */
/* connection 1 */
CREATE SCHEMA s;
CREATE SCHEMA "a b";
/* connection 2 */
CREATE TEMPORARY TABLE s.t (x INTEGER);
CREATE TEMPORARY TABLE "a b"."c d" (x INTEGER);
/* connection 1 */
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
DROP SCHEMA "a b" CASCADE;
CREATE TABLE "a b"."c d" (x INTEGER);
CREATE TABLE "a b"."c" (x INTEGER);
/* connection 2 */
START TRANSACTION;
DROP TABLE s.t;
ROLLBACK;
/* connection 1 */
DROP SCHEMA s CASCADE;
/* connection 2 */
DROP TABLE s.t;
/* connection 1 */
DROP SCHEMA s CASCADE;
/* connection 2 */
CREATE TEMPORARY TABLE s.t (x INTEGER);
-- 1: msg: CREATE SCHEMA 1
-- 1: msg: CREATE SCHEMA 1
-- 2: msg: CREATE TABLE 1
-- 2: msg: CREATE TABLE 1
-- 1: error 2BP01: dependent objects still exist on S: another connection has temporary objects in the schema
-- 1: error 2BP01: dependent objects still exist on S: another connection has temporary objects in the schema
-- 1: error 2BP01: dependent objects still exist on a b: another connection has temporary objects in the schema
-- 1: error 42P07: duplicate table: "test"."a b"."c d" is a temporary object of another connection
-- 1: msg: CREATE TABLE 1
-- 2: msg: START TRANSACTION
-- 2: msg: DROP TABLE 1
-- 2: msg: ROLLBACK
-- 1: error 2BP01: dependent objects still exist on S: another connection has temporary objects in the schema
-- 2: msg: DROP TABLE 1
-- 1: msg: DROP SCHEMA 1
-- 2: error 3F000: invalid schema name: S

-- # The dump does not have the temporary tables.
/* extensions V103-04 */
CREATE TABLE p (x INTEGER);
CREATE TEMPORARY TABLE t (x INTEGER);
/* out */
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- #out CREATE TABLE "PUBLIC"."P" (
-- #out   "X" INTEGER
-- #out );

-- # The flagger.
/* extensions V103-04 */
/* flags */
CREATE TEMPORARY TABLE t (x INTEGER);
/* flags */
INSERT INTO t SELECT x FROM t;
-- #flags V103-04
-- msg: CREATE TABLE 1
-- #flags F781
-- warning 02000: no data
-- msg: INSERT 0
