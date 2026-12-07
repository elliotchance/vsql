-- # A row is shown with ROW.
/* extensions V001-01 */
CREATE TABLE foo (x INT);
EXPLAIN SELECT * FROM foo WHERE (x, x + 1) IS NOT NULL;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ROW(X, X + 1) IS NOT NULL
-- STEP: 3 DESCRIPTION: Calculate X from step 2
