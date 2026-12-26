-- # COMMENT is a vsql extension. COMMENT ON TABLE (V020-01) and COMMENT ON
-- # COLUMN (V020-02) set the comment of a table, or of a column of a table.
-- # Each other kind of object has its own form (V020-03 to V020-10).
-- # VSQL.OBJECT_PROPERTIES (V606-01) has the comments of the catalog.
/* setup */
CREATE TABLE t (x INT, y VARCHAR(10));

/* extensions V020-01 V020-02 */
/* flags */
COMMENT ON TABLE t IS 'The table';
COMMENT ON COLUMN t.y IS 'Why';
-- #flags V020-01
-- msg: COMMENT
-- #flags V020-02
-- msg: COMMENT

/* extensions V020-01 V020-02 */
/* flags */
COMMENT ON COLUMN t.y IS 'Why';
COMMENT ON TABLE t IS 'The table';
COMMENT ON COLUMN t.x IS 'Ex';
SELECT * FROM vsql.object_properties WHERE property_name = 'COMMENT';
-- #flags V020-02
-- msg: COMMENT
-- #flags V020-01
-- msg: COMMENT
-- #flags V020-02
-- msg: COMMENT
-- #flags V606-01
-- OBJECT_TYPE: TABLE OBJECT_NAME: "PUBLIC"."T" PROPERTY_NAME: COMMENT CHARACTER_VALUE: The table TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: COLUMN OBJECT_NAME: "PUBLIC"."T"."X" PROPERTY_NAME: COMMENT CHARACTER_VALUE: Ex TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: COLUMN OBJECT_NAME: "PUBLIC"."T"."Y" PROPERTY_NAME: COMMENT CHARACTER_VALUE: Why TIMESTAMP_VALUE: NULL

-- # A new comment replaces the old one. NULL or an empty string removes it.
/* extensions V020-01 V020-02 */
COMMENT ON TABLE t IS 'First';
COMMENT ON TABLE t IS 'Second';
COMMENT ON COLUMN t.x IS 'Ex';
COMMENT ON COLUMN t.y IS 'Why';
COMMENT ON COLUMN t.x IS NULL;
COMMENT ON COLUMN t.y IS '';
SELECT * FROM vsql.object_properties WHERE property_name = 'COMMENT';
COMMENT ON TABLE t IS NULL;
SELECT COUNT(*) FROM vsql.object_properties;
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- OBJECT_TYPE: TABLE OBJECT_NAME: "PUBLIC"."T" PROPERTY_NAME: COMMENT CHARACTER_VALUE: Second TIMESTAMP_VALUE: NULL
-- msg: COMMENT
-- COL1: 0

-- # The names can have the schema and the catalog (F651), and the comment can
-- # have any characters.
/* extensions V020-01 V020-02 */
CREATE SCHEMA s;
CREATE TABLE s.t2 (a INT);
COMMENT ON TABLE s.t2 IS 'It''s in S';
COMMENT ON COLUMN s.t2.a IS 'A
B';
COMMENT ON COLUMN ":memory:".s.t2.a IS 'Ä';
SELECT * FROM vsql.object_properties WHERE property_name = 'COMMENT';
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- OBJECT_TYPE: TABLE OBJECT_NAME: "S"."T2" PROPERTY_NAME: COMMENT CHARACTER_VALUE: It's in S TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: COLUMN OBJECT_NAME: "S"."T2"."A" PROPERTY_NAME: COMMENT CHARACTER_VALUE: Ä TIMESTAMP_VALUE: NULL

/* extensions V020-02 */
/* flags */
COMMENT ON COLUMN ":memory:".public.t.x IS 'Ex';
-- #flags F651, V020-02
-- msg: COMMENT

