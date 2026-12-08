/* setup */
CREATE TABLE t1 (x INT, y VARCHAR(10));
CREATE TABLE t2 (x INT, z INT);
INSERT INTO t1 (x, y) VALUES (1, 'a'), (2, 'b'), (3, 'b'), (NULL, 'c');
INSERT INTO t2 (x, z) VALUES (2, 20), (3, 30), (3, 31);

-- # EXPLAIN shows the subquery as part of the WHERE.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 WHERE EXISTS (SELECT * FROM t2 WHERE t2.x = t1.x);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM T2 WHERE T2.X = T1.X)
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

-- # A subquery's steps aren't in the plan, so its work (the rows that it reads,
-- # its evaluations and its hash probes) is in the step that evaluates it. A
-- # correlated subquery reads T2 again for each row of T1, so the filter reads
-- # 12 rows (4 rows of T1 and 3 rows of T2 for each of them).
SELECT * FROM t1 WHERE EXISTS (SELECT * FROM t2 WHERE t2.x > t1.x);
SELECT step, operator, actual_rows, actual_rows_read, actual_evaluations FROM vsql.last_explain;
-- X: 1 Y: a
-- X: 2 Y: b
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_EVALUATIONS: 0
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 12 ACTUAL_EVALUATIONS: 26
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 4

-- # A subquery in the select list is in the step that calculates the columns.
SELECT x, (SELECT COUNT(*) FROM t2 WHERE t2.x = t1.x) AS n FROM t1;
SELECT step, operator, actual_rows, actual_rows_read, actual_evaluations FROM vsql.last_explain;
-- X: 1 N: 0
-- X: 2 N: 1
-- X: 3 N: 2
-- X: NULL N: 0
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_EVALUATIONS: 0
-- STEP: 2 OPERATOR: PROJECT ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 12 ACTUAL_EVALUATIONS: 24

-- # The work of a subquery in a subquery is also in the step of the outermost
-- # query that evaluates it. Neither subquery is correlated, so the filter reads
-- # the 3 rows of T2 and the 4 rows of T1 one time each.
SELECT y FROM t1 WHERE x IN (SELECT x FROM t2 WHERE z > (SELECT MIN(x) FROM t1));
SELECT step, operator, actual_rows, actual_rows_read, actual_evaluations FROM vsql.last_explain;
-- warning 01003: null value eliminated in set function
-- Y: b
-- Y: b
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_EVALUATIONS: 0
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 7 ACTUAL_EVALUATIONS: 11
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 2
