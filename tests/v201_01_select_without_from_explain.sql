-- # EXPLAIN shows the one row as SINGLE ROW.
/* extensions V001-01 V201-01 */
EXPLAIN SELECT 1;
-- STEP: 1 DESCRIPTION: Make one row without columns
-- STEP: 2 DESCRIPTION: Calculate COL1 from step 1

/* extensions V001-01 V201-01 */
EXPLAIN SELECT COUNT(*) AS c;
-- STEP: 1 DESCRIPTION: Make one row without columns
-- STEP: 2 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate C from step 2

/* extensions V001-01 V202-01 V201-01 */
EXPLAIN SELECT 1 AS a ORDER BY 1 + 1 FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Make one row without columns
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by 1 + 1 ASC
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate A from step 3
