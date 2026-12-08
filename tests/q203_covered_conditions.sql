-- # Q203: Covered conditions (see docs/query-optimizations.rst). Each test runs
-- # a query with the optimization, and again after SET OPTIMIZATIONS DISABLE,
-- # to show what it changes in the plan that runs. The results are the same,
-- # unless the rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q203-01 doesn't check ID >= 2 again. Without it, the condition is checked
-- # for each row that the range reads.
/* extensions V017-01 */
SELECT x FROM t WHERE id >= 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q203-01';
SELECT x FROM t WHERE id >= 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_evaluations FROM vsql.last_explain;
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 2
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID >= 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 2
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 2

-- # A covered = leaves no FILTER step.
/* extensions V017-01 */
SELECT x FROM t WHERE id = 2;
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q203-01';
SELECT x FROM t WHERE id = 2;
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1

-- # A covered BETWEEN leaves no FILTER step.
/* extensions V017-01 */
SELECT x FROM t WHERE id BETWEEN 2 AND 3;
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q203-01';
SELECT x FROM t WHERE id BETWEEN 2 AND 3;
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 AND ID <= 3 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 2
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 AND ID <= 3 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID BETWEEN 2 AND 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 2
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 2

-- # A covered condition of an index leaves no FILTER step.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x);
SELECT id FROM t WHERE x = 20;
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q203-01';
SELECT id FROM t WHERE x = 20;
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 20 OPTIMIZATIONS: Q202-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 20 OPTIMIZATIONS: Q202-01 ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1

-- # Only the covered condition is left out. The other condition is still
-- # checked.
/* extensions V017-01 */
SELECT x FROM t WHERE id >= 2 AND y = 'c';
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q203-01';
SELECT x FROM t WHERE id >= 2 AND y = 'c';
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'c' OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 2
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1
-- msg: SET OPTIMIZATIONS 1
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID >= 2 AND Y = 'c' OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 2
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1

-- # A < isn't covered, so it's checked again.
SELECT x FROM t WHERE id < 3;
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
-- X: 10
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID < 3 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID < 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 2
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 2

-- # A key that isn't an integer isn't covered.
CREATE TABLE s (k VARCHAR(10) PRIMARY KEY, v INT);
INSERT INTO s (k, v) VALUES ('a', 1), ('b', 2);
SELECT v FROM s WHERE k = 'b';
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- V: 2
-- STEP: 1 DESCRIPTION: Read S by its primary key where K = 'b' OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where K = 'b' OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1
-- STEP: 3 DESCRIPTION: Calculate V from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1

-- # A value of literals is covered.
/* extensions V017-01 */
SELECT x FROM t WHERE id = 1 + 1;
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q203-01';
SELECT x FROM t WHERE id = 1 + 1;
SELECT step, description, optimizations, actual_rows, actual_evaluations FROM vsql.last_explain;
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 1 + 1 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 1 + 1 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 1 + 1 OPTIMIZATIONS: Q101-01 ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_EVALUATIONS: 1
