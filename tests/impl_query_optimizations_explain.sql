-- # Each query optimization has a code, which the OPTIMIZATIONS column of
-- # EXPLAIN() shows on the steps that it applies to (see
-- # docs/query-optimizations.rst). The EXPLAIN statement doesn't show it. Each
-- # test is the example of one code in the docs.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);
CREATE VIEW v AS SELECT id, x / 0 AS z FROM t;

-- # Q101-01: The constant expression 10 + 10 is calculated one time.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = 10 + 10');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-02: The constant character string 'a' || 'b' is calculated one time.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE y = ''a'' || ''b''');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'ab' OPTIMIZATIONS: Q101-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-03: The constant binary string X'01' || X'02' is calculated one time.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE HEX_TO_BINARY(y) = X''01'' || X''02''');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where HEX_TO_BINARY(Y) = X'0102' OPTIMIZATIONS: Q101-03
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-04: The constant date on the right is calculated one time. The left
-- # side uses X, so it isn't constant.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t
WHERE DATE ''2020-01-01'' + x * INTERVAL ''1'' DAY < DATE ''2020-01-01'' + INTERVAL ''1'' MONTH');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where DATE '2020-01-01' + X * INTERVAL '1' DAY(2) < DATE '2020-02-01' OPTIMIZATIONS: Q101-04
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-05: The constant condition 1 = 2 is calculated one time.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = 10 OR 1 = 2');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 OR FALSE OPTIMIZATIONS: Q101-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-06: The CAST is calculated one time.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = CAST(''20'' AS INT)');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-06
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-06: 1 + 2 is in a constant CAST, so the code is for the CAST.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = CAST(1 + 2 AS BIGINT)');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 3 OPTIMIZATIONS: Q101-06
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-01: ABS returns a number, so a function has the code of its value.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = ABS(-20)');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-07: The JSON value is parsed one time.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE JSON(y) = JSON(''[1, 2]'')');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where JSON(Y) = JSON('[1,2]') OPTIMIZATIONS: Q101-07
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-08: The call of the DETERMINISTIC function is calculated one time.
CREATE FUNCTION twice(n INT) RETURNS INT CONTAINS SQL DETERMINISTIC RETURN n * 2;
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = twice(5 + 5)');
-- msg: CREATE FUNCTION 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-08
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q102-01: The view doesn't calculate Z, so there's no division by zero.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM v');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: Q102-01
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL

-- # Q103-01: The subquery is evaluated one time.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x > (SELECT MIN(t_id) FROM u)');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT MIN(T_ID) FROM U) OPTIMIZATIONS: Q103-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-02: The rows of U are read one time, into a hash table.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id = t.id)');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID) OPTIMIZATIONS: Q103-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-03: The subquery is evaluated one time, into a hash table.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x IN (SELECT t_id * 10 FROM u)');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IN (SELECT T_ID * 10 FROM U) OPTIMIZATIONS: Q103-01, Q103-03
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-04: The primary key is read for each value of the subquery.
SELECT step, description, optimizations FROM EXPLAIN('SELECT x FROM t WHERE id IN (SELECT t_id FROM u)');
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-04, Q201-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-01, Q103-03
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL

-- # Q103-05: The subquery is evaluated one time for each value of T.X.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x > (SELECT COUNT(*) FROM u WHERE u.t_id = t.x)');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT COUNT(*) FROM U WHERE U.T_ID = T.X) OPTIMIZATIONS: Q103-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-06: The subquery finds the rows of M with the same T_ID in a hash
-- # table of the result of M.
SELECT step, description, optimizations FROM EXPLAIN('WITH m AS (SELECT id, t_id FROM u) SELECT id FROM m AS a WHERE (SELECT COUNT(*) FROM m AS b WHERE b.t_id = a.t_id) > 1');
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID, T_ID from step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as A OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where (SELECT COUNT(*) FROM (SELECT ID, T_ID FROM U) AS B WHERE B.T_ID = A.T_ID) > 1 OPTIMIZATIONS: Q103-05, Q103-06
-- STEP: 5 DESCRIPTION: Calculate ID from step 4 OPTIMIZATIONS: NULL

-- # Q104-01: TWICE is calculated one time for each value of X.
CREATE FUNCTION twice(n INT) RETURNS INT CONTAINS SQL DETERMINISTIC RETURN n * 2;
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE twice(x) = 20');
-- msg: CREATE FUNCTION 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where TWICE(X) = 20 OPTIMIZATIONS: Q104-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q104-02: HALF has no DETERMINISTIC, but its body is deterministic.
CREATE FUNCTION half(n INT) RETURNS INT CONTAINS SQL RETURN n / 2;
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE half(x) = 10');
-- msg: CREATE FUNCTION 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where HALF(X) = 10 OPTIMIZATIONS: Q104-01, Q104-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q201-01 and Q203-01: Only the row with ID 2 is read, and the condition
-- # isn't checked again.
SELECT step, description, optimizations FROM EXPLAIN('SELECT x FROM t WHERE id = 2');
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL

