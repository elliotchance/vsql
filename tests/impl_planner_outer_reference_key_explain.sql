/* setup */
CREATE TABLE t (id INT PRIMARY KEY, k VARCHAR(10));
CREATE TABLE x (t_id INT, n INT, k VARCHAR(10), d INT, PRIMARY KEY (t_id, n));
CREATE TABLE m (id INT PRIMARY KEY, name VARCHAR(10));
INSERT INTO t (id, k) VALUES (1, 'a'), (2, 'b'), (3, NULL), (4, 'z');
INSERT INTO x (t_id, n, k, d) VALUES (1, 1, 'a', 1), (1, 2, 'a', 1), (2, 1, 'b', 1), (5, 1, 'c', 0), (5, 2, NULL, 0);
INSERT INTO m (id, name) VALUES (1, 'one'), (2, 'two');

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

-- # The query of a view with a correlation name in a join uses its key.
CREATE VIEW vx AS SELECT * FROM x;
/* extensions V001-01 */
EXPLAIN SELECT y.n, n.name FROM vx AS y JOIN m AS n ON n.id = y.t_id WHERE y.t_id = 1;
-- msg: CREATE VIEW 1
-- STEP: 1 DESCRIPTION: Read X by its primary key where T_ID = 1
-- STEP: 2 DESCRIPTION: Calculate T_ID, N from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as Y
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where Y.T_ID = 1
-- STEP: 5 DESCRIPTION: Read M by its primary key where N.ID = Y.T_ID
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as N
-- STEP: 7 DESCRIPTION: INNER join each row of step 4 to the rows of M found by its primary key where N.ID = Y.T_ID
-- STEP: 8 DESCRIPTION: Keep the rows of step 7 where Y.T_ID = 1
-- STEP: 9 DESCRIPTION: Calculate N, NAME from step 8
