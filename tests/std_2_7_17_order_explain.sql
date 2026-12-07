/* setup */
CREATE TABLE foo (x FLOAT, y VARCHAR(32));
INSERT INTO foo (x, y) VALUES (1.234, 'hi');
INSERT INTO foo (x, y) VALUES (12.34, 'there');
INSERT INTO foo (x, y) VALUES (0.1234, 'hi');
INSERT INTO foo (x, y) VALUES (5.6, 'bar');

-- # ASC is the default direction, and DESC reverses it (10.10, General Rules,
-- # 1.c).
/* extensions V001-01 */
EXPLAIN SELECT * FROM foo ORDER BY x;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM foo ORDER BY x ASC;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM foo ORDER BY x DESC;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X DESC
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM foo ORDER BY y, x;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by Y ASC, X ASC
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

-- # A sort key can be an expression of the columns.
/* extensions V001-01 */
EXPLAIN SELECT * FROM foo ORDER BY ABS(10 - x);
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ABS(10 - X) ASC
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM foo
ORDER BY y, x
OFFSET 2 ROW;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by Y ASC, X ASC
-- STEP: 3 DESCRIPTION: Keep OFFSET 2 ROWS of step 2
-- STEP: 4 DESCRIPTION: Calculate X, Y from step 3

/* extensions V001-01 */
EXPLAIN SELECT * FROM foo
ORDER BY y, x
OFFSET 1 ROW
FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by Y ASC, X ASC
-- STEP: 3 DESCRIPTION: Keep OFFSET 1 ROWS FETCH FIRST 2 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate X, Y from step 3

-- # Sorting an empty table gives no rows.
/* extensions V001-01 */
CREATE TABLE bar (x FLOAT, y VARCHAR(32));
EXPLAIN SELECT * FROM bar ORDER BY x;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of BAR
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
