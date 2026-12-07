/* setup */
CREATE TABLE t (id INT PRIMARY KEY, name VARCHAR(10));
INSERT INTO t (id, name) VALUES (-2, 'minus two'), (1, 'one'), (2, 'two'), (3, 'three'), (5, 'five'), (6, 'six');

/* define c */
CREATE TABLE c (a INT, b INT, x INT, PRIMARY KEY (a, b));
INSERT INTO c (a, b, x) VALUES (1, 1, 1), (1, 2, 2), (1, 3, 3), (2, 1, 4), (2, 2, 5), (3, 1, 6);

/* define si */
CREATE TABLE si (id SMALLINT PRIMARY KEY);
INSERT INTO si (id) VALUES (1), (2), (32767);

/* define s */
CREATE TABLE s (code VARCHAR(10) PRIMARY KEY);
INSERT INTO s (code) VALUES ('a'), ('a b'), ('b');

/* define n */
CREATE TABLE n (id INT PRIMARY KEY, v INT, w INT);
INSERT INTO n (id, v, w) VALUES (1, 1, 1), (2, 2, NULL), (3, NULL, 2), (4, 3, 3), (5, 2, 4), (6, NULL, NULL);

-- # = on the whole PRIMARY KEY covers the condition, so there's no WHERE. The
-- # next key (3) isn't read.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 2;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

-- # Only the other conditions are left.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 2 AND name = 'two';
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NAME = 'two'
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE name <> 'x' AND id = 2 AND (name = 'two' OR name = 'one') AND TRUE;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NAME <> 'x' AND (NAME = 'two' OR NAME = 'one') AND TRUE
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # >=, <= and BETWEEN are covered, the last key (6) isn't read for <= 5.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id >= 1 AND id <= 5;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 1 AND ID <= 5
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id BETWEEN 1 AND 5;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 1 AND ID <= 5
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

-- # Two bounds on the same side are both covered, since the tightest one is
-- # used.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id >= 1 AND id >= 2 AND id <= 5 AND id <= 3;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 1 AND ID >= 2 AND ID <= 5 AND ID <= 3
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

-- # > and < include the bound in the range, so they're still checked.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id > 1 AND id <= 5;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 1 AND ID <= 5
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # Only the last = of a column is used for the range, the others (and any
-- # bounds of the same column) are still checked.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 2 AND id = 3;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 AND ID = 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 2
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id >= 5 AND id = 3;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 5 AND ID = 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID >= 5
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # An OR can be true for any row, so it reads the whole table.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 1 OR id = 2;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 1 OR ID = 2
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # A constant expression is covered, including a parameter, since its value is
-- # cast to the type that it's compared with (an integer).
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 1 + 1;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 1 + 1
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

/* params 3 */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = CAST(? AS INT);
-- #params EXPLAIN SELECT * FROM t WHERE id = CAST(3.0e0 AS INT)
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = CAST(3 AS INTEGER)
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

/* params 3 */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = ?;
-- #params EXPLAIN SELECT * FROM t WHERE id = 3.0e0
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 3
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

-- # A value that isn't an integer is still checked, even when it's equal to
-- # one, since it may not be compared the same way.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 2.0;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2.0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 2.0
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # A value that the column can't hold isn't used for the range, so it's still
-- # checked.
/* include si */
/* extensions V001-01 */
EXPLAIN SELECT * FROM si WHERE id <= 100000 AND id >= 2;
-- STEP: 1 DESCRIPTION: Read SI by its primary key where ID <= 100000 AND ID >= 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID <= 100000
-- STEP: 3 DESCRIPTION: Calculate ID from step 2

-- # NULL is never equal to anything, and a value that raises an error must
-- # still raise it.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = CAST(NULL AS INT);
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = CAST(NULL AS INTEGER)
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = CAST(NULL AS INTEGER)
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* params NULL INTEGER */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = ?;
-- #params EXPLAIN SELECT * FROM t WHERE id = CAST(NULL AS INTEGER)
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = NULL
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # A value that isn't constant is still checked.
/* include c */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = (SELECT MAX(x) FROM c);
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = (SELECT MAX(X) FROM C)
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = (SELECT MAX(X) FROM C)
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # A string can be compared differently than its key (such as with trailing
-- # spaces), so it's still checked.
/* include s */
/* extensions V001-01 */
EXPLAIN SELECT * FROM s WHERE code = 'a';
-- STEP: 1 DESCRIPTION: Read S by its primary key where CODE = 'a'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where CODE = 'a'
-- STEP: 3 DESCRIPTION: Calculate CODE from step 2

-- # Each column of the key before the one with a range has to be covered by =,
-- # otherwise the columns after it aren't used for the range.
/* include c */
/* extensions V001-01 */
EXPLAIN SELECT * FROM c WHERE a = 1 AND b = 2;
-- STEP: 1 DESCRIPTION: Read C by its primary key where A = 1 AND B = 2
-- STEP: 2 DESCRIPTION: Calculate A, B, X from step 1

/* include c */
/* extensions V001-01 */
EXPLAIN SELECT * FROM c WHERE a = 1 AND b >= 2;
-- STEP: 1 DESCRIPTION: Read C by its primary key where A = 1 AND B >= 2
-- STEP: 2 DESCRIPTION: Calculate A, B, X from step 1

/* include c */
/* extensions V001-01 */
EXPLAIN SELECT * FROM c WHERE a >= 2 AND b = 1;
-- STEP: 1 DESCRIPTION: Read C by its primary key where A >= 2 AND B = 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 1
-- STEP: 3 DESCRIPTION: Calculate A, B, X from step 2

/* include c */
/* extensions V001-01 */
EXPLAIN SELECT * FROM c WHERE a = 1.5 AND b = 1;
-- STEP: 1 DESCRIPTION: Read C by its primary key where A = 1.5 AND B = 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where A = 1.5 AND B = 1
-- STEP: 3 DESCRIPTION: Calculate A, B, X from step 2

/* include c */
/* extensions V001-01 */
EXPLAIN SELECT * FROM c WHERE b = 1;
-- STEP: 1 DESCRIPTION: Read all of C
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 1
-- STEP: 3 DESCRIPTION: Calculate A, B, X from step 2

-- # An index is the same. NULL is never in a range, so it doesn't need to be
-- # checked either.
/* include n */
/* extensions V001-01 V002-01 */
CREATE INDEX n_v ON n (v);
EXPLAIN SELECT id FROM n WHERE v = 2;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read N by index N_V where V = 2
-- STEP: 2 DESCRIPTION: Calculate ID from step 1

-- # A correlation name is the same.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t AS x WHERE x.id = 1;
-- STEP: 1 DESCRIPTION: Read T by its primary key where X.ID = 1
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as X
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2
