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
