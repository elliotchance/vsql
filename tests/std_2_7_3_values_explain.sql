-- # FETCH and OFFSET of the outer query apply to the rows of the VALUES. An
-- # OFFSET past the last row returns no rows.
/* extensions V001-01 */
EXPLAIN SELECT * FROM (VALUES ROW(1, 2), ROW(3, 4), ROW(5, 6)) AS t1 (foo, bar)
FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: VALUES (FOO INTEGER, BAR INTEGER) = ROW(1, 2), ROW(3, 4), ROW(5, 6)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T1
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate FOO, BAR from step 3

/* extensions V001-01 */
EXPLAIN SELECT * FROM (VALUES ROW(1, 2), ROW(3, 4), ROW(5, 6)) AS t1 (foo, bar)
OFFSET 1 ROW;
-- STEP: 1 DESCRIPTION: VALUES (FOO INTEGER, BAR INTEGER) = ROW(1, 2), ROW(3, 4), ROW(5, 6)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T1
-- STEP: 3 DESCRIPTION: Keep OFFSET 1 ROWS of step 2
-- STEP: 4 DESCRIPTION: Calculate FOO, BAR from step 3

/* extensions V001-01 */
EXPLAIN SELECT * FROM (VALUES 1, 2, 3 FETCH FIRST 2 ROWS ONLY) AS t (x);
-- STEP: 1 DESCRIPTION: VALUES (X INTEGER) = ROW(1), ROW(2), ROW(3)
-- STEP: 2 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as T
-- STEP: 4 DESCRIPTION: Calculate X from step 3
