-- # Rows of the same degree are compared field by field (ISO/IEC 9075-2:2023,
-- # 8.2, <comparison predicate>, General Rules, 1.b.i).
/* define t */
CREATE TABLE t (x INT PRIMARY KEY, y INT);
INSERT INTO t (x, y) VALUES (1, 1), (1 + 1, 2), (3, NULL);

/* include t */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE (x, y) <= ROW(2, 2);
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ROW(X, Y) <= ROW(2, 2)
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
