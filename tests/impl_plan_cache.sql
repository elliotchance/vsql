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

-- # A kept plan counts only the rows and loops of the run of the statement,
-- # not of the runs before it (see VSQL.LAST_EXPLAIN).
CREATE TABLE w (x INTEGER);
INSERT INTO w (x) VALUES (1), (2);
SELECT * FROM w JOIN w AS w2 ON w.x = w2.x;
SELECT * FROM w JOIN w AS w2 ON w.x = w2.x;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- X: 1 X: 1
-- X: 2 X: 2
-- X: 1 X: 1
-- X: 2 X: 2
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: SCAN ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: SUBPLAN ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: HASH_BUILD ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 5 OPERATOR: HASH_JOIN ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 6 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