-- # The table must be a base table, and the column must exist.
/* extensions V020-01 V020-02 */
CREATE VIEW v AS SELECT * FROM t;
COMMENT ON TABLE v IS 'A view';
COMMENT ON TABLE nope IS 'Nope';
COMMENT ON COLUMN t.z IS 'Zed';
COMMENT ON COLUMN nope.x IS 'Nope';
COMMENT ON TABLE information_schema.tables IS 'Tables';
COMMENT ON TABLE vsql.object_properties IS 'Comments';
-- msg: CREATE VIEW 1
-- error 42601: syntax error: ":memory:".PUBLIC.V is a view, not a table
-- error 42P01: no such table: ":memory:".PUBLIC.NOPE
-- error 42703: no such column: Z
-- error 42P01: no such table: ":memory:".PUBLIC.NOPE
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only
-- error 42501: insufficient privilege: VSQL is read-only

-- # A column needs its table, and the comment is a string or NULL.
/* extensions V020-01 */
COMMENT ON COLUMN x IS 'Ex';
COMMENT ON TABLE t IS 1;
COMMENT ON DOMAIN t IS 'Domain';
EXPLAIN COMMENT ON TABLE t IS 'The table';
-- error 42601: syntax error: unexpected IS at line 1, column 21 near "ON COLUMN x IS 'Ex'", expecting "."
-- error 42601: syntax error: unexpected number at line 1, column 23 near "TABLE t IS 1"
-- error 42601: syntax error: unexpected DOMAIN at line 1, column 12 near "COMMENT ON DOMAIN t"
-- error 42601: syntax error: Cannot EXPLAIN COMMENT

-- # A ROLLBACK undoes a comment.
/* extensions V020-01 */
COMMENT ON TABLE t IS 'Before';
START TRANSACTION;
COMMENT ON TABLE t IS 'After';
SELECT character_value FROM vsql.object_properties;
ROLLBACK;
SELECT character_value FROM vsql.object_properties;
-- msg: COMMENT
-- msg: START TRANSACTION
-- msg: COMMENT
-- CHARACTER_VALUE: After
-- msg: ROLLBACK
-- CHARACTER_VALUE: Before

-- # The comment of a column is dropped with the column, and the comments of a
-- # table are dropped with the table.
/* extensions V020-01 V020-02 */
COMMENT ON TABLE t IS 'The table';
COMMENT ON COLUMN t.x IS 'Ex';
COMMENT ON COLUMN t.y IS 'Why';
ALTER TABLE t DROP COLUMN y RESTRICT;
ALTER TABLE t ADD COLUMN y INT;
START TRANSACTION;
ALTER TABLE t ALTER COLUMN x SET DATA TYPE BIGINT;
COMMENT ON COLUMN t.y IS 'New';
ALTER TABLE t DROP COLUMN y RESTRICT;
ROLLBACK;
SELECT object_name, character_value FROM vsql.object_properties;
DROP TABLE t RESTRICT;
CREATE TABLE t (x INT);
SELECT COUNT(*) FROM vsql.object_properties;
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: ALTER TABLE 1
-- msg: ALTER TABLE 1
-- msg: START TRANSACTION
-- msg: ALTER TABLE 1
-- msg: COMMENT
-- msg: ALTER TABLE 1
-- msg: ROLLBACK
-- OBJECT_NAME: "PUBLIC"."T" CHARACTER_VALUE: The table
-- OBJECT_NAME: "PUBLIC"."T"."X" CHARACTER_VALUE: Ex
-- msg: DROP TABLE 1
-- msg: CREATE TABLE 1
-- COL1: 0

-- # Two connections cannot change a comment at the same time.
/* extensions V020-01 */
/* connection 1 */
CREATE TABLE t3 (x INT);
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
COMMENT ON TABLE t3 IS 'One';
/* connection 2 */
COMMENT ON TABLE t3 IS 'Two';
/* connection 1 */
COMMIT;
SELECT character_value FROM vsql.object_properties;
-- 1: msg: CREATE TABLE 1
-- 1: msg: START TRANSACTION
-- 1: msg: COMMENT
-- 2: error 40001: serialization failure: avoiding concurrent write on object property
-- 1: msg: COMMIT
-- 1: CHARACTER_VALUE: One

