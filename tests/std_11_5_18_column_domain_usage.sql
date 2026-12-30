-- # The COLUMN_DOMAIN_USAGE view has a row for each column that uses a domain.
CREATE DOMAIN d AS INTEGER;
CREATE SCHEMA s CREATE DOMAIN d AS INTEGER CREATE TABLE t (a d);
CREATE TABLE t (a d, b INTEGER, c d, e s.d);
CREATE VIEW v AS SELECT b FROM t;
SELECT * FROM information_schema.column_domain_usage;
-- msg: CREATE DOMAIN 1
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- DOMAIN_CATALOG: :memory: DOMAIN_SCHEMA: PUBLIC DOMAIN_NAME: D TABLE_CATALOG: :memory: TABLE_SCHEMA: PUBLIC TABLE_NAME: T COLUMN_NAME: A
-- DOMAIN_CATALOG: :memory: DOMAIN_SCHEMA: PUBLIC DOMAIN_NAME: D TABLE_CATALOG: :memory: TABLE_SCHEMA: PUBLIC TABLE_NAME: T COLUMN_NAME: C
-- DOMAIN_CATALOG: :memory: DOMAIN_SCHEMA: S DOMAIN_NAME: D TABLE_CATALOG: :memory: TABLE_SCHEMA: PUBLIC TABLE_NAME: T COLUMN_NAME: E
-- DOMAIN_CATALOG: :memory: DOMAIN_SCHEMA: S DOMAIN_NAME: D TABLE_CATALOG: :memory: TABLE_SCHEMA: S TABLE_NAME: T COLUMN_NAME: A

-- # A column does not use a domain after DROP DOMAIN CASCADE.
CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (a d);
DROP DOMAIN d CASCADE;
SELECT * FROM information_schema.column_domain_usage;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: DROP DOMAIN 1

-- # The COLUMN_DOMAIN_USAGE view needs F251, F341 and F391 (5.18, Conformance
-- # Rules, 1-3). Its short name view needs F251 and F341 (5.77, Conformance
-- # Rules, 3 and 6).
/* flags */
SELECT COUNT(*) FROM information_schema.column_domain_usage;
-- #flags F251, F341, F391
-- COL1: 0

/* flags */
SELECT COUNT(*) FROM information_schema.col_domain_usage;
-- #flags F251, F341
-- COL1: 0
