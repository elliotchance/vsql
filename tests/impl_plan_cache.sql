-- # A query that runs again uses the plan that vsql kept, unless the schema
-- # changed.
CREATE TABLE t (x INTEGER);
INSERT INTO t (x) VALUES (1);
SELECT * FROM t;
DROP TABLE t RESTRICT;
CREATE TABLE t (x VARCHAR(10), y INTEGER);
INSERT INTO t (x, y) VALUES ('a', 2);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 1
-- msg: DROP TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: a Y: 2

-- # A table that a ROLLBACK removes is not in a kept plan.
START TRANSACTION;
CREATE TABLE u (a INTEGER);
SELECT * FROM u;
ROLLBACK;
CREATE TABLE u (b VARCHAR(5));
INSERT INTO u (b) VALUES ('z');
SELECT * FROM u;
-- msg: START TRANSACTION
-- msg: CREATE TABLE 1
-- msg: ROLLBACK
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- B: z
