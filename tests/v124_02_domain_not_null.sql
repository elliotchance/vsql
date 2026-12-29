-- # NOT NULL is not a <domain constraint> in the standard, which has CHECK (VALUE
-- # IS NOT NULL).
/* extensions V124-02 */
/* flags */
CREATE DOMAIN d AS INTEGER NOT NULL;
CREATE DOMAIN d2 AS INTEGER CHECK (VALUE IS NOT NULL);
CREATE TABLE t (a d, b d2, c d NOT NULL);
INSERT INTO t VALUES (NULL, 1, 1);
INSERT INTO t VALUES (1, NULL, 1);
INSERT INTO t VALUES (1, 1, NULL);
INSERT INTO t VALUES (1, 1, 1);
-- #flags F251, V124-02
-- msg: CREATE DOMAIN 1
-- #flags F251
-- msg: CREATE DOMAIN 1
-- #flags F251
-- msg: CREATE TABLE 1
-- #flags
-- error 23502: violates non-null constraint: column A
-- #flags
-- error 23514: violates check constraint: CHECK (B IS NOT NULL) on ":memory:".PUBLIC.T
-- #flags
-- error 23502: violates non-null constraint: column C
-- #flags
-- msg: INSERT 1

-- # A domain can have only one NOT NULL, which can have a name.
/* extensions V124-02 */
CREATE DOMAIN d AS INTEGER NOT NULL NOT NULL;
CREATE DOMAIN d AS INTEGER CONSTRAINT c NOT NULL CHECK (VALUE > 0);
CREATE DOMAIN d2 AS INTEGER CONSTRAINT c CHECK (VALUE > 0);
-- error 42601: syntax error: a domain cannot have more than one NOT NULL
-- msg: CREATE DOMAIN 1
-- error 42710: duplicate constraint: C

-- # The NOT NULL can be DEFERRABLE.
/* extensions V124-02 */
CREATE DOMAIN d AS INTEGER NOT NULL DEFERRABLE INITIALLY DEFERRED;
CREATE TABLE t (a d);
START TRANSACTION;
INSERT INTO t VALUES (NULL);
COMMIT;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: START TRANSACTION
-- msg: INSERT 1
-- error 40002: integrity constraint violation: violates non-null constraint: column A
