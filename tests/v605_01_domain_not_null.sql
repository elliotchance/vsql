-- # NOT NULL is not a <domain constraint> in the standard, which has
-- # CHECK (VALUE IS NOT NULL) instead (V605-01).
/* extensions V605-01 */
/* flags */
CREATE DOMAIN d AS INTEGER NOT NULL;
CREATE DOMAIN d2 AS INTEGER CHECK (VALUE IS NOT NULL);
-- #flags F251, V605-01
-- msg: CREATE DOMAIN 1
-- #flags F251
-- msg: CREATE DOMAIN 1

-- # It is a constraint of the domain, so it applies to a column.
/* extensions V605-01 */
CREATE DOMAIN d AS INTEGER NOT NULL;
CREATE TABLE t (x d);
INSERT INTO t VALUES (NULL);
INSERT INTO t VALUES (1);
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- error 23502: violates non-null constraint: column X
-- msg: INSERT 1
