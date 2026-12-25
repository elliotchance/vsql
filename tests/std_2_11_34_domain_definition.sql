-- # CREATE DOMAIN defines a named data type, with an optional AS. DROP DOMAIN
-- # drops it. Both are flagged with F251.

CREATE DOMAIN d1 AS INTEGER;
CREATE DOMAIN d2 INTEGER;
CREATE DOMAIN d1 AS INTEGER;
CREATE DOMAIN foo.d AS INTEGER;
-- msg: CREATE DOMAIN 1
-- msg: CREATE DOMAIN 1
-- error 42P07: duplicate domain: ":memory:".PUBLIC.D1
-- error 3F000: invalid schema name: FOO

-- # The DOMAINS view has a row for each domain, with the base data type, and
-- # DROP SCHEMA drops the domains of the schema.
CREATE SCHEMA s;
CREATE DOMAIN s.d AS SMALLINT;
SELECT domain_schema, domain_name, data_type
FROM information_schema.domains ORDER BY domain_schema, domain_name;
DROP SCHEMA s CASCADE;
SELECT COUNT(*) FROM information_schema.domains;
-- msg: CREATE SCHEMA 1
-- msg: CREATE DOMAIN 1
-- DOMAIN_SCHEMA: S DOMAIN_NAME: D DATA_TYPE: SMALLINT
-- msg: DROP SCHEMA 1
-- COL1: 0

-- # A missing domain, and a domain that already exists.
CREATE DOMAIN d2 AS INTEGER;
DROP DOMAIN d2;
DROP DOMAIN d2;
-- msg: CREATE DOMAIN 1
-- msg: DROP DOMAIN 1
-- error 42P01: no such domain: ":memory:".PUBLIC.D2

-- # A column that uses the domain prevents DROP DOMAIN (RESTRICT by default).
-- # CASCADE keeps the column, with the base type of the domain.
CREATE DOMAIN d1 AS INTEGER;
CREATE TABLE t (x d1);
DROP DOMAIN d1;
DROP DOMAIN d1 CASCADE;
SELECT data_type FROM information_schema.columns
WHERE table_name = 'T' AND column_name = 'X';
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.D1
-- msg: DROP DOMAIN 1
-- DATA_TYPE: INTEGER

-- # A domain can be an element of CREATE SCHEMA.
CREATE SCHEMA s2 CREATE DOMAIN d2 AS INTEGER;
SELECT domain_schema, domain_name FROM information_schema.domains
WHERE domain_schema = 'S2';
-- msg: CREATE SCHEMA 1
-- DOMAIN_SCHEMA: S2 DOMAIN_NAME: D2

-- # CREATE DOMAIN, a domain as a data type and DROP DOMAIN are flagged with
-- # F251.
/* flags */
CREATE DOMAIN d AS INTEGER;
/* flags */
CREATE TABLE t (x d);
/* flags */
DROP DOMAIN d CASCADE;
-- #flags F251
-- msg: CREATE DOMAIN 1
-- #flags F251
-- msg: CREATE TABLE 1
-- #flags F251
-- msg: DROP DOMAIN 1

-- # The dump has the domains, before the tables that use them, and loading it
-- # keeps them. The constraints of the domain are not in the table of the dump,
-- # because the domain adds them again when the dump is read.
/* extensions V605-01 */
CREATE DOMAIN pos AS INTEGER DEFAULT 1 NOT NULL CHECK (VALUE > 0);
CREATE DOMAIN pos2 AS SMALLINT;
CREATE TABLE p (x pos);
INSERT INTO p DEFAULT VALUES;
/* out */
/* in */
SELECT * FROM p;
-- msg: CREATE DOMAIN 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- #out CREATE DOMAIN "PUBLIC"."POS" AS INTEGER DEFAULT 1 NOT NULL CHECK ("VALUE" > 0);
-- #out CREATE DOMAIN "PUBLIC"."POS2" AS SMALLINT;
-- #out CREATE TABLE "PUBLIC"."P" (
-- #out   "X" "PUBLIC"."POS" DEFAULT 1 NOT NULL
-- #out );
-- #out INSERT INTO "PUBLIC"."P" ("X") VALUES (1);
-- X: 1
SELECT check_clause FROM information_schema.check_constraints WHERE check_clause <> 'X IS NOT NULL';
-- CHECK_CLAUSE: X > 0

-- # A domain constraint can have constraint characteristics.
/* extensions V605-01 */
CREATE DOMAIN dc AS INTEGER NOT NULL DEFERRABLE INITIALLY DEFERRED;
CREATE DOMAIN dc2 AS INTEGER CHECK (VALUE > 0) NOT DEFERRABLE;
-- msg: CREATE DOMAIN 1
-- msg: CREATE DOMAIN 1

-- # A name that is not a domain is not a data type.
CREATE DOMAIN d1 AS INTEGER;
CREATE TABLE t (x nope);
-- msg: CREATE DOMAIN 1
-- error 42601: syntax error: unexpected ")" at line 1, column 23 near "(x nope)", expecting "."

-- # A domain constraint cannot be NOT ENFORCED.
CREATE DOMAIN de AS INTEGER CHECK (VALUE > 0) NOT ENFORCED;
-- error 42601: syntax error: a domain constraint cannot be NOT ENFORCED


-- # A subquery is not allowed in a domain CHECK, like a table CHECK.
CREATE TABLE ts (x INT);
CREATE DOMAIN bad AS INTEGER CHECK (VALUE > (SELECT 1 FROM ts));
-- msg: CREATE TABLE 1
-- error 42601: syntax error: a subquery cannot be used in a CHECK constraint

-- # A constraint name is unique in the schema.
CREATE DOMAIN c1 AS INTEGER CONSTRAINT c1 CHECK (VALUE > 0);
CREATE DOMAIN c2 AS INTEGER CONSTRAINT c1 CHECK (VALUE > 0);
CREATE TABLE tc (x INT CONSTRAINT c1 CHECK (x > 0));
-- msg: CREATE DOMAIN 1
-- error 42710: duplicate constraint: C1
-- error 42710: duplicate constraint: C1
-- # A ROLLBACK removes a domain in a :memory: database too.
START TRANSACTION;
CREATE DOMAIN rb AS INTEGER CHECK (VALUE > 0);
ROLLBACK;
SELECT COUNT(*) FROM information_schema.domains WHERE domain_name = 'RB';
CREATE TABLE trb2 (r rb);
-- msg: START TRANSACTION
-- msg: CREATE DOMAIN 1
-- msg: ROLLBACK
-- COL1: 0
-- error 42601: syntax error: unexpected ")" at line 1, column 24 near "(r rb)", expecting "."

-- # A domain is not a <data type>, so a function cannot have it as a parameter
-- # type or as its result type (11.60).
CREATE DOMAIN rb2 AS INTEGER CHECK (VALUE > 0);
CREATE FUNCTION f(x rb2) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION g(x INTEGER) RETURNS rb2 CONTAINS SQL RETURN x;
-- msg: CREATE DOMAIN 1
-- error 42601: syntax error: unexpected identifier at line 1, column 21 near "f(x rb2)"
-- error 42601: syntax error: unexpected identifier at line 1, column 38 near "INTEGER) RETURNS rb2 CONTAINS"
