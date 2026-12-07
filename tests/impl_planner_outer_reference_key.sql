-- # A subquery that compares a column of a PRIMARY KEY or an index with a
-- # column of a query that contains it (an outer reference) uses the key. The
-- # subquery runs again for each row of the query that contains it, and each
-- # time the outer reference has one value. So the subquery reads only the rows
-- # that have that value, not every row of the table.
-- #
-- # The rows that aren't read don't use the rest of the WHERE clause, so
-- # "1 / x.d" isn't calculated for the rows where d is 0.

/* setup */
CREATE TABLE t (id INT PRIMARY KEY, k VARCHAR(10));
CREATE TABLE x (t_id INT, n INT, k VARCHAR(10), d INT, PRIMARY KEY (t_id, n));
CREATE TABLE m (id INT PRIMARY KEY, name VARCHAR(10));
INSERT INTO t (id, k) VALUES (1, 'a'), (2, 'b'), (3, NULL), (4, 'z');
INSERT INTO x (t_id, n, k, d) VALUES (1, 1, 'a', 1), (1, 2, 'a', 1), (2, 1, 'b', 1), (5, 1, 'c', 0), (5, 2, NULL, 0);
INSERT INTO m (id, name) VALUES (1, 'one'), (2, 'two');

-- # A NULL outer reference, or one that no row has, finds no rows.
/* extensions V002-01 */
CREATE INDEX x_k ON x (k);
SELECT t.id, (SELECT COUNT(*) FROM x WHERE x.t_id = t.id) AS pk, (SELECT COUNT(*) FROM x WHERE x.k = t.k) AS idx FROM t;
-- msg: CREATE INDEX 1
-- ID: 1 PK: 2 IDX: 2
-- ID: 2 PK: 1 IDX: 1
-- ID: 3 PK: 0 IDX: 0
-- ID: 4 PK: 0 IDX: 0

/* extensions V002-01 */
CREATE INDEX x_k ON x (k);
SELECT t.id, (SELECT COUNT(*) FROM x WHERE 1 / x.d > 0 AND x.t_id = t.id) AS pk, (SELECT COUNT(*) FROM x WHERE 1 / x.d > 0 AND x.k = t.k) AS idx FROM t WHERE t.id < 3;
-- msg: CREATE INDEX 1
-- ID: 1 PK: 2 IDX: 2
-- ID: 2 PK: 1 IDX: 1

-- # A table of a join, also with a correlation name.
/* extensions V002-01 */
CREATE INDEX x_k ON x (k);
SELECT t.id, (SELECT COUNT(*) FROM x JOIN m ON m.id = x.t_id WHERE 1 / x.d > 0 AND x.t_id = t.id) AS c FROM t WHERE t.id < 3;
SELECT t.id, (SELECT COUNT(*) FROM x AS y JOIN m AS n ON n.id = y.t_id WHERE 1 / y.d > 0 AND y.k = t.k) AS c FROM t WHERE t.id < 3;
-- msg: CREATE INDEX 1
-- ID: 1 C: 2
-- ID: 2 C: 1
-- ID: 1 C: 2
-- ID: 2 C: 1

-- # m.id in the subquery is a column of the m in the subquery, not of the m
-- # of the query that contains it. So it isn't an outer reference.
SELECT m.id, (SELECT COUNT(*) FROM x JOIN m ON m.id = x.t_id WHERE x.t_id = m.id) AS c FROM m;
-- ID: 1 C: 3
-- ID: 2 C: 3

-- # This is also true in an expression, such as LOWER(n.name).
CREATE TABLE y (id INT PRIMARY KEY, k VARCHAR(10));
CREATE TABLE n (id INT PRIMARY KEY, name VARCHAR(10));
INSERT INTO y (id, k) VALUES (1, 'a'), (2, 'b');
INSERT INTO n (id, name) VALUES (1, 'A'), (2, 'B');
/* extensions V002-01 */
CREATE INDEX y_k ON y (k);
SELECT n.id, (SELECT COUNT(*) FROM y JOIN n ON n.id = y.id WHERE y.k = LOWER(n.name)) AS c FROM n;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 2
-- msg: CREATE INDEX 1
-- ID: 1 C: 2
-- ID: 2 C: 2

