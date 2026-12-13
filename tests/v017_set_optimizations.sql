-- # SET OPTIMIZATIONS is a vsql extension (V017-01). It turns query
-- # optimizations off (DISABLE) and on again (ENABLE) for the connection.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);
CREATE VIEW v AS SELECT id, x / 0 AS z FROM t;

/* extensions V017-01 */
/* flags */
SET OPTIMIZATIONS DISABLE 'Q301-01';
-- #flags V017-01
-- msg: SET OPTIMIZATIONS 1

-- # A code, a group or an area is each code in it. ENABLE turns them on again.
/* extensions V017-01 */
SET OPTIMIZATIONS DISABLE 'Q3';
SET OPTIMIZATIONS ENABLE 'Q302, Q303-01';
SELECT code, is_enabled FROM vsql.optimizations WHERE code LIKE 'Q3%';
-- msg: SET OPTIMIZATIONS 1
-- msg: SET OPTIMIZATIONS 1
-- CODE: Q301 IS_ENABLED: NULL
-- CODE: Q301-01 IS_ENABLED: NO
-- CODE: Q302 IS_ENABLED: NULL
-- CODE: Q302-01 IS_ENABLED: YES
-- CODE: Q302-02 IS_ENABLED: YES
-- CODE: Q303 IS_ENABLED: NULL
-- CODE: Q303-01 IS_ENABLED: YES
-- CODE: Q304 IS_ENABLED: NULL
-- CODE: Q304-01 IS_ENABLED: NO
-- CODE: Q305 IS_ENABLED: NULL
-- CODE: Q305-01 IS_ENABLED: NO
-- CODE: Q305-02 IS_ENABLED: NO
-- CODE: Q306 IS_ENABLED: NULL
-- CODE: Q306-01 IS_ENABLED: NO

-- # The case of the letters and the spaces do not matter, and an empty code is
-- # nothing.
/* extensions V017-01 */
SET OPTIMIZATIONS DISABLE ' q101-01 ,, Q2 ';
SELECT code FROM vsql.optimizations WHERE is_enabled = 'NO';
-- msg: SET OPTIMIZATIONS 1
-- CODE: Q101-01
-- CODE: Q201-01
-- CODE: Q202-01
-- CODE: Q203-01
-- CODE: Q204-01

-- # ALL is each code, as a key word or in the string.
/* extensions V017-01 */
SET OPTIMIZATIONS DISABLE ALL;
SELECT COUNT(*) FROM vsql.optimizations WHERE is_enabled = 'YES';
SET OPTIMIZATIONS ENABLE 'all';
SELECT COUNT(*) FROM vsql.optimizations WHERE is_enabled = 'NO';
-- msg: SET OPTIMIZATIONS 1
-- COL1: 0
-- msg: SET OPTIMIZATIONS 1
-- COL1: 0

-- # The value can be a parameter.
/* extensions V017-01 */
/* params 'Q401' */
SET OPTIMIZATIONS DISABLE ?;
SELECT code FROM vsql.optimizations WHERE is_enabled = 'NO';
-- #params SET OPTIMIZATIONS DISABLE 'Q401'
-- msg: SET OPTIMIZATIONS 1
-- CODE: Q401-01
-- CODE: Q401-02

-- # A code that isn't known is an error, and nothing changes.
/* extensions V017-01 */
SET OPTIMIZATIONS DISABLE 'Q301-01, Q999-01';
SET OPTIMIZATIONS DISABLE 'hash join';
SET OPTIMIZATIONS DISABLE 'Q';
SELECT COUNT(*) FROM vsql.optimizations WHERE is_enabled = 'NO';
-- error 22023: invalid parameter value: unknown query optimization: Q999-01
-- error 22023: invalid parameter value: unknown query optimization: hash join
-- error 22023: invalid parameter value: unknown query optimization: Q
-- COL1: 0

/* extensions V017-01 */
/* params NULL VARCHAR */
SET OPTIMIZATIONS DISABLE ?;
-- #params SET OPTIMIZATIONS DISABLE CAST(NULL AS CHARACTER VARYING)
-- error 22004: null value not allowed: SET OPTIMIZATIONS cannot be NULL

/* extensions V017-01 */
SET OPTIMIZATIONS DISABLE NULL;
SET OPTIMIZATIONS DISABLE 301;
SET OPTIMIZATIONS 'Q301-01';
SET OPTIMIZATIONS;
-- error 42601: syntax error: unexpected NULL at line 1, column 27 near "SET OPTIMIZATIONS DISABLE NULL"
-- error 42804: data type mismatch for SET OPTIMIZATIONS: expected character string but got INTEGER
-- error 42601: syntax error: SET OPTIMIZATIONS must be followed by ENABLE or DISABLE
-- error 42601: syntax error: SET OPTIMIZATIONS must be followed by ENABLE or DISABLE

-- # It's not part of the transaction, so ROLLBACK doesn't undo it.
/* extensions V017-01 */
START TRANSACTION;
SET OPTIMIZATIONS DISABLE 'Q401';
ROLLBACK;
SELECT code FROM vsql.optimizations WHERE is_enabled = 'NO';
-- msg: START TRANSACTION
-- msg: SET OPTIMIZATIONS 1
-- msg: ROLLBACK
-- CODE: Q401-01
-- CODE: Q401-02

