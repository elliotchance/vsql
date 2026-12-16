-- # Rows that are read in the order of the PRIMARY KEY or an index don't need to
-- # be sorted for an ORDER BY. A NULL is first in an ASC index and last in a DESC
-- # one, the same as an ORDER BY. EXPLAIN has no ORDER BY when there's no sort.

/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x VARCHAR(10), y INT);
INSERT INTO t (id, x, y) VALUES (1, 'b', 5), (2, 'a', NULL), (3, 'c', 1), (4, 'b', 2), (5, NULL, 3), (6, 'a b', 4), (7, 'b', NULL);

-- # The table is read in the order of the PRIMARY KEY.

SELECT id FROM t ORDER BY t.id;
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4
-- ID: 5
-- ID: 6
-- ID: 7

SELECT id FROM t ORDER BY id DESC;
-- ID: 7
-- ID: 6
-- ID: 5
-- ID: 4
-- ID: 3
-- ID: 2
-- ID: 1

-- # An index is used for its order, even without a WHERE clause.

/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT id, x FROM t ORDER BY x;
SELECT id, x FROM t ORDER BY x ASC;
SELECT id, x FROM t ORDER BY public.t.x;
-- msg: CREATE INDEX 1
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

-- # An ASC index is read in reverse order for DESC. Then the rows with the same
-- # value are also in reverse order (the order of peers is
-- # implementation-dependent).

/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT id, x FROM t ORDER BY x DESC;
-- msg: CREATE INDEX 1
-- ID: 3 X: c
-- ID: 7 X: b
-- ID: 4 X: b
-- ID: 1 X: b
-- ID: 6 X: a b
-- ID: 2 X: a
-- ID: 5 X: NULL

/* extensions V002-01 */
CREATE INDEX t_x ON t (x DESC);
SELECT id, x FROM t ORDER BY x DESC;
-- msg: CREATE INDEX 1
-- ID: 3 X: c
-- ID: 1 X: b
-- ID: 4 X: b
-- ID: 7 X: b
-- ID: 6 X: a b
-- ID: 2 X: a
-- ID: 5 X: NULL

-- # The sort keys must be the leading columns of the index, in the same order
-- # and direction.

/* extensions V002-01 */
CREATE INDEX t_xy ON t (x, y);
SELECT id, x, y FROM t ORDER BY x, y;
-- msg: CREATE INDEX 1
-- ID: 5 X: NULL Y: 3
-- ID: 2 X: a Y: NULL
-- ID: 6 X: a b Y: 4
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- ID: 3 X: c Y: 1

/* extensions V002-01 */
CREATE INDEX t_xy ON t (x DESC, y);
SELECT id, x, y FROM t ORDER BY x DESC, y;
-- msg: CREATE INDEX 1
-- ID: 3 X: c Y: 1
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- ID: 6 X: a b Y: 4
-- ID: 2 X: a Y: NULL
-- ID: 5 X: NULL Y: 3

-- # A column of the index that's compared with = has the same value in every
-- # row, so it doesn't change the order.

/* extensions V002-01 */
CREATE INDEX t_xy ON t (x, y);
SELECT id, x, y FROM t WHERE x = 'b' ORDER BY y;
SELECT id, x, y FROM t WHERE x = 'b' ORDER BY x DESC, y;
SELECT id, x, y FROM t WHERE x = 'b' ORDER BY y DESC;
-- msg: CREATE INDEX 1
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- ID: 1 X: b Y: 5
-- ID: 4 X: b Y: 2
-- ID: 7 X: b Y: NULL

/* extensions V002-01 */
CREATE INDEX t_xy ON t (x, y);
SELECT id, x, y FROM t WHERE x > 'a' ORDER BY x;
SELECT id, x, y FROM t WHERE x > 'a' ORDER BY y;
-- msg: CREATE INDEX 1
-- ID: 6 X: a b Y: 4
-- ID: 7 X: b Y: NULL
-- ID: 4 X: b Y: 2
-- ID: 1 X: b Y: 5
-- ID: 3 X: c Y: 1
-- ID: 7 X: b Y: NULL
-- ID: 3 X: c Y: 1
-- ID: 4 X: b Y: 2
-- ID: 6 X: a b Y: 4
-- ID: 1 X: b Y: 5

CREATE TABLE u (a INT, b INT, c INT, PRIMARY KEY (a, b));
INSERT INTO u (a, b, c) VALUES (2, 1, 1), (1, 2, 2), (1, 1, 3), (2, 2, 4);
SELECT * FROM u WHERE a = 1 ORDER BY b;
SELECT * FROM u ORDER BY a, b;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- A: 1 B: 1 C: 3
-- A: 1 B: 2 C: 2
-- A: 1 B: 1 C: 3
-- A: 1 B: 2 C: 2
-- A: 2 B: 1 C: 1
-- A: 2 B: 2 C: 4

-- # The key that the WHERE clause uses decides the order. It isn't replaced by
-- # an index that has the order.

/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT id, x FROM t WHERE id > 2 ORDER BY x;
-- msg: CREATE INDEX 1
-- ID: 5 X: NULL
-- ID: 6 X: a b
-- ID: 4 X: b
-- ID: 7 X: b
-- ID: 3 X: c

-- # A name of the select list is its expression.

/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT x AS y FROM t ORDER BY y;
-- msg: CREATE INDEX 1
-- Y: NULL
-- Y: a
-- Y: a b
-- Y: b
-- Y: b
-- Y: b
-- Y: c

-- # DISTINCT and FETCH keep the order, the rows of a GROUP BY are groups.

/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT DISTINCT x FROM t ORDER BY x;
SELECT id, x FROM t ORDER BY x OFFSET 1 ROW FETCH FIRST 2 ROWS ONLY;
-- msg: CREATE INDEX 1
-- X: NULL
-- X: a
-- X: a b
-- X: b
-- X: c
-- ID: 2 X: a
-- ID: 6 X: a b

-- # Only the rows of one table, by its own name, are read in order.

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
