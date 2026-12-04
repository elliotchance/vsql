-- # Rows that are read in the order of the PRIMARY KEY or an index don't need to
-- # be sorted for an ORDER BY. A NULL is first in an ASC index and last in a DESC
-- # one, the same as an ORDER BY. EXPLAIN has no ORDER BY when there's no sort.

/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x VARCHAR(10), y INT);
INSERT INTO t (id, x, y) VALUES (1, 'b', 5), (2, 'a', NULL), (3, 'c', 1), (4, 'b', 2), (5, NULL, 3), (6, 'a b', 4), (7, 'b', NULL);

-- # The table is read in the order of the PRIMARY KEY.

/* extensions V001-01 */
EXPLAIN SELECT * FROM t ORDER BY id;
SELECT id FROM t ORDER BY t.id;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4
-- ID: 5
-- ID: 6
-- ID: 7

/* extensions V001-01 */
EXPLAIN SELECT * FROM t ORDER BY id DESC;
SELECT id FROM t ORDER BY id DESC;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID DESC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- ID: 7
-- ID: 6
-- ID: 5
-- ID: 4
-- ID: 3
-- ID: 2
-- ID: 1

-- # An index is used for its order, even without a WHERE clause.

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT * FROM t ORDER BY x;
SELECT id, x FROM t ORDER BY x;
SELECT id, x FROM t ORDER BY x ASC;
SELECT id, x FROM t ORDER BY public.t.x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
-- ID: 5 X: NULL
-- ID: 2 X: a
-- ID: 6 X: a b
-- ID: 1 X: b
-- ID: 4 X: b
-- ID: 7 X: b
-- ID: 3 X: c
-- ID: 5 X: NULL
-- ID: 2 X: a
-- ID: 6 X: a b
-- ID: 1 X: b
-- ID: 4 X: b
-- ID: 7 X: b
-- ID: 3 X: c
-- ID: 5 X: NULL
-- ID: 2 X: a
-- ID: 6 X: a b
-- ID: 1 X: b
-- ID: 4 X: b
-- ID: 7 X: b
-- ID: 3 X: c

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT * FROM t ORDER BY x DESC;
SELECT id, x FROM t ORDER BY x DESC;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X DESC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- ID: 3 X: c
-- ID: 1 X: b
-- ID: 4 X: b
-- ID: 7 X: b
-- ID: 6 X: a b
-- ID: 2 X: a
-- ID: 5 X: NULL

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x DESC);
EXPLAIN SELECT * FROM t ORDER BY x DESC;
SELECT id, x FROM t ORDER BY x DESC;
EXPLAIN SELECT * FROM t ORDER BY x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
-- ID: 3 X: c
-- ID: 1 X: b
-- ID: 4 X: b
-- ID: 7 X: b
-- ID: 6 X: a b
-- ID: 2 X: a
-- ID: 5 X: NULL
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

-- # The sort keys must be the leading columns of the index, in the same order
-- # and direction.

/* extensions V001-01 V002-01 */
CREATE INDEX t_xy ON t (x, y);
EXPLAIN SELECT * FROM t ORDER BY x, y;
SELECT id, x, y FROM t ORDER BY x, y;
EXPLAIN SELECT * FROM t ORDER BY x;
EXPLAIN SELECT * FROM t ORDER BY y;
EXPLAIN SELECT * FROM t ORDER BY y, x;
EXPLAIN SELECT * FROM t ORDER BY x, y DESC;
EXPLAIN SELECT * FROM t ORDER BY x, id;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
-- ID: 5 X: NULL Y: 3
-- ID: 2 X: a Y: NULL
-- ID: 6 X: a b Y: 4
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- ID: 3 X: c Y: 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by Y ASC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by Y ASC, X ASC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC, Y DESC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC, ID ASC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

