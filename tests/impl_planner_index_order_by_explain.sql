/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x VARCHAR(10), y INT);
INSERT INTO t (id, x, y) VALUES (1, 'b', 5), (2, 'a', NULL), (3, 'c', 1), (4, 'b', 2), (5, NULL, 3), (6, 'a b', 4), (7, 'b', NULL);

/* extensions V001-01 */
EXPLAIN SELECT * FROM t ORDER BY id;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1

/* extensions V001-01 */
EXPLAIN SELECT * FROM t ORDER BY id DESC;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID DESC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT * FROM t ORDER BY x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT * FROM t ORDER BY x DESC;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X DESC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x DESC);
EXPLAIN SELECT * FROM t ORDER BY x DESC;
EXPLAIN SELECT * FROM t ORDER BY x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

/* extensions V001-01 V002-01 */
CREATE INDEX t_xy ON t (x, y);
EXPLAIN SELECT * FROM t ORDER BY x, y;
EXPLAIN SELECT * FROM t ORDER BY x;
EXPLAIN SELECT * FROM t ORDER BY y;
EXPLAIN SELECT * FROM t ORDER BY y, x;
EXPLAIN SELECT * FROM t ORDER BY x, y DESC;
EXPLAIN SELECT * FROM t ORDER BY x, id;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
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
EXPLAIN SELECT * FROM t ORDER BY x, y DESC;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC, Y DESC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

/* extensions V001-01 V002-01 */
CREATE INDEX t_xy ON t (x, y);
EXPLAIN SELECT * FROM t WHERE x = 'b' ORDER BY y;
EXPLAIN SELECT * FROM t WHERE x = 'b' ORDER BY x DESC, y;
EXPLAIN SELECT * FROM t WHERE x = 'b' ORDER BY y DESC;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X = 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b'
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X = 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b'
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X = 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b'
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by Y DESC
-- STEP: 4 DESCRIPTION: Calculate ID, X, Y from step 3

/* extensions V001-01 V002-01 */
CREATE INDEX t_xy ON t (x, y);
EXPLAIN SELECT * FROM t WHERE x > 'a' ORDER BY x;
EXPLAIN SELECT * FROM t WHERE x > 'a' ORDER BY y;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X > 'a'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 'a'
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X > 'a'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 'a'
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by Y ASC
-- STEP: 4 DESCRIPTION: Calculate ID, X, Y from step 3

/* extensions V001-01 */
CREATE TABLE u (a INT, b INT, c INT, PRIMARY KEY (a, b));
INSERT INTO u (a, b, c) VALUES (2, 1, 1), (1, 2, 2), (1, 1, 3), (2, 2, 4);
EXPLAIN SELECT * FROM u WHERE a = 1 ORDER BY b;
EXPLAIN SELECT * FROM u ORDER BY a, b;
EXPLAIN SELECT * FROM u WHERE b = 1 ORDER BY a;
EXPLAIN SELECT * FROM u ORDER BY b;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- STEP: 1 DESCRIPTION: Read U by its primary key where A = 1
-- STEP: 2 DESCRIPTION: Calculate A, B, C from step 1
-- STEP: 1 DESCRIPTION: Read all of U
-- STEP: 2 DESCRIPTION: Calculate A, B, C from step 1
-- STEP: 1 DESCRIPTION: Read all of U
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 1
-- STEP: 3 DESCRIPTION: Calculate A, B, C from step 2
-- STEP: 1 DESCRIPTION: Read all of U
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by B ASC
-- STEP: 3 DESCRIPTION: Calculate A, B, C from step 2

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT * FROM t WHERE id > 2 ORDER BY x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 2
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by X ASC
-- STEP: 4 DESCRIPTION: Calculate ID, X, Y from step 3

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT x AS y FROM t ORDER BY y;
EXPLAIN SELECT y AS x FROM t ORDER BY x;
EXPLAIN SELECT x || '' AS x FROM t ORDER BY x;
EXPLAIN SELECT * FROM t ORDER BY x || '';
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Calculate Y from step 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Calculate X from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC
-- STEP: 3 DESCRIPTION: Calculate X from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X || '' ASC
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT DISTINCT x FROM t ORDER BY x;
EXPLAIN SELECT * FROM t ORDER BY x FETCH FIRST 2 ROWS ONLY;
EXPLAIN SELECT x FROM t GROUP BY x ORDER BY x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Remove the duplicate rows of step 1
-- STEP: 3 DESCRIPTION: Calculate X from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_X
-- STEP: 2 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 1
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by X ASC
-- STEP: 4 DESCRIPTION: Calculate X from step 3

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
