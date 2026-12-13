/* setup */
CREATE TABLE t (id INT PRIMARY KEY, name VARCHAR(10));
INSERT INTO t (id, name) VALUES (1, 'one');
INSERT INTO t (id, name) VALUES (2, 'two');
INSERT INTO t (id, name) VALUES (3, 'three');

/* define s */
CREATE TABLE s (code VARCHAR(10) PRIMARY KEY);
INSERT INTO s (code) VALUES ('a');

-- # A qualified column uses the primary key.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE t.id = 2;
-- STEP: 1 DESCRIPTION: Read T by its primary key where T.ID = 2
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

-- # The value can be on either side.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE 3 = id;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 3
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

-- # A correlation name uses the primary key.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t AS x WHERE x.id = 1;
-- STEP: 1 DESCRIPTION: Read T by its primary key where X.ID = 1
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as X
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t AS x (name, id) WHERE id = 'one';
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as X
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where ID = 'one'
-- STEP: 4 DESCRIPTION: Calculate NAME, ID from step 3

-- # The primary key is only used for a comparison or BETWEEN that's part of an
-- # AND (see impl_planner_primary_key_range.sql), or an OR of = on the key
-- # (see impl_planner_or_key_explain.sql). Other conditions read the whole
-- # table: IS TRUE, NOT and parentheses aren't a plain comparison of the
-- # column.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 1 OR id = 2;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 1 OR ID = 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 1 OR ID = 2
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 1 AND name = 'one';
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NAME = 'one'
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 1 IS TRUE;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 1 IS TRUE
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE NOT id = 1;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NOT ID = 1
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE (id = 1);
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where (ID = 1)
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id BETWEEN 1 AND 1;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 1 AND ID <= 1
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id > 1;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 1 + 0;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 1
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE name = '1';
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NAME = '1'
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* include s */
/* extensions V001-01 */
EXPLAIN SELECT * FROM s WHERE code = 'a';
-- STEP: 1 DESCRIPTION: Read S by its primary key where CODE = 'a'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where CODE = 'a'
-- STEP: 3 DESCRIPTION: Calculate CODE from step 2
