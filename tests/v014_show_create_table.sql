-- # SHOW CREATE TABLE (V014-01) returns the SQL that creates the table again,
-- # in one row. vsql makes the SQL from the table, thus it can have a different
-- # layout than the statement that created the table. It also has the indexes of
-- # the table, but not the index of a constraint.
/* extensions V002-01 V014-01 */
/* flags */
CREATE TABLE artists (id INT PRIMARY KEY, name VARCHAR(100) NOT NULL UNIQUE);
CREATE TABLE albums (id INT PRIMARY KEY, artist_id INT REFERENCES artists (id), title VARCHAR(100) DEFAULT 'untitled', CHECK (id > 0));
CREATE INDEX albums_title ON albums (title);
SHOW CREATE TABLE albums;
show create table artists;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags V002-01
-- msg: CREATE INDEX 1
-- #flags V014-01
-- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
--   "ID" INTEGER NOT NULL,
--   "ARTIST_ID" INTEGER,
--   "TITLE" CHARACTER VARYING(100) DEFAULT 'untitled',
--   PRIMARY KEY ("ID"),
--   FOREIGN KEY ("ARTIST_ID") REFERENCES "PUBLIC"."ARTISTS" ("ID"),
--   CHECK (ID > 0)
-- );
-- CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");
-- #flags V014-01
-- DEFINITION: CREATE TABLE "PUBLIC"."ARTISTS" (
--   "ID" INTEGER NOT NULL,
--   "NAME" CHARACTER VARYING(100) NOT NULL,
--   PRIMARY KEY ("ID"),
--   UNIQUE ("NAME")
-- );

-- # A name can have a schema, and is in the current schema if it does not.
/* extensions V014-01 */
CREATE SCHEMA s1;
CREATE TABLE s1.t1 (x INT);
SET SCHEMA 's1';
SHOW CREATE TABLE t1;
SHOW CREATE TABLE s1.t1;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: SET SCHEMA 1
-- DEFINITION: CREATE TABLE "S1"."T1" (
--   "X" INTEGER
-- );
-- DEFINITION: CREATE TABLE "S1"."T1" (
--   "X" INTEGER
-- );

-- # The table must exist, and must not be a view.
/* extensions V014-01 */
CREATE TABLE t1 (x INT);
CREATE VIEW v1 AS SELECT * FROM t1;
SHOW CREATE TABLE nope;
SHOW CREATE TABLE v1;
SHOW CREATE TABLE nope.t1;
SHOW CREATE TABLE information_schema.tables;
EXPLAIN SHOW CREATE TABLE t1;
SHOW CREATE INDEX x;
SHOW CREATE;
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- error 42P01: no such table: ":memory:".PUBLIC.NOPE
-- error 42601: syntax error: ":memory:".PUBLIC.V1 is a view, not a table
-- error 3F000: invalid schema name: NOPE
-- error 42P01: no such table: ":memory:".INFORMATION_SCHEMA.TABLES
-- error 42601: syntax error: Cannot EXPLAIN SHOW CREATE
-- error 42601: syntax error: unexpected INDEX at line 1, column 13 near "SHOW CREATE INDEX x"
-- error 42601: syntax error: unexpected end of statement at line 1, column 12 near "SHOW CREATE"
