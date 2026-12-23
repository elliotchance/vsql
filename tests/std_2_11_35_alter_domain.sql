-- # ALTER DOMAIN changes the definition of a domain. A column that uses the
-- # domain has the changes too. ALTER DOMAIN is flagged with F711.
-- #
-- # SET DEFAULT and DROP DEFAULT:

CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d);
ALTER DOMAIN d SET DEFAULT 1;
INSERT INTO t DEFAULT VALUES;
ALTER DOMAIN d DROP DEFAULT;
INSERT INTO t DEFAULT VALUES;
SELECT * FROM t;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: ALTER DOMAIN 1
-- msg: INSERT 1
-- msg: ALTER DOMAIN 1
-- msg: INSERT 1
-- X: 1
-- X: 1

-- # DROP DEFAULT gives the default to each column that has none (GR 2).

CREATE DOMAIN d AS INTEGER DEFAULT 5;
CREATE TABLE t (a d, b INTEGER);
ALTER TABLE t ALTER COLUMN a DROP DEFAULT;
ALTER DOMAIN d DROP DEFAULT;
INSERT INTO t (b) VALUES (2);
SELECT a FROM t;
SELECT column_default FROM information_schema.columns WHERE table_name = 'T' AND column_name = 'A';
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: ALTER TABLE 1
-- msg: ALTER DOMAIN 1
-- msg: INSERT 1
-- A: 5
-- COLUMN_DEFAULT: 5

-- # A column with its own DEFAULT keeps it.

CREATE DOMAIN d AS INTEGER DEFAULT 1;
CREATE TABLE t (x d DEFAULT 2, y d);
ALTER DOMAIN d SET DEFAULT 3;
INSERT INTO t DEFAULT VALUES;
SELECT * FROM t;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: ALTER DOMAIN 1
-- msg: INSERT 1
-- X: 2 Y: 3

-- # The new default is checked like the default of a column.

CREATE DOMAIN d AS INTEGER;
ALTER DOMAIN d SET DEFAULT 'x';
ALTER DOMAIN d SET DEFAULT 1.5;
ALTER DOMAIN d SET DEFAULT NULL;
ALTER DOMAIN d DROP DEFAULT;
-- msg: CREATE DOMAIN 1
-- error 42601: syntax error: DEFAULT 'x' is not valid for column D INTEGER
-- error 42601: syntax error: DEFAULT 1.5 is not valid for column D INTEGER
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1

-- # DROP DEFAULT needs a default.

CREATE DOMAIN d AS INTEGER;
ALTER DOMAIN d DROP DEFAULT;
-- msg: CREATE DOMAIN 1
-- error 42601: syntax error: domain ":memory:".PUBLIC.D has no DEFAULT

-- # The default is in the INFORMATION_SCHEMA.

CREATE DOMAIN d AS INTEGER;
ALTER DOMAIN d SET DEFAULT 5;
SELECT domain_default FROM information_schema.domains WHERE domain_name = 'D';
ALTER DOMAIN d DROP DEFAULT;
SELECT domain_default FROM information_schema.domains WHERE domain_name = 'D';
-- msg: CREATE DOMAIN 1
-- msg: ALTER DOMAIN 1
-- DOMAIN_DEFAULT: 5
-- msg: ALTER DOMAIN 1
-- DOMAIN_DEFAULT: NULL

-- # ADD CHECK checks the rows of the column that uses the domain, and the rows
-- # that are inserted after it.

CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d);
INSERT INTO t VALUES (1);
ALTER DOMAIN d ADD CONSTRAINT pos CHECK (VALUE > 0);
INSERT INTO t VALUES (-1);
INSERT INTO t VALUES (2);
SELECT * FROM t;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: ALTER DOMAIN 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.T
-- msg: INSERT 1
-- X: 1
-- X: 2

-- # A row that violates the new CHECK is an error, and the domain keeps its
-- # definition.

CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d);
INSERT INTO t VALUES (-1);
ALTER DOMAIN d ADD CONSTRAINT pos CHECK (VALUE > 0);
INSERT INTO t VALUES (-2);
SELECT * FROM t;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.T
-- msg: INSERT 1
-- X: -1
-- X: -2

-- # ADD NOT NULL checks the rows of the column that uses the domain.

/* extensions V605-01 */
CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d);
INSERT INTO t VALUES (NULL);
ALTER DOMAIN d ADD CONSTRAINT nn NOT NULL;
DELETE FROM t;
ALTER DOMAIN d ADD CONSTRAINT nn NOT NULL;
INSERT INTO t VALUES (NULL);
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23502: violates non-null constraint: column X
-- msg: DELETE 1
-- msg: ALTER DOMAIN 1
-- error 23502: violates non-null constraint: column X

-- # A constraint name must be new.