/* extensions V001-01 V002-01 */
CREATE INDEX t_xy ON t (x DESC, y);
EXPLAIN SELECT * FROM t ORDER BY x DESC, y;
SELECT id, x, y FROM t ORDER BY x DESC, y;
EXPLAIN SELECT * FROM t ORDER BY x, y DESC;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
-- ID: 3 X: c Y: 1
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- ID: 6 X: a b Y: 4
-- ID: 2 X: a Y: NULL
-- ID: 5 X: NULL Y: 3
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC, Y DESC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

-- # A column of the index that's compared with = has the same value in every
-- # row, so it doesn't change the order.

/* extensions V001-01 V002-01 */
CREATE INDEX t_xy ON t (x, y);
EXPLAIN SELECT * FROM t WHERE x = 'b' ORDER BY y;
SELECT id, x, y FROM t WHERE x = 'b' ORDER BY y;
EXPLAIN SELECT * FROM t WHERE x = 'b' ORDER BY x DESC, y;
SELECT id, x, y FROM t WHERE x = 'b' ORDER BY x DESC, y;
EXPLAIN SELECT * FROM t WHERE x = 'b' ORDER BY y DESC;
SELECT id, x, y FROM t WHERE x = 'b' ORDER BY y DESC;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X = 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b'
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X = 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b'
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X = 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b'
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by Y DESC
-- STEP: 4 DESCRIPTION: Calculate ID, X, Y from step 3
-- ID: 1 X: b Y: 5
-- ID: 4 X: b Y: 2
-- ID: 7 X: b Y: NULL

/* extensions V001-01 V002-01 */
CREATE INDEX t_xy ON t (x, y);
EXPLAIN SELECT * FROM t WHERE x > 'a' ORDER BY x;
SELECT id, x, y FROM t WHERE x > 'a' ORDER BY x;
EXPLAIN SELECT * FROM t WHERE x > 'a' ORDER BY y;
SELECT id, x, y FROM t WHERE x > 'a' ORDER BY y;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X > 'a'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 'a'
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- ID: 6 X: a b Y: 4
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- ID: 3 X: c Y: 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X > 'a'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 'a'
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by Y ASC
-- STEP: 4 DESCRIPTION: Calculate ID, X, Y from step 3
-- ID: 7 X: b Y: NULL
-- ID: 3 X: c Y: 1
-- ID: 4 X: b Y: 2
-- ID: 6 X: a b Y: 4
-- ID: 1 X: b Y: 5

/* extensions V001-01 */
CREATE TABLE u (a INT, b INT, c INT, PRIMARY KEY (a, b));
INSERT INTO u (a, b, c) VALUES (2, 1, 1), (1, 2, 2), (1, 1, 3), (2, 2, 4);
EXPLAIN SELECT * FROM u WHERE a = 1 ORDER BY b;
SELECT * FROM u WHERE a = 1 ORDER BY b;
EXPLAIN SELECT * FROM u ORDER BY a, b;
SELECT * FROM u ORDER BY a, b;
EXPLAIN SELECT * FROM u WHERE b = 1 ORDER BY a;
EXPLAIN SELECT * FROM u ORDER BY b;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- STEP: 1 DESCRIPTION: Read U by its primary key where A = 1
-- STEP: 2 DESCRIPTION: Calculate A, B, C from step 1
-- A: 1 B: 1 C: 3
-- A: 1 B: 2 C: 2
-- STEP: 1 DESCRIPTION: Read all of U
-- STEP: 2 DESCRIPTION: Calculate A, B, C from step 1
-- A: 1 B: 1 C: 3
-- A: 1 B: 2 C: 2
-- A: 2 B: 1 C: 1
-- A: 2 B: 2 C: 4
-- STEP: 1 DESCRIPTION: Read all of U
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 1
-- STEP: 3 DESCRIPTION: Calculate A, B, C from step 2
-- STEP: 1 DESCRIPTION: Read all of U
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by B ASC
-- STEP: 3 DESCRIPTION: Calculate A, B, C from step 2

