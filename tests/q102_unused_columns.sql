-- # Q102: Unused columns (see docs/query-optimizations.rst). Each test runs a
-- # query with the optimization, and again after SET OPTIMIZATIONS DISABLE, to
-- # show what it changes in the plan that runs. The results are the same,
-- # unless the rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);
CREATE VIEW v AS SELECT id, x * 2 AS z FROM t;
CREATE VIEW v0 AS SELECT id, x / 0 AS z FROM t;

-- # Q102-01 doesn't calculate Z, which the query doesn't use. Without it, Z is
-- # calculated for each row.
/* extensions V017-01 */
SELECT id FROM v;
SELECT step, description, optimizations, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q102-01';
SELECT id FROM v;
SELECT step, description, optimizations, actual_evaluations FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: Q102-01 ACTUAL_EVALUATIONS: 3
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 3
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate ID, Z from step 1 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 6
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 3

-- # Without Q102-01, the division by zero in Z is an error.
/* extensions V017-01 */
SELECT id FROM v0;
SELECT step, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q102-01';
SELECT id FROM v0;
SELECT step, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 OPTIMIZATIONS: NULL
-- STEP: 2 OPTIMIZATIONS: Q102-01
-- STEP: 3 OPTIMIZATIONS: NULL
-- STEP: 4 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- error 22012: division by zero
-- STEP: 1 OPTIMIZATIONS: NULL
-- STEP: 2 OPTIMIZATIONS: NULL
-- STEP: 3 OPTIMIZATIONS: NULL
-- STEP: 4 OPTIMIZATIONS: NULL

-- # Q102-01 doesn't calculate the unused column of a derived table.
/* extensions V017-01 */
SELECT id FROM (SELECT id, x * 2 AS z FROM t) AS d;
SELECT step, description, optimizations, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q102-01';
SELECT id FROM (SELECT id, x * 2 AS z FROM t) AS d;
SELECT step, description, optimizations, actual_evaluations FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: Q102-01 ACTUAL_EVALUATIONS: 3
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as D OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 3
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate ID, Z from step 1 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 6
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as D OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 3

-- # A view of a view leaves out the unused column at each level.
/* extensions V017-01 */
CREATE VIEW vv AS SELECT id, z FROM v;
SELECT id FROM vv;
SELECT step, description, optimizations, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q102-01';
SELECT id FROM vv;
SELECT step, description, optimizations, actual_evaluations FROM vsql.last_explain;
-- msg: CREATE VIEW 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: Q102-01 ACTUAL_EVALUATIONS: 3
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: Q102-01 ACTUAL_EVALUATIONS: 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as VV OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 6 DESCRIPTION: Calculate ID from step 5 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 3
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Calculate ID, Z from step 1 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 6
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 4 DESCRIPTION: Calculate ID, Z from step 3 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 6
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as VV OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0
-- STEP: 6 DESCRIPTION: Calculate ID from step 5 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 3

-- # A column that the WHERE clause uses is calculated.
SELECT id FROM v WHERE z > 20;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID, Z from step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where Z > 20 OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Calculate ID from step 4 OPTIMIZATIONS: NULL

-- # A column that the ORDER BY uses is calculated.
SELECT id FROM v ORDER BY z DESC;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 3
-- ID: 2
-- ID: 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID, Z from step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Sort the rows of step 3 by Z DESC OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Calculate ID from step 4 OPTIMIZATIONS: NULL

-- # Q102-01 isn't used for a view in a join.
SELECT v.id FROM v JOIN u ON u.id = v.id;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID, Z from step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Read U by its primary key where U.ID = V.ID OPTIMIZATIONS: Q201-01
-- STEP: 5 DESCRIPTION: INNER join each row of step 3 to the rows of U found by its primary key where U.ID = V.ID OPTIMIZATIONS: Q302-01
-- STEP: 6 DESCRIPTION: Calculate ID from step 5 OPTIMIZATIONS: NULL

-- # Q102-01 isn't used for a view with DISTINCT, because a different column can
-- # make different rows.
CREATE VIEW vd AS SELECT DISTINCT id, x FROM t;
SELECT id FROM vd;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE VIEW 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Remove the duplicate rows of step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID, X from step 2 OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as VD OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Calculate ID from step 4 OPTIMIZATIONS: NULL

-- # Q102-01 isn't used for a view with GROUP BY.
CREATE VIEW vg AS SELECT x, COUNT(*) AS c FROM t GROUP BY x;
SELECT x FROM vg;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE VIEW 1
-- X: 10
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by X with a hash table, then sort the groups: X, COUNT(*) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate X, C from step 2 OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as VG OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Calculate X from step 4 OPTIMIZATIONS: NULL

-- # Q102-01 doesn't calculate the unused column of a WITH query that is read
-- # once (#2437). Without Q102-01, the division by zero in Z is an error.
/* extensions V017-01 */
WITH w AS (SELECT id, x / 0 AS z FROM t) SELECT id FROM w;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q102-01';
WITH w AS (SELECT id, x / 0 AS z FROM t) SELECT id FROM w;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: Q102-01
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as W OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- error 22012: division by zero

-- # Q102-01 isn't used for the query of a WITH that is read more than once,
-- # because all of the reads share one result, and vsql knows the columns of a
-- # read in a subquery only when it runs.
WITH w AS (SELECT id, x * 2 AS z FROM t) SELECT id FROM w WHERE id < (SELECT MAX(z) FROM w);
SELECT step, description, optimizations FROM vsql.last_explain WHERE step <= 2;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID, Z from step 1 OPTIMIZATIONS: NULL

-- # Q102-01 isn't used for a set operation, which doesn't end with a select
-- # list.
CREATE VIEW vu AS SELECT id, x FROM t UNION SELECT id, t_id FROM u;
SELECT id FROM vu;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE VIEW 1
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID, X from step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate ID, T_ID from step 3 OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: UNION DISTINCT of step 2 and step 4 OPTIMIZATIONS: NULL
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as VU OPTIMIZATIONS: NULL
-- STEP: 7 DESCRIPTION: Calculate ID from step 6 OPTIMIZATIONS: NULL

-- # Q102-01 is also used when the query has a subquery without an outer
-- # reference, because the subquery can't use a column of the view. Without
-- # Q102-01, the division by zero in Z is an error.
/* extensions V017-01 */
SELECT id FROM v0 WHERE id IN (SELECT t_id FROM u);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q102-01';
SELECT id FROM v0 WHERE id IN (SELECT t_id FROM u);
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-04, Q201-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-01, Q103-03
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: Q102-01
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as V0 OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-01, Q103-03
-- STEP: 6 DESCRIPTION: Calculate ID from step 5 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- error 22012: division by zero

-- # Q102-01 isn't used when the query has a subquery with an outer reference,
-- # because vsql knows the columns that it uses only when it runs.
SELECT id FROM v WHERE EXISTS (SELECT * FROM u WHERE u.t_id = v.id);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID, Z from step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where EXISTS (SELECT * FROM U WHERE U.T_ID = V.ID) OPTIMIZATIONS: Q103-02
-- STEP: 5 DESCRIPTION: Calculate ID from step 4 OPTIMIZATIONS: NULL
