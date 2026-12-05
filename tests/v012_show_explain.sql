-- # SHOW EXPLAIN is a vsql extension (V012-01). It is the steps of the plan of
-- # the statement before it, with the rows, loops and time of each step that
-- # ran (see VSQL.LAST_EXPLAIN). The time of a step changes, so this test shows
-- # the plan of an EXPLAIN, which didn't run.
/* extensions V001-01 V012-01 */
/* flags */
CREATE TABLE t (id INT PRIMARY KEY, x INT);
EXPLAIN SELECT x FROM t WHERE x > 10;
SHOW EXPLAIN;
-- #flags
-- msg: CREATE TABLE 1
-- #flags V001-01
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 10
-- STEP: 3 DESCRIPTION: Calculate X from step 2
-- #flags V012-01
-- STEP: 1 DESCRIPTION: Read all of T ACTUAL_ROWS: NULL ACTUAL_LOOPS: NULL ACTUAL_TIME_MS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 10 ACTUAL_ROWS: NULL ACTUAL_LOOPS: NULL ACTUAL_TIME_MS: NULL
-- STEP: 3 DESCRIPTION: Calculate X from step 2 ACTUAL_ROWS: NULL ACTUAL_LOOPS: NULL ACTUAL_TIME_MS: NULL
