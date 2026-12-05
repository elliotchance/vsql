-- # A base table can be inserted into. vsql doesn't have typed or temporary
-- # tables, so their columns are NULL (6.50, Description, 3 to 6).
CREATE TABLE foo (x INT);
SELECT * FROM information_schema.tables WHERE table_name = 'FOO';
-- msg: CREATE TABLE 1
-- TABLE_CATALOG: :memory: TABLE_SCHEMA: PUBLIC TABLE_NAME: FOO TABLE_TYPE: BASE TABLE SELF_REFERENCING_COLUMN_NAME: NULL REFERENCE_GENERATION: NULL USER_DEFINED_TYPE_CATALOG: NULL USER_DEFINED_TYPE_SCHEMA: NULL USER_DEFINED_TYPE_NAME: NULL IS_INSERTABLE_INTO: YES IS_TYPED: NO COMMIT_ACTION: NULL

-- # Tables are ordered by schema and name.
CREATE SCHEMA s;
CREATE TABLE s.b (x INT);
CREATE TABLE s.a (x INT);
CREATE TABLE "lower case" (x INT);
CREATE TABLE z (x INT);
SELECT table_schema, table_name FROM information_schema.tables WHERE table_schema <> 'INFORMATION_SCHEMA';
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- TABLE_SCHEMA: PUBLIC TABLE_NAME: Z
-- TABLE_SCHEMA: PUBLIC TABLE_NAME: lower case
-- TABLE_SCHEMA: S TABLE_NAME: A
-- TABLE_SCHEMA: S TABLE_NAME: B

-- # The views are virtual tables, which are built from the catalog when they're
-- # read.
/* extensions V001-01 */
EXPLAIN SELECT table_name FROM information_schema.tables;
-- STEP: 1 DESCRIPTION: Read all of virtual table TABLES
-- STEP: 2 DESCRIPTION: Calculate TABLE_NAME from step 1

-- # Virtual tables registered on a connection aren't part of the catalog.
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT) AS VALUES 1 */
SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'PUBLIC';
-- COL1: 0
