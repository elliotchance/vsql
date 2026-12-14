-- # A domain is a data type. A column that uses one has the base type of the
-- # domain, and the DEFAULT and NOT NULL of the domain apply to it. The column
-- # can have its own DEFAULT.

CREATE DOMAIN pos AS INTEGER DEFAULT 1 NOT NULL;
CREATE TABLE t (x pos, y pos DEFAULT 5, z pos);
INSERT INTO t (z) VALUES (2);
SELECT * FROM t;
INSERT INTO t (x) VALUES (NULL);
SELECT CAST(7 AS pos);
SELECT CAST(NULL AS pos);
SELECT column_name, domain_schema, domain_name
FROM information_schema.columns WHERE table_name = 'T' ORDER BY ordinal_position;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 1 Y: 5 Z: 2
-- error 23502: violates non-null constraint: column X
-- COL1: 7
-- COL1: NULL
-- COLUMN_NAME: X DOMAIN_SCHEMA: PUBLIC DOMAIN_NAME: POS
-- COLUMN_NAME: Y DOMAIN_SCHEMA: PUBLIC DOMAIN_NAME: POS
-- COLUMN_NAME: Z DOMAIN_SCHEMA: PUBLIC DOMAIN_NAME: POS

-- # A column that ALTER TABLE adds can use a domain too.
CREATE DOMAIN pos AS INTEGER DEFAULT 1 NOT NULL;
CREATE TABLE a (x INT);
ALTER TABLE a ADD COLUMN y pos;
INSERT INTO a (x) VALUES (2);
SELECT * FROM a;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: ALTER TABLE 1
-- msg: INSERT 1
-- X: 2 Y: 1

-- # The CHECK constraint of the domain applies to each column that uses it.
-- # VALUE is the column.
CREATE DOMAIN positive AS INTEGER CHECK (VALUE > 0);
CREATE TABLE c (x positive, y positive);
INSERT INTO c (x, y) VALUES (1, 2);
INSERT INTO c (x, y) VALUES (0, 2);
INSERT INTO c (x, y) VALUES (1, -2);
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.C
-- error 23514: violates check constraint: CHECK (Y > 0) on ":memory:".PUBLIC.C

-- # A domain constraint can have a name, and two columns can use the domain.
CREATE DOMAIN small AS INTEGER CONSTRAINT small_positive CHECK (VALUE > 0);
CREATE TABLE n (x small, y small);
INSERT INTO n (x, y) VALUES (0, 1);
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.N

-- # A domain can be based on a different domain: it has its base type and its
-- # constraints.
CREATE DOMAIN small AS INTEGER CONSTRAINT small_positive CHECK (VALUE > 0);
CREATE DOMAIN tiny AS small;
CREATE TABLE b (x tiny);
INSERT INTO b (x) VALUES (-1);
-- msg: CREATE DOMAIN 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.B