-- # A dump has a COMMENT for each comment, after the CREATE TABLE. The CREATE
-- # TABLE also has each comment as an SQL comment, on one line.
/* extensions V020-01 V020-02 */
COMMENT ON TABLE t IS 'It''s
the table';
COMMENT ON COLUMN t.y IS 'Why';
/* out */
/* in */
SELECT object_name, REPLACE(character_value, CHR(10), '/') AS comment FROM vsql.object_properties;
-- msg: COMMENT
-- msg: COMMENT
-- #out -- It's the table
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "X" INTEGER,
-- #out   -- Why
-- #out   "Y" CHARACTER VARYING(10)
-- #out );
-- #out COMMENT ON TABLE "PUBLIC"."T" IS U&'It''s\000Athe table';
-- #out COMMENT ON COLUMN "PUBLIC"."T"."Y" IS 'Why';
-- OBJECT_NAME: "PUBLIC"."T" COMMENT: It's/the table
-- OBJECT_NAME: "PUBLIC"."T"."Y" COMMENT: Why

-- # Each other kind of object can have a comment. The comment is dropped with
-- # the object.
/* extensions V002-01 V020-03 V020-04 V020-05 V020-06 V020-07 V020-08 V020-09 V020-10 */
CREATE VIEW v AS SELECT x FROM t;
CREATE TABLE u (a INT);
CREATE INDEX u_a ON u (a);
CREATE SCHEMA s2;
CREATE SEQUENCE q;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 10;
CREATE CHARACTER SET latin GET utf8;
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci NO PAD;
CREATE TRANSLATION up FOR utf8 TO public.latin FROM uppercase;
COMMENT ON VIEW v IS 'A view';
COMMENT ON INDEX u_a IS 'An index';
COMMENT ON SCHEMA s2 IS 'A schema';
COMMENT ON SEQUENCE q IS 'A sequence';
COMMENT ON FUNCTION f IS 'A function';
COMMENT ON CHARACTER SET latin IS 'A character set';
COMMENT ON COLLATION ci IS 'A collation';
COMMENT ON TRANSLATION up IS 'A translation';
COMMENT ON VIEW public.v IS 'The view';
COMMENT ON SEQUENCE q IS NULL;
SELECT * FROM vsql.object_properties WHERE property_name = 'COMMENT';
DROP VIEW v RESTRICT;
DROP TABLE u RESTRICT;
DROP SCHEMA s2 RESTRICT;
DROP FUNCTION f RESTRICT;
DROP TRANSLATION up;
DROP COLLATION ci RESTRICT;
DROP CHARACTER SET latin;
SELECT COUNT(*) FROM vsql.object_properties;
-- msg: CREATE VIEW 1
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: CREATE SCHEMA 1
-- msg: CREATE SEQUENCE 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE COLLATION 1
-- msg: CREATE TRANSLATION 1
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- OBJECT_TYPE: CHARACTER SET OBJECT_NAME: "PUBLIC"."LATIN" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A character set TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: COLLATION OBJECT_NAME: "PUBLIC"."CI" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A collation TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: FUNCTION OBJECT_NAME: "PUBLIC"."F" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A function TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: INDEX OBJECT_NAME: "PUBLIC"."U_A" PROPERTY_NAME: COMMENT CHARACTER_VALUE: An index TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: SCHEMA OBJECT_NAME: "S2" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A schema TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: TRANSLATION OBJECT_NAME: "PUBLIC"."UP" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A translation TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: VIEW OBJECT_NAME: "PUBLIC"."V" PROPERTY_NAME: COMMENT CHARACTER_VALUE: The view TIMESTAMP_VALUE: NULL
-- msg: DROP VIEW 1
-- msg: DROP TABLE 1
-- msg: DROP SCHEMA 1
-- msg: DROP FUNCTION 1
-- msg: DROP TRANSLATION 1
-- msg: DROP COLLATION 1
-- msg: DROP CHARACTER SET 1
-- COL1: 0