-- # A query that ran before is planned again with the optimizations that are
-- # on now, so it doesn't use a plan that vsql kept.
/* extensions V017-01 */
SELECT x FROM t WHERE id = 2;
SELECT x FROM t WHERE id = 2;
SELECT step, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201';
SELECT x FROM t WHERE id = 2;
SELECT step, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q501';
SELECT x FROM t WHERE id = 2;
SELECT x FROM t WHERE id = 2;
SELECT step, optimizations FROM vsql.last_explain;
-- X: 20
-- X: 20
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01, Q501-01
-- STEP: 2 OPTIMIZATIONS: Q501-01
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- STEP: 1 OPTIMIZATIONS: NULL
-- STEP: 2 OPTIMIZATIONS: NULL
-- STEP: 3 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- X: 20
-- STEP: 1 OPTIMIZATIONS: NULL
-- STEP: 2 OPTIMIZATIONS: NULL
-- STEP: 3 OPTIMIZATIONS: NULL

-- # Without the optimizations, the plans are the plans that vsql makes when it
-- # can't use them, and the results are the same.
/* extensions V001-01 V002-01 V017-01 */
SET OPTIMIZATIONS DISABLE ALL;
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT id FROM t WHERE x = 10 + 10;
EXPLAIN SELECT id FROM v;
EXPLAIN SELECT id FROM t WHERE x > (SELECT MIN(t_id) FROM u);
EXPLAIN SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id = t.id);
EXPLAIN SELECT x FROM t WHERE id >= 2 AND id <= 3;
EXPLAIN SELECT id FROM t WHERE x = 20;
EXPLAIN SELECT id FROM t WHERE y <> 'a' FETCH FIRST 2 ROWS ONLY;
EXPLAIN SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x;
EXPLAIN SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id;
EXPLAIN SELECT u.id, t.id FROM u JOIN t ON t.x = u.t_id;
EXPLAIN SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.y = 'a';
EXPLAIN SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x FETCH FIRST 1 ROW ONLY;
EXPLAIN SELECT id FROM t ORDER BY id;
EXPLAIN SET OPTIMIZATIONS DISABLE ALL;
-- msg: SET OPTIMIZATIONS 1
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 + 10
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate ID, Z from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V
-- STEP: 4 DESCRIPTION: Calculate ID from step 3
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT MIN(T_ID) FROM U)
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID)
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID >= 2 AND ID <= 3
-- STEP: 3 DESCRIPTION: Calculate X from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y <> 'a'
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate ID from step 3
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Read all of U
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on U.T_ID = T.X
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3
-- STEP: 1 DESCRIPTION: Read all of U
-- STEP: 2 DESCRIPTION: Read all of T
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on T.ID = U.T_ID
-- STEP: 4 DESCRIPTION: Calculate ID, Y from step 3
-- STEP: 1 DESCRIPTION: Read all of U
-- STEP: 2 DESCRIPTION: Read all of T
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on T.X = U.T_ID
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Read all of U
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on U.T_ID = T.ID
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where T.Y = 'a'
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Read all of U
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on U.T_ID = T.X
-- STEP: 4 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 3
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID ASC
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- error 42601: syntax error: Cannot EXPLAIN SET OPTIMIZATIONS

/* extensions V017-01 */
SET OPTIMIZATIONS DISABLE ALL;
SELECT id FROM t WHERE x = 10 + 10;
SELECT id FROM t WHERE x > (SELECT MIN(t_id) FROM u);
SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id = t.id);
SELECT x FROM t WHERE id >= 2 AND id <= 3;
SELECT id FROM t WHERE y <> 'a' FETCH FIRST 1 ROW ONLY;
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id;
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.y = 'a';
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id FETCH FIRST 1 ROW ONLY;
SELECT id FROM t ORDER BY id DESC;
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 1
-- ID: 3
-- X: 20
-- X: 30
-- ID: 2
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 3 Y: c
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 1 ID: 1
-- ID: 3
-- ID: 2
-- ID: 1

-- # Q102-01 doesn't calculate Z, which divides by zero. Without it, Z is
-- # calculated.
/* extensions V017-01 */
SELECT id FROM v;
SET OPTIMIZATIONS DISABLE 'Q102-01';
SELECT id FROM v;
-- ID: 1
-- ID: 2
-- ID: 3
-- msg: SET OPTIMIZATIONS 1
-- error 22012: division by zero

-- # Each kind of constant expression has its own code. Without Q101-06, the
-- # CAST is calculated for each row, but 1 + 2 in it is still calculated one
-- # time (Q101-01).
/* extensions V017-01 */
SET OPTIMIZATIONS DISABLE 'Q101-06';
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = CAST(1 + 2 AS BIGINT)');
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = 1 + 2');
-- msg: SET OPTIMIZATIONS 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = CAST(3 AS BIGINT) OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 3 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Without Q401-02, an index isn't read for its order, so the rows are
-- # sorted. The PRIMARY KEY order (Q401-01) is still used.
/* extensions V017-01 V002-01 */
CREATE INDEX t_x ON t (x);
SET OPTIMIZATIONS DISABLE 'Q401-02';
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY x');
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x > 10 ORDER BY x');
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY id');
-- msg: CREATE INDEX 1
-- msg: SET OPTIMIZATIONS 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- STEP: 1 DESCRIPTION: Read T by index T_X where X > 10 OPTIMIZATIONS: Q202-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 10 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by X ASC OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q401-01
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL

-- # Without Q401-01, the PRIMARY KEY order isn't used, so the rows are sorted.
-- # An index that has the order (Q401-02) is still used.
/* extensions V017-01 V002-01 */
CREATE INDEX t_x ON t (x);
SET OPTIMIZATIONS DISABLE 'Q401-01';
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY id');
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE id > 1 ORDER BY id');
SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY x');
-- msg: CREATE INDEX 1
-- msg: SET OPTIMIZATIONS 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID ASC OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 1 OPTIMIZATIONS: Q201-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by ID ASC OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL
-- STEP: 1 DESCRIPTION: Read T by index T_X OPTIMIZATIONS: Q401-02
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL
