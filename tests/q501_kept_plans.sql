-- # Q501: Kept plans (see docs/query-optimizations.rst). Each test runs a query
-- # with the optimization, and again after SET OPTIMIZATIONS DISABLE, to show
-- # what it changes in the plan that runs. The results are the same, unless the
-- # rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q501-01 uses the plan that vsql kept the first time that the query ran.
-- # Without it, the query is planned again.
/* extensions V017-01 */
SELECT x FROM t WHERE id = 2;
SELECT x FROM t WHERE id = 2;
SELECT step, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q501-01';
SELECT x FROM t WHERE id = 2;
SELECT x FROM t WHERE id = 2;
SELECT step, optimizations FROM vsql.last_explain;
-- X: 20
-- X: 20
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01, Q501-01
-- STEP: 2 OPTIMIZATIONS: Q501-01
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- X: 20
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 OPTIMIZATIONS: NULL

-- # A query with a different text isn't the same query.
SELECT x FROM t WHERE id = 2;
SELECT x FROM t WHERE id = 3;
SELECT step, optimizations FROM vsql.last_explain;
-- X: 20
-- X: 30
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 OPTIMIZATIONS: NULL

-- # A kept plan uses the new values of the parameters.
/* params 2 */
SELECT x FROM t WHERE x > ? * 10;
/* params 1 */
SELECT x FROM t WHERE x > ? * 10;
SELECT step, optimizations, actual_rows FROM vsql.last_explain;
-- #params SELECT x FROM t WHERE x > 2.0e0 * 10
-- X: 30
-- #params SELECT x FROM t WHERE x > 1.0e0 * 10
-- X: 20
-- X: 30
-- STEP: 1 OPTIMIZATIONS: Q501-01 ACTUAL_ROWS: 3
-- STEP: 2 OPTIMIZATIONS: Q101-01, Q501-01 ACTUAL_ROWS: 2
-- STEP: 3 OPTIMIZATIONS: Q501-01 ACTUAL_ROWS: 2

-- # A change of the schema makes the plan again, so it uses the new index.
/* extensions V002-01 */
SELECT id FROM t WHERE x = 20;
CREATE INDEX t_x ON t (x);
SELECT id FROM t WHERE x = 20;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 20 OPTIMIZATIONS: Q202-01, Q203-01
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL

-- # EXPLAIN doesn't use a kept plan.
/* extensions V001-01 */
SELECT x FROM t WHERE id = 2;
EXPLAIN SELECT x FROM t WHERE id = 2;
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2
-- STEP: 2 DESCRIPTION: Calculate X from step 1

-- # A query that changes something isn't kept.
CREATE SEQUENCE s;
SELECT NEXT VALUE FOR s FROM t WHERE id = 2;
SELECT NEXT VALUE FOR s FROM t WHERE id = 2;
SELECT step, optimizations FROM vsql.last_explain;
-- msg: CREATE SEQUENCE 1
-- COL1: 1
-- COL1: 2
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 OPTIMIZATIONS: NULL

-- # The ACTUAL_ columns are only of this run.
SELECT x FROM t;
SELECT x FROM t;
SELECT step, optimizations, actual_rows FROM vsql.last_explain;
-- X: 10
-- X: 20
-- X: 30
-- X: 10
-- X: 20
-- X: 30
-- STEP: 1 OPTIMIZATIONS: Q501-01 ACTUAL_ROWS: 3
-- STEP: 2 OPTIMIZATIONS: Q501-01 ACTUAL_ROWS: 3
