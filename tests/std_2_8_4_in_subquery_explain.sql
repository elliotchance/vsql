/* setup */
CREATE TABLE t2 (x BIGINT);
INSERT INTO t2 (x) VALUES (2), (3), (4);

/* define t1 */
CREATE TABLE t1 (x INT, y VARCHAR(10));
INSERT INTO t1 (x, y) VALUES (1, 'a'), (2, 'b'), (3, 'c');

-- # IN and NOT IN, with a subquery or a list, are kept when they're shown.
/* include t1 */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 WHERE x NOT IN (SELECT x FROM t2 WHERE x > 1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X NOT IN (SELECT X FROM T2 WHERE X > 1)
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
