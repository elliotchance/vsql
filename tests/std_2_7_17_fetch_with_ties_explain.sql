/* setup */
CREATE TABLE t1 (id INT, score INT, name VARCHAR(10));
INSERT INTO t1 VALUES (1, 90, 'a'), (2, 80, 'b'), (3, 80, 'c'), (4, 70, 'd'), (5, 80, 'e'), (6, NULL, 'f'), (7, NULL, 'g');

/* extensions V001-01 */
EXPLAIN SELECT id FROM t1 ORDER BY score DESC FETCH FIRST 2 ROWS WITH TIES;
EXPLAIN SELECT id FROM t1 ORDER BY score DESC FETCH FIRST 20 PERCENT ROWS WITH TIES;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by SCORE DESC
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 2 ROWS WITH TIES of step 2
-- STEP: 4 DESCRIPTION: Calculate ID from step 3
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by SCORE DESC
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 20 PERCENT ROWS WITH TIES of step 2
-- STEP: 4 DESCRIPTION: Calculate ID from step 3