-- # The key that the WHERE clause uses decides the order. It isn't replaced by
-- # an index that has the order.

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT * FROM t WHERE id > 2 ORDER BY x;
SELECT id, x FROM t WHERE id > 2 ORDER BY x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 2
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by X ASC
-- STEP: 4 DESCRIPTION: Calculate ID, X, Y from step 3
-- ID: 5 X: NULL
-- ID: 6 X: a b
-- ID: 4 X: b
-- ID: 7 X: b
-- ID: 3 X: c

-- # A name of the select list is its expression.

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT x AS y FROM t ORDER BY y;
SELECT x AS y FROM t ORDER BY y;
EXPLAIN SELECT y AS x FROM t ORDER BY x;
EXPLAIN SELECT x || '' AS x FROM t ORDER BY x;
EXPLAIN SELECT * FROM t ORDER BY x || '';
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Calculate Y from step 1
-- Y: NULL
-- Y: a
-- Y: a b
-- Y: b
-- Y: b
-- Y: b
-- Y: c
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Calculate X from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Calculate X from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X || '' ASC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

-- # DISTINCT and FETCH keep the order, the rows of a GROUP BY are groups.

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT DISTINCT x FROM t ORDER BY x;
SELECT DISTINCT x FROM t ORDER BY x;
EXPLAIN SELECT * FROM t ORDER BY x FETCH FIRST 2 ROWS ONLY;
SELECT id, x FROM t ORDER BY x OFFSET 1 ROW FETCH FIRST 2 ROWS ONLY;
EXPLAIN SELECT x FROM t GROUP BY x ORDER BY x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Remove the duplicate rows of step 1
-- STEP: 3 DESCRIPTION: Calculate X from step 2
-- X: NULL
-- X: a
-- X: a b
-- X: b
-- X: c
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 1
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- ID: 2 X: a
-- ID: 6 X: a b
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Group the rows of step 2 into X
-- STEP: 4 DESCRIPTION: Sort the rows of step 3 by X ASC
-- STEP: 5 DESCRIPTION: Calculate X from step 4

-- # Only the rows of one table, by its own name, are read in order.

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT * FROM t AS z ORDER BY z.x;
EXPLAIN SELECT * FROM (SELECT * FROM t) AS z ORDER BY x;
EXPLAIN SELECT * FROM t JOIN t AS z ON t.id = z.id ORDER BY t.x;
EXPLAIN SELECT x FROM t UNION SELECT x FROM t ORDER BY x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as Z
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by Z.X ASC
-- STEP: 4 DESCRIPTION: Calculate ID, X, Y from step 3
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as Z
-- STEP: 4 DESCRIPTION: Sort the rows of step 3 by X ASC
-- STEP: 5 DESCRIPTION: Calculate ID, X, Y from step 4
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Read T by its primary key where Z.ID = T.ID
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as Z
-- STEP: 4 DESCRIPTION: INNER join each row of step 1 to the rows of T found by its primary key where T.ID = Z.ID
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by T.X ASC
-- STEP: 6 DESCRIPTION: Calculate ID, X, Y, ID, X, Y from step 5
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate X from step 1
-- STEP: 3 DESCRIPTION: Read all of T
-- STEP: 4 DESCRIPTION: Calculate X from step 3
-- STEP: 5 DESCRIPTION: UNION DISTINCT of step 2 and step 4
-- STEP: 6 DESCRIPTION: Sort the rows of step 5 by X ASC

-- # A sort key that's a column of another table (an outer reference) is the
-- # same for every row.

CREATE TABLE u (a INT, b INT, c INT, PRIMARY KEY (a, b));
INSERT INTO u (a, b, c) VALUES (1, 2, 2), (1, 1, 3);
SELECT id, (SELECT c FROM u WHERE a = 1 ORDER BY t.y FETCH FIRST 1 ROW ONLY) AS c FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- ID: 1 C: 3
-- ID: 2 C: 3
-- ID: 3 C: 3
-- ID: 4 C: 3
-- ID: 5 C: 3
-- ID: 6 C: 3
-- ID: 7 C: 3