-- # Q203-01: ID >= 2 and ID < 3 are not checked again.
SELECT step, description, optimizations FROM EXPLAIN('SELECT x FROM t WHERE id >= 2 AND id < 3');
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 AND ID < 3 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL

-- # Q202-01: Only the rows of the index with X = 20 are read.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = 20');
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 20 OPTIMIZATIONS: Q202-01, Q203-01
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL

-- # Q202-02: After VACUUM ANALYZE, X > 5 has all of the rows of T, so reading
-- # all of T is less work than reading the index T_X.
/* extensions V002-01 V004-01 */
CREATE INDEX t_x ON t (x);
VACUUM ANALYZE;
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x > 5');
-- msg: CREATE INDEX 1
-- msg: VACUUM ANALYZE 10
-- STEP: 1 DESCRIPTION: Read all of T (estimated 3 rows, cost 12.6) OPTIMIZATIONS: Q202-02
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 5 (estimated 3 rows, cost 1.5) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 (estimated 3 rows, cost 1.5) OPTIMIZATIONS: NULL

-- # Q202-03: Each side of the OR reads the rows of its own index.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
CREATE INDEX t_y ON t (y);
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = 20 OR y = ''c''');
-- msg: CREATE INDEX 1
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 20, then by index T_Y where Y = 'c', without a row that was already read OPTIMIZATIONS: Q202-01, Q202-03
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OR Y = 'c' OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q204-01: The read of T stops when it has 2 rows.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE y <> ''a'' FETCH FIRST 2 ROWS ONLY');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q204-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y <> 'a' OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 2 OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL

-- # Q205-01: Only the entries of the index that start with 'b' are read.
/* extensions V002-01 */
CREATE INDEX t_y ON t (y);
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE y LIKE ''b%''');
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_Y where Y LIKE 'b%' OPTIMIZATIONS: Q202-01, Q205-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y LIKE 'b%' OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q205-02: Only the entries of the index that start with 'b' are read,
-- # also for STARTS_WITH.
/* extensions V002-01 */
CREATE INDEX t_y ON t (y);
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE STARTS_WITH(y, ''b'')');
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_Y where STARTS_WITH(Y, 'b') OPTIMIZATIONS: Q202-01, Q205-02
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where STARTS_WITH(Y, 'b') OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q301-01: Each row of T is compared only with the rows of U that have the
-- # same hash value of T_ID.
SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.X OPTIMIZATIONS: Q301-01
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL

-- # Q302-01: The row of T for each row of U is found by its PRIMARY KEY.
SELECT step, description, optimizations FROM EXPLAIN('SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id');
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q302-01
-- STEP: 4 DESCRIPTION: Calculate ID, Y from step 3 OPTIMIZATIONS: NULL

-- # Q302-02: The rows of T for each row of U are found by the index T_X.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT step, description, optimizations FROM EXPLAIN('SELECT u.id, t.id FROM u JOIN t ON t.x = u.t_id');
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read T by index T_X where T.X = U.T_ID OPTIMIZATIONS: Q202-01
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by index T_X where T.X = U.T_ID OPTIMIZATIONS: Q302-02
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3 OPTIMIZATIONS: NULL

