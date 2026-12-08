/* setup */
CREATE TABLE t1 (x INT, y VARCHAR(10));
INSERT INTO t1 (x, y) VALUES (1, 'a'), (2, 'b'), (3, 'c');

/* define t3 */
CREATE TABLE t3 (x INT);
INSERT INTO t3 (x) VALUES (2), (NULL);

-- # ANY is shown as SOME, which is the same.
CREATE TABLE t2 (x INT);
/* include t3 */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 WHERE x > ALL (SELECT x FROM t2) AND x = ANY (SELECT x FROM t3);
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > ALL (SELECT X FROM T2) AND X = SOME (SELECT X FROM T3)
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
