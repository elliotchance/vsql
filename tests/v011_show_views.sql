-- # SHOW VIEWS is a vsql extension (V011-01). It is the views of the current
-- # schema, sorted by name, and not the base tables. LIKE is V011-02, and IN
-- # (V011-03) changes the schema.
/* extensions V011-01 V011-02 V011-03 */
/* flags */
CREATE TABLE t1 (x INT);
CREATE VIEW v2 AS SELECT * FROM t1;
CREATE VIEW v1 AS SELECT * FROM t1;
CREATE SCHEMA s1;
CREATE TABLE s1.t3 (x INT);
CREATE VIEW s1.v3 AS SELECT * FROM s1.t3;
SHOW VIEWS;
SHOW VIEWS LIKE '%2';
show views in S1;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE VIEW 1
-- #flags
-- msg: CREATE VIEW 1
-- #flags F171
-- msg: CREATE SCHEMA 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE VIEW 1
-- #flags V011-01
-- TABLE_NAME: V1
-- TABLE_NAME: V2
-- #flags V011-01, V011-02
-- TABLE_NAME: V2
-- #flags V011-01, V011-03
-- TABLE_NAME: V3
