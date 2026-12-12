-- # Q306: Join in the order of the sort keys (see docs/query-optimizations.rst).
-- # Each test runs a query with the optimization, and again after SET
-- # OPTIMIZATIONS DISABLE, to show what it changes in the plan that runs. The
-- # results are the same, unless the rules of the code say otherwise.
/* setup */
CREATE TABLE m (path VARCHAR(10) NOT NULL PRIMARY KEY, grp VARCHAR(10), d INT);
CREATE TABLE x (mix_path VARCHAR(10) NOT NULL, n INT NOT NULL, track_id INT NOT NULL, PRIMARY KEY (mix_path, n));
CREATE TABLE t (id INT NOT NULL PRIMARY KEY, title VARCHAR(10));
INSERT INTO m (path, grp, d) VALUES ('a', 'g2', 1), ('b', 'g1', 2), ('c', NULL, 3), ('d', 'g1', 1);
INSERT INTO x (mix_path, n, track_id) VALUES ('a', 1, 1), ('a', 2, 2), ('b', 1, 3), ('b', 2, 1), ('c', 1, 2), ('d', 1, 3), ('z', 1, 1);
INSERT INTO t (id, title) VALUES (1, 'one'), (2, 'two'), (3, 'three');

-- # Q306-01 sorts the rows of M by GRP, and reads the rows of X for each of
-- # them, until it has 3 rows. Without it, vsql joins all of the rows of X,
-- # and then keeps the first 3 rows of the sort.
/* extensions V017-01 */
SELECT x.mix_path, x.n, t.title FROM x JOIN t ON t.id = x.track_id LEFT JOIN m ON m.path = x.mix_path ORDER BY m.grp NULLS LAST, x.mix_path, x.n FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q306-01';
SELECT x.mix_path, x.n, t.title FROM x JOIN t ON t.id = x.track_id LEFT JOIN m ON m.path = x.mix_path ORDER BY m.grp NULLS LAST, x.mix_path, x.n FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- MIX_PATH: b N: 1 TITLE: three
-- MIX_PATH: b N: 2 TITLE: one
-- MIX_PATH: d N: 1 TITLE: three
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL ACTUAL_ROWS: NULL
-- STEP: 2 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 3
-- STEP: 3 OPERATOR: INDEX_NL_JOIN OPTIMIZATIONS: Q302-01 ACTUAL_ROWS: NULL
-- STEP: 4 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: NULL
-- STEP: 5 OPERATOR: INDEX_NL_JOIN OPTIMIZATIONS: Q302-01, Q306-01 ACTUAL_ROWS: 3
-- STEP: 6 OPERATOR: SORT OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 7 OPERATOR: LIMIT OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 8 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- msg: SET OPTIMIZATIONS 1
-- MIX_PATH: b N: 1 TITLE: three
-- MIX_PATH: b N: 2 TITLE: one
-- MIX_PATH: d N: 1 TITLE: three
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL ACTUAL_ROWS: 7
-- STEP: 2 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 7
-- STEP: 3 OPERATOR: INDEX_NL_JOIN OPTIMIZATIONS: Q302-01 ACTUAL_ROWS: 7
-- STEP: 4 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 6
-- STEP: 5 OPERATOR: INDEX_NL_JOIN OPTIMIZATIONS: Q302-01 ACTUAL_ROWS: 7
-- STEP: 6 OPERATOR: SORT OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 7 OPERATOR: LIMIT OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 8 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