-- # The comment of a sequence is dropped with the sequence, and a function
-- # that replaces a function keeps the comment.
/* extensions V020-06 V020-07 V122-01 */
CREATE SEQUENCE q;
COMMENT ON SEQUENCE q IS 'A sequence';
DROP SEQUENCE q RESTRICT;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 10;
COMMENT ON FUNCTION f IS 'A function';
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 20;
SELECT * FROM vsql.object_properties WHERE property_name = 'COMMENT';
-- msg: CREATE SEQUENCE 1
-- msg: COMMENT
-- msg: DROP SEQUENCE 1
-- msg: CREATE FUNCTION 1
-- msg: COMMENT
-- msg: CREATE FUNCTION 1
-- OBJECT_TYPE: FUNCTION OBJECT_NAME: "PUBLIC"."F" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A function TIMESTAMP_VALUE: NULL

-- # The object must exist, and it cannot be in a schema that is read-only.
/* extensions V020-03 V020-04 V020-05 V020-06 V020-07 V020-08 V020-09 V020-10 */
/* flags */
COMMENT ON VIEW nope IS 'Nope';
COMMENT ON VIEW t IS 'Nope';
COMMENT ON INDEX nope IS 'Nope';
COMMENT ON SCHEMA nope IS 'Nope';
COMMENT ON SEQUENCE nope IS 'Nope';
COMMENT ON FUNCTION nope IS 'Nope';
COMMENT ON CHARACTER SET nope IS 'Nope';
COMMENT ON COLLATION nope IS 'Nope';
COMMENT ON TRANSLATION nope IS 'Nope';
COMMENT ON VIEW information_schema.tables IS 'Tables';
COMMENT ON SCHEMA information_schema IS 'Views';
-- #flags V020-03
-- error 42P01: no such view: ":memory:".PUBLIC.NOPE
-- #flags V020-03
-- error 42P01: no such view: ":memory:".PUBLIC.T
-- #flags V020-04
-- error 42704: no such index: ":memory:".PUBLIC.NOPE
-- #flags V020-05
-- error 3F000: invalid schema name: NOPE
-- #flags V020-06
-- error 42P01: no such sequence: ":memory:".PUBLIC.NOPE
-- #flags V020-07
-- error 42883: function does not exist: ":memory:".PUBLIC.NOPE
-- #flags V020-08
-- error 2C000: invalid character set name: PUBLIC.NOPE
-- #flags V020-09
-- error 42704: no such collation: ":memory:".PUBLIC.NOPE
-- #flags F695, V020-10
-- error 42704: no such translation: ":memory:".PUBLIC.NOPE
-- #flags V020-03
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only
-- #flags V020-05
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only

-- # A dump has the comment of each object as an SQL comment before the object,
-- # and a COMMENT after it.
/* extensions V002-01 V020-03 V020-04 V020-05 V020-07 */
CREATE VIEW v AS SELECT x FROM t;
CREATE INDEX t_x ON t (x);
CREATE SCHEMA s2;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 10;
COMMENT ON VIEW v IS 'A view';
COMMENT ON INDEX t_x IS 'An index';
COMMENT ON SCHEMA s2 IS 'A schema';
COMMENT ON FUNCTION f IS 'A function';
/* out */
/* in */
SELECT * FROM vsql.object_properties WHERE property_name = 'COMMENT';
-- msg: CREATE VIEW 1
-- msg: CREATE INDEX 1
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- msg: COMMENT
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "X" INTEGER,
-- #out   "Y" CHARACTER VARYING(10)
-- #out );
-- #out -- An index
-- #out CREATE INDEX "T_X" ON "PUBLIC"."T" ("X");
-- #out COMMENT ON INDEX "PUBLIC"."T_X" IS 'An index';
-- #out -- A schema
-- #out CREATE SCHEMA "S2";
-- #out COMMENT ON SCHEMA "S2" IS 'A schema';
-- #out -- A function
-- #out CREATE FUNCTION "PUBLIC"."F"("X" INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 10;
-- #out COMMENT ON FUNCTION "PUBLIC"."F" IS 'A function';
-- #out -- A view
-- #out CREATE VIEW "PUBLIC"."V" ("X") AS SELECT x FROM t;
-- #out COMMENT ON VIEW "PUBLIC"."V" IS 'A view';
-- OBJECT_TYPE: FUNCTION OBJECT_NAME: "PUBLIC"."F" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A function TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: INDEX OBJECT_NAME: "PUBLIC"."T_X" PROPERTY_NAME: COMMENT CHARACTER_VALUE: An index TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: SCHEMA OBJECT_NAME: "S2" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A schema TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: VIEW OBJECT_NAME: "PUBLIC"."V" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A view TIMESTAMP_VALUE: NULL

