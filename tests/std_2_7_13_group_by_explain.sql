/* setup */
CREATE TABLE foo (x FLOAT, y VARCHAR(32));
INSERT INTO foo (x, y) VALUES (1.234, 'hello');
INSERT INTO foo (x, y) VALUES (12.34, 'hello');
INSERT INTO foo (x, y) VALUES (1.234, 'world');
INSERT INTO foo (x, y) VALUES (5.6, 'world');
INSERT INTO foo (x, y) VALUES (5.6, 'world');

-- # Each distinct value of the grouping column is one group
-- # (General Rules, 2.b). vsql sorts the rows to make the groups, so they come
-- # out in order.
/* extensions V001-01 */
EXPLAIN SELECT x FROM foo GROUP BY x;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X
-- STEP: 3 DESCRIPTION: Calculate X from step 2

/* extensions V001-01 */
EXPLAIN SELECT x, count(*) FROM foo GROUP BY x;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X, COUNT(*)
-- STEP: 3 DESCRIPTION: Calculate X, COL2 from step 2

/* extensions V001-01 */
EXPLAIN SELECT count(*), x FROM foo GROUP BY x;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X, COUNT(*)
-- STEP: 3 DESCRIPTION: Calculate COL1, X from step 2

-- # With two grouping columns, each distinct pair is a group. The groups are
-- # sorted in the order of the GROUP BY, not of the select list.
/* extensions V001-01 */
EXPLAIN SELECT x, y FROM foo GROUP BY x, y;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X, Y with a hash table, then sort the groups: X, Y
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

/* extensions V001-01 */
EXPLAIN SELECT y, x FROM foo GROUP BY x, y;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X, Y with a hash table, then sort the groups: X, Y
-- STEP: 3 DESCRIPTION: Calculate Y, X from step 2

/* extensions V001-01 */
EXPLAIN SELECT x, y FROM foo GROUP BY y, x;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by Y, X with a hash table, then sort the groups: Y, X
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

-- # An expression can use a grouping column, since it has one value in each
-- # group (General Rules, 3.a).
/* extensions V001-01 */
EXPLAIN SELECT x + 1.0, x FROM foo GROUP BY x;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X
-- STEP: 3 DESCRIPTION: Calculate COL1, X from step 2

-- # Each aggregate is computed over the rows of each group.
/* extensions V001-01 */
EXPLAIN SELECT x, count(x) FROM foo GROUP BY x;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X, COUNT(X)
-- STEP: 3 DESCRIPTION: Calculate X, COL2 from step 2

/* extensions V001-01 */
EXPLAIN SELECT y, min(x) FROM foo GROUP BY y;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by Y with a hash table, then sort the groups: Y, MIN(X)
-- STEP: 3 DESCRIPTION: Calculate Y, COL2 from step 2

/* extensions V001-01 */
EXPLAIN SELECT y, max(x) AS largest FROM foo GROUP BY y;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by Y with a hash table, then sort the groups: Y, MAX(X)
-- STEP: 3 DESCRIPTION: Calculate Y, LARGEST from step 2

-- # WHERE removes rows before they're grouped (General Rules, 1).
/* extensions V001-01 */
EXPLAIN SELECT y, avg(x) FROM foo WHERE y = 'hello' GROUP BY y;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'hello'
-- STEP: 3 DESCRIPTION: Group the rows of step 2 by Y with a hash table, then sort the groups: Y, AVG(X)
-- STEP: 4 DESCRIPTION: Calculate Y, COL2 from step 3

-- # OFFSET and FETCH apply to the groups. An ORDER BY sorts the groups again
-- # after they're made.
/* extensions V001-01 */
EXPLAIN SELECT x FROM foo GROUP BY x FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate X from step 3

/* extensions V001-01 */
EXPLAIN SELECT x FROM foo GROUP BY x 
OFFSET 1 ROW
FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X
-- STEP: 3 DESCRIPTION: Keep OFFSET 1 ROWS FETCH FIRST 2 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate X from step 3

/* extensions V001-01 */
EXPLAIN SELECT x FROM foo GROUP BY x ORDER BY x DESC FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by X DESC
-- STEP: 4 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 3
-- STEP: 5 DESCRIPTION: Calculate X from step 4

/* extensions V001-01 */
EXPLAIN SELECT x FROM foo
GROUP BY x
ORDER BY x DESC
OFFSET 1 ROW
FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by X DESC
-- STEP: 4 DESCRIPTION: Keep OFFSET 1 ROWS FETCH FIRST 2 ROWS ONLY of step 3
-- STEP: 5 DESCRIPTION: Calculate X from step 4

-- # Aggregates can be used in expressions, but one can't be inside another
-- # (6.9, Syntax Rules, 1).
/* extensions V001-01 */
EXPLAIN SELECT y, min(x) * avg(x) FROM foo GROUP BY y;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by Y with a hash table, then sort the groups: Y, MIN(X) * AVG(X)
-- STEP: 3 DESCRIPTION: Calculate Y, COL2 from step 2
