-- # SHOW CREATE SCHEMA (V012-01) is the schema and all of its objects, without
-- # the rows.
/* extensions V012-01 */
CREATE SCHEMA s1;
CREATE TABLE s1.t2 (id INT PRIMARY KEY);
CREATE TABLE s1.t1 (x INT REFERENCES s1.t2 (id));
INSERT INTO s1.t2 (id) VALUES (1);
CREATE SEQUENCE s1.seq1;
CREATE VIEW s1.v1 AS SELECT * FROM s1.t1;
CREATE SCHEMA s2;
SHOW CREATE SCHEMA s1;
SHOW CREATE SCHEMA s2;
SHOW CREATE SCHEMA public;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE SEQUENCE 1
-- msg: CREATE VIEW 1
-- msg: CREATE SCHEMA 1
-- DEFINITION: CREATE SCHEMA "S1";
-- CREATE SEQUENCE "S1"."SEQ1" START WITH 1;
-- CREATE TABLE "S1"."T2" (
--   "ID" INTEGER NOT NULL,
--   PRIMARY KEY ("ID")
-- );
-- CREATE TABLE "S1"."T1" (
--   "X" INTEGER,
--   FOREIGN KEY ("X") REFERENCES "S1"."T2" ("ID")
-- );
-- CREATE VIEW "S1"."V1" ("X") AS SELECT * FROM s1.t1;
-- DEFINITION: CREATE SCHEMA "S2";
-- DEFINITION: CREATE SCHEMA "PUBLIC";

-- # The schema must exist, and can't be a schema that isn't in the database.
/* extensions V012-01 */
SHOW CREATE SCHEMA nope;
SHOW CREATE SCHEMA information_schema;
-- error 3F000: invalid schema name: NOPE
-- error 3F000: invalid schema name: INFORMATION_SCHEMA
