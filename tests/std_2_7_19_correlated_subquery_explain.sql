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
