/* setup */
CREATE TABLE t (a INT, b INT);
INSERT INTO t (a, b) VALUES (1, 1), (1, 2), (2, NULL), (3, 3), (3, 3);

-- # A match predicate can be the operand of a simple CASE, and is shown in
-- # EXPLAIN.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE (a, b) MATCH UNIQUE FULL (SELECT a, b FROM t);
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ROW(A, B) MATCH UNIQUE FULL (SELECT A, B FROM T)
-- STEP: 3 DESCRIPTION: Calculate A, B from step 2