-- # Q303-01: The rows of T with Y = 'a' are the only rows that are joined.
SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.y = ''a''');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where T.Y = 'a' OPTIMIZATIONS: Q303-01
-- STEP: 3 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Build a hash table of step 3 by U.T_ID OPTIMIZATIONS: Q301-01
-- STEP: 5 DESCRIPTION: INNER join step 2 to the hash table of step 4: U.T_ID = T.ID OPTIMIZATIONS: Q301-01
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where T.Y = 'a' OPTIMIZATIONS: NULL
-- STEP: 7 DESCRIPTION: Calculate ID, ID from step 6 OPTIMIZATIONS: NULL

-- # Q303-02: U.T_ID = T.ID is a condition of the comma join, so the join uses a
-- # hash table for it.
SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t, u WHERE u.t_id = t.id');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01, Q303-02
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where U.T_ID = T.ID OPTIMIZATIONS: NULL
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL

-- # Q304-01: The join stops when it has 1 row.
SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x FETCH FIRST 1 ROW ONLY');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.X OPTIMIZATIONS: Q301-01, Q304-01
-- STEP: 5 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 4 OPTIMIZATIONS: NULL
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL

-- # Q305-01: U has a key for the WHERE clause and T doesn't, so the join
-- # reads U first, and finds the row of T for each of its rows.
SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE u.id > 1');
-- STEP: 1 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01
-- STEP: 2 DESCRIPTION: Read U by its primary key where U.ID > 1 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 3 DESCRIPTION: INNER join each row of step 2 to the rows of T found by its primary key where U.T_ID = T.ID OPTIMIZATIONS: Q302-01, Q305-01
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where U.ID > 1 OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL

-- # Q305-02: After VACUUM ANALYZE, U has fewer estimated rows than T, so the
-- # join reads U first, and finds the row of T for each of its rows.
/* extensions V004-01 */
DELETE FROM u WHERE id > 1;
VACUUM ANALYZE;
SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id');
-- msg: DELETE 2
-- msg: VACUUM ANALYZE 7
-- STEP: 1 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID (estimated 1 row, cost 10.2) OPTIMIZATIONS: Q201-01
-- STEP: 2 DESCRIPTION: Read all of U (estimated 1 row, cost 7.9) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: INNER join each row of step 2 to the rows of T found by its primary key where U.T_ID = T.ID (estimated 1 row, cost 0.5) OPTIMIZATIONS: Q302-01, Q305-02
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3 (estimated 1 row, cost 0.8) OPTIMIZATIONS: NULL

-- # Q305-03: Only U has a key for the WHERE clause. vsql reads U first, then
-- # finds the rows of W and T by their PRIMARY KEYs.
CREATE TABLE w (id INT PRIMARY KEY);
SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id, w.id FROM w, t, u WHERE u.t_id = t.id AND w.id = u.id AND u.id > 1');
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read U by its primary key where U.ID > 1 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 DESCRIPTION: Read W by its primary key where W.ID = U.ID OPTIMIZATIONS: Q201-01
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of W found by its primary key where W.ID = U.ID OPTIMIZATIONS: Q302-01, Q303-02
-- STEP: 4 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01
-- STEP: 5 DESCRIPTION: INNER join each row of step 3 to the rows of T found by its primary key where U.T_ID = T.ID OPTIMIZATIONS: Q302-01, Q303-02, Q305-03
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where U.T_ID = T.ID AND W.ID = U.ID AND U.ID > 1 OPTIMIZATIONS: NULL
-- STEP: 7 DESCRIPTION: Calculate ID, ID, ID from step 6 OPTIMIZATIONS: NULL

-- # Q306-01: The join reads T in the order of Y, and finds the rows of U for
-- # each row of T, until it has 2 rows.
SELECT step, description, optimizations FROM EXPLAIN('SELECT u.id, t.y FROM u JOIN t ON t.id = u.id ORDER BY t.y, u.id FETCH FIRST 2 ROWS ONLY');
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = U.ID OPTIMIZATIONS: Q201-01
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by its primary key where T.ID = U.ID OPTIMIZATIONS: Q302-01, Q306-01
-- STEP: 4 DESCRIPTION: Sort the rows of step 3 by T.Y ASC, U.ID ASC OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 4 OPTIMIZATIONS: NULL
-- STEP: 6 DESCRIPTION: Calculate ID, Y from step 5 OPTIMIZATIONS: NULL

-- # Q401-01: The rows are read in the order of the PRIMARY KEY, so they're not
-- # sorted.
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY id');
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q401-01
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL

-- # Q401-02: The rows are read in the order of the index T_X, so they're not
-- # sorted.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY x');
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X OPTIMIZATIONS: Q401-02
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL

-- # Q402-01: MIN and MAX of the first column of the PRIMARY KEY read only its
-- # first and last rows.
SELECT step, description, optimizations FROM EXPLAIN('SELECT MIN(id), MAX(id) FROM t');
-- STEP: 1 DESCRIPTION: Read T by its primary key, only the first and last rows OPTIMIZATIONS: Q402-01
-- STEP: 2 DESCRIPTION: Calculate MIN(ID), MAX(ID) for all of the rows of step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2 from step 2 OPTIMIZATIONS: NULL

-- # Q402-02: MIN and MAX of the first column of an index read only its first
-- # and last entries that are not NULL.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT step, description, optimizations FROM EXPLAIN('SELECT MAX(x) FROM t');
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X, only the first and last rows OPTIMIZATIONS: Q402-02
-- STEP: 2 DESCRIPTION: Calculate MAX(X) for all of the rows of step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2 OPTIMIZATIONS: NULL

-- # Q403-01: COUNT(*) of a table counts its rows without reading them.
SELECT step, description, optimizations FROM EXPLAIN('SELECT COUNT(*) FROM t');
-- STEP: 1 DESCRIPTION: Count the rows of T OPTIMIZATIONS: Q403-01
-- STEP: 2 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2 OPTIMIZATIONS: NULL

-- # Q501-01: The query runs again with the plan that vsql kept.
SELECT x FROM t WHERE id = 2;
SELECT x FROM t WHERE id = 2;
SELECT step, operator, optimizations FROM vsql.last_explain;
-- X: 20
-- X: 20
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01, Q203-01, Q501-01
-- STEP: 2 OPERATOR: PROJECT OPTIMIZATIONS: Q501-01

-- # A test can check only that an optimization was applied, without the whole
-- # plan.
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x;
SELECT step, operator FROM vsql.last_explain WHERE optimizations LIKE '%Q301-01%';
-- STEP: 3 OPERATOR: HASH_BUILD
-- STEP: 4 OPERATOR: HASH_JOIN