-- # ALTER TABLE and ALTER SEQUENCE keep the comments, and so does a table that
-- # a different table references.
/* extensions V020-01 V020-02 V020-06 */
CREATE SEQUENCE q;
COMMENT ON SEQUENCE q IS 'A sequence';
ALTER SEQUENCE q INCREMENT BY 2;
COMMENT ON TABLE t IS 'The table';
COMMENT ON COLUMN t.y IS 'Why';
ALTER TABLE t ADD COLUMN z INT;
ALTER TABLE t ALTER COLUMN x SET DATA TYPE BIGINT;
SELECT * FROM vsql.object_properties;
START TRANSACTION;
COMMENT ON COLUMN t.z IS 'Zed';
ALTER TABLE t DROP COLUMN y RESTRICT;
SELECT object_name, character_value FROM vsql.object_properties;
ROLLBACK;
SELECT object_name, character_value FROM vsql.object_properties;
-- msg: CREATE SEQUENCE 1
-- msg: COMMENT
-- msg: ALTER SEQUENCE 1
-- msg: COMMENT
-- msg: COMMENT
-- msg: ALTER TABLE 1
-- msg: ALTER TABLE 1
-- OBJECT_TYPE: TABLE OBJECT_NAME: "PUBLIC"."T" PROPERTY_NAME: COMMENT CHARACTER_VALUE: The table TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: COLUMN OBJECT_NAME: "PUBLIC"."T"."Y" PROPERTY_NAME: COMMENT CHARACTER_VALUE: Why TIMESTAMP_VALUE: NULL
-- OBJECT_TYPE: SEQUENCE OBJECT_NAME: "PUBLIC"."Q" PROPERTY_NAME: COMMENT CHARACTER_VALUE: A sequence TIMESTAMP_VALUE: NULL
-- msg: START TRANSACTION
-- msg: COMMENT
-- msg: ALTER TABLE 1
-- OBJECT_NAME: "PUBLIC"."T" CHARACTER_VALUE: The table
-- OBJECT_NAME: "PUBLIC"."T"."Z" CHARACTER_VALUE: Zed
-- OBJECT_NAME: "PUBLIC"."Q" CHARACTER_VALUE: A sequence
-- msg: ROLLBACK
-- OBJECT_NAME: "PUBLIC"."T" CHARACTER_VALUE: The table
-- OBJECT_NAME: "PUBLIC"."T"."Y" CHARACTER_VALUE: Why
-- OBJECT_NAME: "PUBLIC"."Q" CHARACTER_VALUE: A sequence

-- # A comment and an ALTER TABLE cannot change the same table at the same time.
/* extensions V020-01 */
/* connection 1 */
CREATE TABLE t4 (x INT);
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
COMMENT ON TABLE t4 IS 'One';
/* connection 2 */
ALTER TABLE t4 ADD COLUMN y INT;
/* connection 1 */
COMMIT;
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
ALTER TABLE t4 ADD COLUMN y INT;
/* connection 2 */
COMMENT ON TABLE t4 IS 'Two';
/* connection 1 */
COMMIT;
SELECT character_value FROM vsql.object_properties;
-- 1: msg: CREATE TABLE 1
-- 1: msg: START TRANSACTION
-- 1: msg: COMMENT
-- 2: error 40001: serialization failure: avoiding concurrent write on object property
-- 1: msg: COMMIT
-- 1: msg: START TRANSACTION
-- 1: msg: ALTER TABLE 1
-- 2: error 40001: serialization failure: avoiding concurrent write on object property
-- 1: msg: COMMIT
-- 1: CHARACTER_VALUE: One
