/* setup */
CREATE TABLE t1 (x INT, y VARCHAR(10));
INSERT INTO t1 (x, y) VALUES (1, 'a'), (2, 'b'), (3, 'c');

-- # EXPLAIN shows a subquery in the WHERE, and one in the select list is named
-- # by its position.
CREATE TABLE t2 (x INT);
/* extensions V001-01 */
EXPLAIN SELECT x, (SELECT MAX(x) FROM t2) FROM t1 WHERE y = (SELECT y FROM t1 WHERE x = 1);
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = (SELECT Y FROM T1 WHERE X = 1)
-- STEP: 3 DESCRIPTION: Calculate X, COL2 from step 2
