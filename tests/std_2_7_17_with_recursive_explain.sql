/* setup */
CREATE TABLE edges (a INTEGER, b INTEGER);
INSERT INTO edges (a, b) VALUES (1, 2), (2, 3), (3, 4), (4, 2), (5, 6);

-- # EXPLAIN shows the left side, then the right side, which reads the rows that
-- # were added last time (the working table).
/* extensions V001-01 */
EXPLAIN WITH RECURSIVE n (x) AS (VALUES 1 UNION ALL SELECT x + 1 FROM n WHERE x < 3) SELECT * FROM n;
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER) = ROW(1)
-- STEP: 2 DESCRIPTION: WORKING TABLE (X INTEGER)
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as N
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where X < 3
-- STEP: 5 DESCRIPTION: Calculate COL1 from step 4
-- STEP: 6 DESCRIPTION: RECURSIVE UNION ALL (X INTEGER) of steps 1, 5
-- STEP: 7 DESCRIPTION: Use the rows of step 6 as N
-- STEP: 8 DESCRIPTION: Calculate X from step 7
