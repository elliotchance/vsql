-- # SHOW TABLES is a vsql extension (V010-01). Each SHOW is a query of the
-- # INFORMATION_SCHEMA, so it returns rows like a SELECT. TABLES is the base
-- # tables of the current schema, sorted by name. Like any keyword, SHOW and its
-- # inspection can be in lower case.
/* extensions V010-01 */
/* flags */
CREATE TABLE t2 (x INT);
CREATE TABLE t1 (x INT);
CREATE VIEW v1 AS SELECT * FROM t1;
SHOW TABLES;
show tables;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE VIEW 1
-- #flags V010-01
-- TABLE_NAME: T1
-- TABLE_NAME: T2
-- #flags V010-01
-- TABLE_NAME: T1
-- TABLE_NAME: T2

-- # A table in another schema is not in SHOW TABLES of the current schema.
/* extensions V010-01 */
CREATE SCHEMA s1;
CREATE TABLE s1.t3 (x INT);
SHOW TABLES;
SET SCHEMA 's1';
SHOW TABLES;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: SET SCHEMA 1
-- TABLE_NAME: T3

-- # IN changes the schema (V010-03). IN CURRENT_SCHEMA is the same as no IN.
/* extensions V010-01 V010-03 */
/* flags */
CREATE SCHEMA s1;
CREATE TABLE s1.t3 (x INT);
CREATE VIEW s1.v3 AS SELECT * FROM s1.t3;
CREATE TABLE t1 (x INT);
SHOW TABLES IN s1;
show tables in S1;
SHOW TABLES IN CURRENT_SCHEMA;
-- #flags F171
-- msg: CREATE SCHEMA 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE VIEW 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags V010-01, V010-03
-- TABLE_NAME: T3
-- #flags V010-01, V010-03
-- TABLE_NAME: T3
-- #flags V010-01, V010-03
-- TABLE_NAME: T1

-- # The schema can be a delimited identifier, with any characters. A schema
-- # that does not exist has no rows.
/* extensions V010-01 V010-03 */
CREATE SCHEMA "it's";
CREATE TABLE "it's".t1 (x INT);
SHOW TABLES IN "it's";
SHOW TABLES IN "IT'S";
SHOW TABLES IN nope;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- TABLE_NAME: T1

-- # LIKE only returns the names that match the pattern (V010-02). It does not
-- # use the case of the letters, like ILIKE. IN and LIKE can be in any order.
/* extensions V010-01 V010-03 V010-02 */
/* flags */
CREATE TABLE artists (x INT);
CREATE TABLE artists_albums (x INT);
CREATE TABLE albums (x INT);
SHOW TABLES LIKE 'artists%';
SHOW TABLES IN CURRENT_SCHEMA LIKE '%ALBUMS';
SHOW TABLES LIKE '%albums' IN CURRENT_SCHEMA;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags V010-01, V010-02
-- TABLE_NAME: ARTISTS
-- TABLE_NAME: ARTISTS_ALBUMS
-- #flags V010-01, V010-02, V010-03
-- TABLE_NAME: ALBUMS
-- TABLE_NAME: ARTISTS_ALBUMS
-- #flags V010-01, V010-02, V010-03
-- TABLE_NAME: ALBUMS
-- TABLE_NAME: ARTISTS_ALBUMS

-- # The pattern must be a string, and each option can only be there one time.
SHOW TABLES LIKE 'T%' ESCAPE '!';
SHOW TABLES LIKE 123;
SHOW TABLES LIKE;
SHOW TABLES LIKE 'A%' LIKE 'B%';
SHOW TABLES IN s1 IN s2;
-- error 42601: syntax error: unexpected ESCAPE at line 1, column 23 near "TABLES LIKE 'T%' ESCAPE '!'"
-- error 42601: syntax error: unexpected number at line 1, column 18 near "SHOW TABLES LIKE 123"
-- error 42601: syntax error: unexpected end of statement at line 1, column 17 near "SHOW TABLES LIKE"
-- error 42601: syntax error: unexpected LIKE at line 1, column 23 near "TABLES LIKE 'A%' LIKE 'B%'"
-- error 42601: syntax error: unexpected IN at line 1, column 19 near "TABLES IN s1 IN s2"

-- # SHOW is a query, so it can be explained.
/* extensions V001-01 V010-01 */
EXPLAIN SHOW TABLES;
-- STEP: 1 DESCRIPTION: VIRTUAL TABLE INFORMATION_SCHEMA.TABLES (TABLE_CATALOG CHARACTER VARYING(128) NOT NULL, TABLE_SCHEMA CHARACTER VARYING(128) NOT NULL, TABLE_NAME CHARACTER VARYING(128) NOT NULL, TABLE_TYPE CHARACTER VARYING(10485760) NOT NULL, SELF_REFERENCING_COLUMN_NAME CHARACTER VARYING(128), REFERENCE_GENERATION CHARACTER VARYING(10485760), USER_DEFINED_TYPE_CATALOG CHARACTER VARYING(128), USER_DEFINED_TYPE_SCHEMA CHARACTER VARYING(128), USER_DEFINED_TYPE_NAME CHARACTER VARYING(128), IS_INSERTABLE_INTO CHARACTER VARYING(3) NOT NULL, IS_TYPED CHARACTER VARYING(3) NOT NULL, COMMIT_ACTION CHARACTER VARYING(10485760))
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where TABLE_CATALOG = CURRENT_CATALOG AND TABLE_SCHEMA = CURRENT_SCHEMA AND TABLE_TYPE = 'BASE TABLE'
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by TABLE_NAME ASC
-- STEP: 4 DESCRIPTION: Calculate TABLE_NAME from step 3

-- # Any other inspection, or no inspection, is an error.
SHOW COLUMNS;
SHOW;
SHOW TABLES x;
SHOW SCHEMAS IN s1;
SHOW TABLES IN;
-- error 42601: syntax error: SHOW must be followed by one of: FUNCTIONS, SCHEMAS, SEQUENCES, TABLES, VIEWS
-- error 42601: syntax error: SHOW must be followed by one of: FUNCTIONS, SCHEMAS, SEQUENCES, TABLES, VIEWS
-- error 42601: syntax error: unexpected identifier at line 1, column 13 near "SHOW TABLES x"
-- error 42601: syntax error: unexpected IN at line 1, column 14 near "SHOW SCHEMAS IN s1"
-- error 42601: syntax error: unexpected end of statement at line 1, column 15 near "SHOW TABLES IN"