-- # The value can be an expression of outer references.
/* extensions V002-01 */
CREATE INDEX x_k ON x (k);
SELECT t.id, (SELECT COUNT(*) FROM x WHERE 1 / x.d > 0 AND x.k = LOWER(UPPER(t.k))) AS c FROM t WHERE t.id < 3;
SELECT t.id, (SELECT COUNT(*) FROM x WHERE 1 / x.d > 0 AND x.t_id = t.id + 0) AS c FROM t WHERE t.id < 3;
-- msg: CREATE INDEX 1
-- ID: 1 C: 2
-- ID: 2 C: 1
-- ID: 1 C: 2
-- ID: 2 C: 1

-- # A value with a subquery doesn't use the key, but has the same result.
SELECT t.id, (SELECT COUNT(*) FROM x WHERE x.t_id = (SELECT t.id FROM m WHERE m.id = 1)) AS c FROM t;
-- ID: 1 C: 2
-- ID: 2 C: 1
-- ID: 3 C: 0
-- ID: 4 C: 0

-- # An unqualified outer reference doesn't use the key, but has the same
-- # result.
SELECT id, (SELECT COUNT(*) FROM x WHERE x.t_id = id) AS c FROM t;
-- ID: 1 C: 2
-- ID: 2 C: 1
-- ID: 3 C: 0
-- ID: 4 C: 0

-- # A table with a correlation name in a join uses its keys, like a table
-- # without one (see impl_planner_join_where_key.sql).
/* extensions V001-01 V002-01 */
CREATE INDEX x_k ON x (k);
EXPLAIN SELECT y.n, n.name FROM x AS y JOIN m AS n ON n.id = y.t_id WHERE y.k = 'a';
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read X by index X_K where Y.K = 'a'
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as Y
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where Y.K = 'a'
-- STEP: 4 DESCRIPTION: Read M by its primary key where N.ID = Y.T_ID
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as N
-- STEP: 6 DESCRIPTION: INNER join each row of step 3 to the rows of M found by its primary key where N.ID = Y.T_ID
-- STEP: 7 DESCRIPTION: Keep the rows of step 6 where Y.K = 'a'
-- STEP: 8 DESCRIPTION: Calculate N, NAME from step 7

SELECT y.n, n.name FROM x AS y JOIN m AS n ON n.id = y.t_id WHERE y.k = 'a';
-- N: 1 NAME: one
-- N: 2 NAME: one

-- # A table of the subquery without a name, such as a derived table without a
-- # correlation name, could have any columns. So the outer reference doesn't
-- # use the key, but has the same result.
/* extensions V201-02 */
SELECT t.id, (SELECT COUNT(*) FROM x JOIN (VALUES 1) ON TRUE WHERE x.t_id = t.id) AS c FROM t;
-- ID: 1 C: 2
-- ID: 2 C: 1
-- ID: 3 C: 0
-- ID: 4 C: 0

-- # A view with a correlation name in a join has no key.
CREATE VIEW vx AS SELECT * FROM x;
SELECT y.n, n.name FROM vx AS y JOIN m AS n ON n.id = y.t_id WHERE y.t_id = 1;
/* extensions V001-01 */
EXPLAIN SELECT y.n, n.name FROM vx AS y JOIN m AS n ON n.id = y.t_id WHERE y.t_id = 1;
-- msg: CREATE VIEW 1
-- N: 1 NAME: one
-- N: 2 NAME: one
-- STEP: 1 DESCRIPTION: Read all of X
-- STEP: 2 DESCRIPTION: Calculate T_ID, N, K, D from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as Y
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where Y.T_ID = 1
-- STEP: 5 DESCRIPTION: Read M by its primary key where N.ID = Y.T_ID
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as N
-- STEP: 7 DESCRIPTION: INNER join each row of step 4 to the rows of M found by its primary key where N.ID = Y.T_ID
-- STEP: 8 DESCRIPTION: Keep the rows of step 7 where Y.T_ID = 1
-- STEP: 9 DESCRIPTION: Calculate N, NAME from step 8