/* extensions V605-01 */
CREATE DOMAIN d AS INTEGER;
ALTER DOMAIN d ADD CONSTRAINT c CHECK (VALUE > 0);
ALTER DOMAIN d ADD CONSTRAINT c CHECK (VALUE < 10);
ALTER DOMAIN d ADD CONSTRAINT c NOT NULL;
-- msg: CREATE DOMAIN 1
-- msg: ALTER DOMAIN 1
-- error 42710: duplicate constraint: C
-- error 42710: duplicate constraint: C

-- # DROP CONSTRAINT removes a constraint from the domain and from the columns
-- # that use it. RESTRICT is an extension that fails when a column uses the
-- # domain, and CASCADE removes it from the column too.

/* extensions V606-01 */
CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d);
ALTER DOMAIN d ADD CONSTRAINT pos CHECK (VALUE > 0);
ALTER DOMAIN d DROP CONSTRAINT pos;
ALTER DOMAIN d ADD CONSTRAINT pos CHECK (VALUE > 0);
ALTER DOMAIN d DROP CONSTRAINT pos RESTRICT;
ALTER DOMAIN d DROP CONSTRAINT pos CASCADE;
INSERT INTO t VALUES (-1);
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1
-- error 2BP01: dependent objects still exist on constraint POS on ":memory:".PUBLIC.D
-- msg: ALTER DOMAIN 1
-- msg: INSERT 1

-- # DROP CONSTRAINT of a NOT NULL, and of a constraint that does not exist.

/* extensions V605-01 V606-01 */
CREATE DOMAIN d AS INTEGER CONSTRAINT nn NOT NULL;
CREATE TABLE t (x d);
ALTER DOMAIN d DROP CONSTRAINT nn;
INSERT INTO t VALUES (NULL);
DELETE FROM t;
ALTER DOMAIN d ADD CONSTRAINT nn NOT NULL;
ALTER DOMAIN d DROP CONSTRAINT nn RESTRICT;
ALTER DOMAIN d DROP CONSTRAINT nn CASCADE;
ALTER DOMAIN d DROP CONSTRAINT nope;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: ALTER DOMAIN 1
-- msg: INSERT 1
-- msg: DELETE 1
-- msg: ALTER DOMAIN 1
-- error 2BP01: dependent objects still exist on constraint NN on ":memory:".PUBLIC.D
-- msg: ALTER DOMAIN 1
-- error 42704: no such constraint: NOPE on ":memory:".PUBLIC.D

-- # SET NOT NULL and DROP NOT NULL.

/* extensions V605-02 V605-03 */
CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d);
INSERT INTO t VALUES (NULL);
ALTER DOMAIN d SET NOT NULL;
DELETE FROM t;
ALTER DOMAIN d SET NOT NULL;
INSERT INTO t VALUES (NULL);
ALTER DOMAIN d DROP NOT NULL;
INSERT INTO t VALUES (NULL);
SELECT * FROM t;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23502: violates non-null constraint: column X
-- msg: DELETE 1
-- msg: ALTER DOMAIN 1
-- error 23502: violates non-null constraint: column X
-- msg: ALTER DOMAIN 1
-- msg: INSERT 1
-- X: NULL

-- # The domain must exist, and it cannot be in the INFORMATION_SCHEMA.

ALTER DOMAIN nope SET DEFAULT 1;
ALTER DOMAIN information_schema.domains SET DEFAULT 1;
-- error 42P01: no such domain: ":memory:".PUBLIC.NOPE
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only

-- # Every form of ALTER DOMAIN is flagged with F711 (and a named constraint
-- # is flagged with F491).

/* extensions V605-01 V605-02 V605-03 V606-01 */
/* flags */
CREATE DOMAIN d AS INTEGER;
/* flags */
ALTER DOMAIN d SET DEFAULT 1;
/* flags */
ALTER DOMAIN d ADD CHECK (VALUE > 0);
/* flags */
ALTER DOMAIN d ADD CONSTRAINT c NOT NULL;
/* flags */
ALTER DOMAIN d DROP DEFAULT;
/* flags */
ALTER DOMAIN d DROP CONSTRAINT c CASCADE;
/* flags */
ALTER DOMAIN d SET NOT NULL;
/* flags */
ALTER DOMAIN d DROP NOT NULL;
-- #flags F251
-- msg: CREATE DOMAIN 1
-- #flags F711
-- msg: ALTER DOMAIN 1
-- #flags F711
-- msg: ALTER DOMAIN 1
-- #flags F491, F711, V605-01
-- msg: ALTER DOMAIN 1
-- #flags F711
-- msg: ALTER DOMAIN 1
-- #flags F491, F711, V606-01
-- msg: ALTER DOMAIN 1
-- #flags F711, V605-02
-- msg: ALTER DOMAIN 1
-- #flags F711, V605-03
-- msg: ALTER DOMAIN 1

-- # A ROLLBACK restores the domain and the columns.

CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d);
START TRANSACTION;
ALTER DOMAIN d SET DEFAULT 2;
ALTER DOMAIN d ADD CONSTRAINT pos CHECK (VALUE > 0);
ROLLBACK;
INSERT INTO t DEFAULT VALUES;
INSERT INTO t VALUES (-1);
SELECT * FROM t;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: START TRANSACTION
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1
-- msg: ROLLBACK
-- msg: INSERT 1
-- msg: INSERT 1
-- X: NULL
-- X: -1

-- # The changed domain is read back from the file.

/* connection 1 */
CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d);
ALTER DOMAIN d SET DEFAULT 2;
ALTER DOMAIN d ADD CONSTRAINT pos CHECK (VALUE > 0);
/* connection 2 */
INSERT INTO t DEFAULT VALUES;
INSERT INTO t VALUES (-1);
SELECT * FROM t;
-- 1: msg: CREATE DOMAIN 1
-- 1: msg: CREATE TABLE 1
-- 1: msg: ALTER DOMAIN 1
-- 1: msg: ALTER DOMAIN 1
-- 2: msg: INSERT 1
-- 2: error 23514: violates check constraint: CHECK (X > 0) on "test".PUBLIC.T
-- 2: X: 2

-- # The dump has the changed domain, and loading it keeps it.
/* extensions V605-02 */
CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d);
INSERT INTO t VALUES (1);
ALTER DOMAIN d SET DEFAULT 5;
ALTER DOMAIN d ADD CONSTRAINT pos CHECK (VALUE > 0);
ALTER DOMAIN d SET NOT NULL;
/* out */
/* in */
INSERT INTO t DEFAULT VALUES;
INSERT INTO t VALUES (-1);
SELECT * FROM t;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1
-- #out CREATE DOMAIN "PUBLIC"."D" AS INTEGER DEFAULT 5 NOT NULL CONSTRAINT "POS" CHECK ("VALUE" > 0);
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "X" "PUBLIC"."D" DEFAULT 5 NOT NULL
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("X") VALUES (1);
-- msg: INSERT 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.T
-- X: 1
-- X: 5

-- # Two columns of two tables use the domain.

CREATE DOMAIN d AS INTEGER;
CREATE TABLE t1 (x d, y d);
CREATE TABLE t2 (z d);
ALTER DOMAIN d ADD CONSTRAINT pos CHECK (VALUE > 0);
INSERT INTO t1 VALUES (-1, 1);
INSERT INTO t1 VALUES (1, -1);
INSERT INTO t2 VALUES (-1);
INSERT INTO t2 VALUES (1);
SELECT * FROM t2;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: ALTER DOMAIN 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.T1
-- error 23514: violates check constraint: CHECK (Y > 0) on ":memory:".PUBLIC.T1
-- error 23514: violates check constraint: CHECK (Z > 0) on ":memory:".PUBLIC.T2
-- msg: INSERT 1
-- Z: 1

-- # A repeated SET NOT NULL or DROP NOT NULL changes nothing.

/* extensions V605-02 V605-03 */
CREATE DOMAIN d AS INTEGER;
ALTER DOMAIN d SET NOT NULL;
ALTER DOMAIN d SET NOT NULL;
ALTER DOMAIN d DROP NOT NULL;
ALTER DOMAIN d DROP NOT NULL;
-- msg: CREATE DOMAIN 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1

-- # A column that already has its own NOT NULL is not changed by SET NOT NULL,
-- # and DROP NOT NULL leaves a column without NOT NULL alone.

/* extensions V605-02 V605-03 */
CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x d NOT NULL);
ALTER DOMAIN d SET NOT NULL;
ALTER TABLE t ALTER COLUMN x DROP NOT NULL;
ALTER DOMAIN d DROP NOT NULL;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER TABLE 1
-- msg: ALTER DOMAIN 1

-- # An identity column of a domain keeps its own value, for SET DEFAULT and
-- # DROP DEFAULT.

CREATE DOMAIN d AS INTEGER DEFAULT 1;
CREATE TABLE t (id d GENERATED ALWAYS AS IDENTITY);
ALTER DOMAIN d SET DEFAULT 3;
ALTER DOMAIN d DROP DEFAULT;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1

-- # The constraint characteristics of ADD NOT NULL and ADD CHECK are kept.

/* extensions V605-01 */
CREATE DOMAIN d AS INTEGER;
ALTER DOMAIN d ADD NOT NULL DEFERRABLE;
ALTER DOMAIN d ADD CHECK (VALUE > 0) DEFERRABLE;
-- msg: CREATE DOMAIN 1
-- msg: ALTER DOMAIN 1
-- msg: ALTER DOMAIN 1

-- # A table that the file reads already has the CHECK of the domain.

CREATE DOMAIN d AS INTEGER CHECK (VALUE > 0);
CREATE TABLE t (CHECK (X > 0), x d);
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
