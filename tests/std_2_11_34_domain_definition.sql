-- # CREATE DOMAIN gives a name to a data type. AS is optional. Each schema has
-- # its own domains.
CREATE DOMAIN d1 AS NUMERIC(10, 2);
CREATE DOMAIN d2 INTEGER;
CREATE DOMAIN d1 AS INTEGER;
CREATE DOMAIN foo.d AS INTEGER;
CREATE DOMAIN information_schema.d AS INTEGER;
CREATE DOMAIN big AS VARCHAR(10485761);
CREATE SCHEMA s CREATE DOMAIN d1 AS DATE CREATE TABLE t (a d1);
CREATE SCHEMA s3 CREATE DOMAIN s.d3 AS DATE;
VALUES ROW(TYPEOF(CAST(1 AS d1)), TYPEOF(CAST(1 AS d2)), TYPEOF(CAST('2024-03-15' AS s.d1)));
-- msg: CREATE DOMAIN 1
-- msg: CREATE DOMAIN 1
-- error 42710: duplicate domain: ":memory:".PUBLIC.D1
-- error 3F000: invalid schema name: FOO
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only
-- error 42601: syntax error: CHARACTER VARYING length must not be greater than 10485760
-- msg: CREATE SCHEMA 1
-- error 42601: syntax error: S.D3 must be in schema S3
-- COL1: NUMERIC(10, 2) COL2: INTEGER COL3: DATE

-- # A domain cannot have a default or a constraint.
CREATE DOMAIN d AS INTEGER DEFAULT 1;
CREATE DOMAIN d AS INTEGER CHECK (VALUE > 0);
CREATE DOMAIN d AS INTEGER CONSTRAINT c CHECK (VALUE > 0);
CREATE DOMAIN d AS INTEGER NOT NULL;
EXPLAIN CREATE DOMAIN d AS INTEGER;
EXPLAIN DROP DOMAIN d;
-- error 42601: syntax error: a domain cannot have a default or a constraint
-- error 42601: syntax error: a domain cannot have a default or a constraint
-- error 42601: syntax error: a domain cannot have a default or a constraint
-- error 42601: syntax error: a domain cannot have a default or a constraint
-- error 42601: syntax error: Cannot EXPLAIN CREATE DOMAIN
-- error 42601: syntax error: Cannot EXPLAIN DROP DOMAIN

-- # DROP DOMAIN is an error if a column uses the domain (RESTRICT, which is the
-- # default). With CASCADE, the column keeps the data type.
/* extensions V013-01 */
CREATE DOMAIN d AS INTEGER;
CREATE DOMAIN d2 AS INTEGER;
CREATE TABLE t (a d, b d2, c INTEGER);
DROP DOMAIN d;
DROP DOMAIN d RESTRICT;
DROP DOMAIN d CASCADE;
DROP DOMAIN d;
SHOW CREATE TABLE t;
-- msg: CREATE DOMAIN 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.D: table ":memory:".PUBLIC.T
-- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.D: table ":memory:".PUBLIC.T
-- msg: DROP DOMAIN 1
-- error 42704: no such domain: ":memory:".PUBLIC.D
-- DEFINITION: CREATE TABLE "PUBLIC"."T" (
--   "A" INTEGER,
--   "B" "PUBLIC"."D2",
--   "C" INTEGER
-- );

-- # A CAST that uses the domain is always an error, also with CASCADE. A domain
-- # with the same name in a different schema is not the same domain.
/* extensions V104-01 V119-01 V303-01 */
CREATE DOMAIN d AS INTEGER;
CREATE SCHEMA s CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (a INTEGER CHECK (CAST(a AS public.d) > 0));
DROP DOMAIN d CASCADE;
DROP TABLE t;
CREATE VIEW v AS SELECT CAST(1 AS d) AS a FROM (VALUES 1) AS t;
DROP DOMAIN d CASCADE;
DROP VIEW v;
CREATE FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN a::d;
DROP DOMAIN d CASCADE;
DROP DOMAIN s.d;
DROP FUNCTION f RESTRICT;
DROP DOMAIN d;
-- msg: CREATE DOMAIN 1
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.D: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.D: view PUBLIC.V
-- msg: DROP VIEW 1
-- msg: CREATE FUNCTION 1
-- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.D: function ":memory:".PUBLIC.F
-- msg: DROP DOMAIN 1
-- msg: DROP FUNCTION 1
-- msg: DROP DOMAIN 1

-- # DROP SCHEMA drops its domains like DROP DOMAIN CASCADE.
/* extensions V119-01 */
CREATE SCHEMA s CREATE DOMAIN d AS SMALLINT CREATE VIEW v AS SELECT CAST(1 AS d) AS a FROM (VALUES 1) AS t;
CREATE TABLE t (a s.d);
CREATE VIEW v AS SELECT CAST(a AS s.d) AS a FROM t;
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
DROP VIEW v;
DROP SCHEMA s CASCADE;
SELECT data_type FROM information_schema.columns WHERE table_name = 'T';
VALUES CAST(1 AS s.d);
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on S
-- error 2BP01: dependent objects still exist on domain ":memory:".S.D: view PUBLIC.V
-- msg: DROP VIEW 1
-- msg: DROP SCHEMA 1
-- DATA_TYPE: SMALLINT
-- error 3F000: invalid schema name: S

-- # A domain has the default character set of its schema (11.34, Syntax Rules,
-- # 4). DROP CHARACTER SET is an error if a domain uses the character set.
CREATE CHARACTER SET cs AS GET SQL_TEXT;
CREATE DOMAIN d AS VARCHAR(5) CHARACTER SET public.cs;
CREATE SCHEMA s DEFAULT CHARACTER SET public.cs CREATE DOMAIN d AS CHAR(2) CREATE TABLE t (a d, b public.i4);
CREATE SCHEMA s DEFAULT CHARACTER SET public.cs CREATE DOMAIN d AS CHAR(2) CREATE TABLE t (a d);
SELECT character_set_name FROM information_schema.columns WHERE table_schema = 'S';
DROP SCHEMA s CASCADE;
DROP CHARACTER SET cs;
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE DOMAIN 1
-- error 42704: no such data type: PUBLIC.I4
-- msg: CREATE SCHEMA 1
-- CHARACTER_SET_NAME: CS
-- msg: DROP SCHEMA 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.CS: domain ":memory:".PUBLIC.D

-- # A ROLLBACK undoes CREATE DOMAIN and DROP DOMAIN.
CREATE DOMAIN d AS SMALLINT;
START TRANSACTION;
CREATE DOMAIN d2 AS INTEGER;
CREATE TABLE t (a d2);
DROP DOMAIN d;
ROLLBACK;
VALUES TYPEOF(CAST(1 AS d));
CREATE TABLE t (a d2);
-- msg: CREATE DOMAIN 1
-- msg: START TRANSACTION
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: DROP DOMAIN 1
-- msg: ROLLBACK
-- COL1: SMALLINT
-- error 42704: no such data type: D2

-- # CREATE DOMAIN, the use of a domain and DROP DOMAIN need F251.
/* flags */
CREATE DOMAIN d AS INTEGER;
/* flags */
CREATE TABLE t (a d);
/* flags */
VALUES CAST(1 AS d);
/* flags */
DROP DOMAIN d CASCADE;
-- #flags F251
-- msg: CREATE DOMAIN 1
-- #flags F251
-- msg: CREATE TABLE 1
-- #flags F251, F641, F661
-- COL1: 1
-- #flags F251
-- msg: DROP DOMAIN 1
