-- # The errors that stop vsql while it makes a plan, after it made a part of the
-- # plan. vsql then frees that part.
/* setup */
CREATE TABLE t (a INT, b INT);
INSERT INTO t VALUES (1, 2), (3, 4);
CREATE VIEW v AS SELECT a, b FROM t;

/* extensions V001-01 */
EXPLAIN SELECT * FROM missing;
-- error 42P01: no such table: ":memory:".PUBLIC.MISSING

SELECT * FROM v AS x (c);
-- error 42601: syntax error: ROW provides the wrong number of columns for the correlation

SELECT * FROM v WHERE missing = 1;
-- error 42703: no such column: ":memory:".PUBLIC.MISSING

WITH RECURSIVE r (n) AS (SELECT missing FROM t UNION SELECT n FROM r) SELECT * FROM r;
-- error 42703: no such column: ":memory:".PUBLIC.MISSING

WITH RECURSIVE r (n) AS (SELECT n FROM r UNION SELECT missing FROM t) SELECT * FROM r;
-- error 42703: no such column: ":memory:".PUBLIC.MISSING

WITH RECURSIVE r (n) AS (SELECT CAST('a' AS CLOB) FROM t UNION SELECT n FROM r) SELECT * FROM r;
-- error 42601: syntax error: column 1 of UNION cannot be a CHARACTER LARGE OBJECT

SELECT * FROM (SELECT t.*, a + 1 AS c FROM t ORDER BY a, b) AS x WHERE c = 2;
-- A: 1 B: 2 C: 2

/* extensions V001-01 */
EXPLAIN SELECT a
FROM t
WHERE a IN (SELECT t.a FROM t ORDER BY a, b FETCH FIRST ROW ONLY)
  AND EXISTS (SELECT t.*, 1 FROM t ORDER BY a, b);
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where A IN (SELECT T.A FROM T ORDER BY A ASC, B ASC FETCH FIRST 1 ROWS ONLY) AND EXISTS (SELECT T.*, 1 FROM T ORDER BY A ASC, B ASC)
-- STEP: 3 DESCRIPTION: Calculate A from step 2

/* extensions V001-01 V204-01 */
EXPLAIN SELECT a FROM t WHERE EXISTS (SELECT *, 1 FROM t ORDER BY a, b);
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT *, 1 FROM T ORDER BY A ASC, B ASC)
-- STEP: 3 DESCRIPTION: Calculate A from step 2
