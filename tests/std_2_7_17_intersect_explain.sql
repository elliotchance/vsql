/* setup */
CREATE TABLE t1 (x INT, y VARCHAR(10));
CREATE TABLE t2 (x BIGINT, z VARCHAR(20));
INSERT INTO t1 (x, y) VALUES (1, 'a'), (2, 'b'), (2, 'b'), (3, NULL), (3, NULL);
INSERT INTO t2 (x, z) VALUES (2, 'b'), (3, NULL), (4, 'd');

-- # EXPLAIN shows each side as a numbered subplan. INTERSECT binds tighter, so
-- # it's nested under the UNION.
/* extensions V001-01 */
EXPLAIN SELECT x FROM t1 INTERSECT ALL SELECT x FROM t2 ORDER BY x;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate X from step 1
-- STEP: 3 DESCRIPTION: Read all of T2
-- STEP: 4 DESCRIPTION: Calculate X from step 3
-- STEP: 5 DESCRIPTION: INTERSECT ALL of step 2 and step 4
-- STEP: 6 DESCRIPTION: Sort the rows of step 5 by X ASC

/* extensions V001-01 */
EXPLAIN VALUES 1 UNION VALUES 2 INTERSECT VALUES 3;
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER) = ROW(1)
-- STEP: 2 DESCRIPTION: VALUES (COL1 INTEGER) = ROW(2)
-- STEP: 3 DESCRIPTION: VALUES (COL1 INTEGER) = ROW(3)
-- STEP: 4 DESCRIPTION: INTERSECT DISTINCT of step 2 and step 3
-- STEP: 5 DESCRIPTION: UNION DISTINCT of step 1 and step 4
