-- # Q402: Ends of a key (see docs/query-optimizations-q4xx.rst). Each test runs
-- # a query with the optimization, and again after SET OPTIMIZATIONS DISABLE,
-- # to show what it changes in the plan that runs. The results are the same.
/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10, nn range 1 20 nulls 50 index */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');

-- # Q402-01 reads only the first and last rows of the PRIMARY KEY.
/* extensions V017-01 */
SELECT MIN(id) AS mn, MAX(id) AS mx FROM big;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q402-01';
SELECT MIN(id) AS mn, MAX(id) AS mx FROM big;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- MN: 1 MX: 2000
-- STEP: 1 DESCRIPTION: Read BIG by its primary key, only the first and last rows OPTIMIZATIONS: Q402-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Calculate MIN(ID), MAX(ID) for all of the rows of step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate MN, MX from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- MN: 1 MX: 2000
-- STEP: 1 DESCRIPTION: Read all of BIG OPTIMIZATIONS: NULL ACTUAL_ROWS: 2000 ACTUAL_ROWS_READ: 2000
-- STEP: 2 DESCRIPTION: Calculate MIN(ID), MAX(ID) for all of the rows of step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate MN, MX from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # Q402-02 reads only the first and last entries of an index that are not
-- # NULL.
/* extensions V017-01 */
SELECT MIN(nn) AS mn, MAX(nn) AS mx FROM big;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q402-02';
SELECT MIN(nn) AS mn, MAX(nn) AS mx FROM big;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- warning 01003: null value eliminated in set function
-- MN: 1 MX: 20
-- STEP: 1 DESCRIPTION: Read BIG by index BIG_NN, only the first and last rows OPTIMIZATIONS: Q402-02 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 6
-- STEP: 2 DESCRIPTION: Calculate MIN(NN), MAX(NN) for all of the rows of step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate MN, MX from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- warning 01003: null value eliminated in set function
-- MN: 1 MX: 20
-- STEP: 1 DESCRIPTION: Read all of BIG OPTIMIZATIONS: NULL ACTUAL_ROWS: 2000 ACTUAL_ROWS_READ: 2000
-- STEP: 2 DESCRIPTION: Calculate MIN(NN), MAX(NN) for all of the rows of step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate MN, MX from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # Only MIN, or only MAX, also reads both ends. The same MIN or MAX can be
-- # more than one time, and it can be in an expression.
SELECT MAX(b) AS mx FROM big;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
SELECT MIN(id) + 1 AS a, MIN(id) AS b, MAX(DISTINCT id) * 2 AS c FROM big;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- MX: 100
-- STEP: 1 OPERATOR: INDEX_RANGE OPTIMIZATIONS: Q402-02 ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- A: 2 B: 1 C: 4000
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q402-01 ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1

-- # A DESC index has the largest values first, and the NULL values last.
/* extensions V002-01 */
CREATE TABLE d (id INT PRIMARY KEY, v INT);
INSERT INTO d VALUES (1, 5), (2, NULL), (3, -4), (4, 12), (5, NULL);
CREATE INDEX d_v ON d (v DESC);
SELECT MIN(v) AS mn, MAX(v) AS mx FROM d;
SELECT step, operator, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 5
-- msg: CREATE INDEX 1
-- warning 01003: null value eliminated in set function
-- MN: -4 MX: 12
-- STEP: 1 OPERATOR: INDEX_RANGE OPTIMIZATIONS: Q402-02 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 6
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # The first column of an index with more than one column.
/* extensions V002-01 */
CREATE TABLE m (id INT PRIMARY KEY, p VARCHAR(10), q INT);
INSERT INTO m VALUES (1, 'kiwi', 1), (2, 'apple', 2), (3, 'pear', 3), (4, NULL, 4);
CREATE INDEX m_p_q ON m (p, q);
SELECT MIN(p) AS mn, MAX(p) AS mx FROM m;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
SELECT MIN(q) AS mn FROM m;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- msg: CREATE INDEX 1
-- warning 01003: null value eliminated in set function
-- MN: apple MX: pear
-- STEP: 1 OPERATOR: INDEX_RANGE OPTIMIZATIONS: Q402-02 ACTUAL_ROWS: 3
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- MN: 1
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL ACTUAL_ROWS: 4
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1

-- # The first column of a PRIMARY KEY with more than one column.
CREATE TABLE k (a INT, b INT, PRIMARY KEY (a, b));
INSERT INTO k VALUES (3, 1), (1, 9), (1, 2), (7, 0);
SELECT MIN(a) AS mn, MAX(a) AS mx FROM k;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
SELECT MAX(b) AS mx FROM k;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- MN: 1 MX: 7
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q402-01 ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- MX: 9
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL ACTUAL_ROWS: 4
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1

-- # A table without rows, with one row, and with only NULL values.
/* extensions V002-01 */
CREATE TABLE e (id INT PRIMARY KEY, v INT);
CREATE INDEX e_v ON e (v);
SELECT MIN(id) AS mn, MAX(id) AS mx, MAX(v) AS v FROM e;
SELECT MIN(id) AS mn, MAX(id) AS mx FROM e;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
INSERT INTO e VALUES (7, NULL);
SELECT MIN(v) AS mn, MAX(v) AS mx FROM e;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
SELECT MIN(id) AS mn, MAX(id) AS mx FROM e;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
INSERT INTO e VALUES (8, 3);
SELECT MIN(v) AS mn, MAX(v) AS mx FROM e;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- MN: NULL MX: NULL V: NULL
-- MN: NULL MX: NULL
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q402-01 ACTUAL_ROWS: 0
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- msg: INSERT 1
-- warning 01003: null value eliminated in set function
-- MN: NULL MX: NULL
-- STEP: 1 OPERATOR: INDEX_RANGE OPTIMIZATIONS: Q402-02 ACTUAL_ROWS: 1
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- MN: 7 MX: 7
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q402-01, Q501-01 ACTUAL_ROWS: 1
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: Q501-01 ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: Q501-01 ACTUAL_ROWS: 1
-- msg: INSERT 1
-- warning 01003: null value eliminated in set function
-- MN: 3 MX: 3
-- STEP: 1 OPERATOR: INDEX_RANGE OPTIMIZATIONS: Q402-02, Q501-01 ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: Q501-01 ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: Q501-01 ACTUAL_ROWS: 1

-- # A row that the transaction deleted is not visible, so vsql reads the row
-- # before it. ROLLBACK makes it visible again.
START TRANSACTION;
DELETE FROM big WHERE id >= 1999 OR id <= 2;
SELECT MIN(id) AS mn, MAX(id) AS mx FROM big;
SELECT step, operator, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
ROLLBACK;
SELECT MIN(id) AS mn, MAX(id) AS mx FROM big;
-- msg: START TRANSACTION
-- msg: DELETE 4
-- MN: 3 MX: 1998
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q402-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 6
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: ROLLBACK
-- MN: 1 MX: 2000

-- # A large row is in other pages of the B-tree (as a blob).
CREATE TABLE notes (path VARCHAR(10) NOT NULL PRIMARY KEY, n1 VARCHAR(1000), n2 VARCHAR(1000), n3 VARCHAR(1000));
INSERT INTO notes VALUES ('m1', CAST('x' AS CHAR(1000)), CAST('x' AS CHAR(1000)), CAST('x' AS CHAR(1000))), ('m2', NULL, NULL, NULL), ('m3', CAST('z' AS CHAR(1000)), CAST('z' AS CHAR(1000)), CAST('z' AS CHAR(1000)));
SELECT MIN(path) AS mn, MAX(path) AS mx FROM notes;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- MN: m1 MX: m3
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q402-01 ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1

-- # It is not used for a column that is not the first column of a key, a
-- # different aggregate function, a FILTER, an expression in the aggregate
-- # function, a WHERE, a GROUP BY, a HAVING, a correlation name, a subquery, a
-- # table function or a derived table.
SELECT MAX(c) AS mx FROM big;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MIN(id) AS mn, COUNT(*) AS n FROM big;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MIN(id) AS mn, SUM(id) AS s FROM big;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MIN(id) AS mn, MAX(a) AS mx FROM big;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MAX(id) FILTER (WHERE id < 10) AS mx FROM big;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MAX(id + 1) AS mx FROM big;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MAX(id) AS mx FROM big WHERE c = 3;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT c, MAX(id) AS mx FROM big GROUP BY c HAVING c = 3;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MAX(id) AS mx FROM big HAVING MAX(id) > 5;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MAX(x.id) AS mx FROM big AS x;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MAX(id) AS mx, (SELECT MIN(id) FROM t) AS s FROM big;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MAX(id) AS mx, EXISTS (SELECT * FROM t WHERE t.id = 2) AS s FROM big;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MAX(id) AS mx, EXISTS (SELECT * FROM t WHERE t.id = MAX(big.id)) AS s FROM big;
SELECT step, operator, optimizations FROM vsql.last_explain;
SELECT MAX(step) AS mx FROM EXPLAIN('SELECT 1');
SELECT MAX(id) AS mx FROM (SELECT id FROM t) AS s;
SELECT step, operator, optimizations FROM vsql.last_explain;
-- MX: 10
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MN: 1 N: 2000
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MN: 1 S: 2001000
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MN: 1 MX: 2000
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MX: 9
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MX: 2001
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MX: 1997
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: FILTER OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 4 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- C: 3 MX: 1997
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: HASH_AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: FILTER OPTIMIZATIONS: NULL
-- STEP: 4 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MX: 2000
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: FILTER OPTIMIZATIONS: NULL
-- STEP: 4 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MX: 2000
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: SUBPLAN OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 4 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MX: 2000 S: 1
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MX: 2000 S: TRUE
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MX: 2000 S: FALSE
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- MX: 2
-- MX: 3
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL
-- STEP: 2 OPERATOR: PROJECT OPTIMIZATIONS: NULL
-- STEP: 3 OPERATOR: SUBPLAN OPTIMIZATIONS: NULL
-- STEP: 4 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL
-- STEP: 5 OPERATOR: PROJECT OPTIMIZATIONS: NULL

-- # It is used for a query in a view, a derived table or a subquery.
CREATE VIEW v AS SELECT MIN(id) AS mn, MAX(id) AS mx FROM big;
SELECT * FROM v;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
SELECT id FROM t WHERE id = (SELECT MAX(id) FROM t);
SELECT * FROM (SELECT MAX(id) AS mx FROM t) AS s;
-- msg: CREATE VIEW 1
-- MN: 1 MX: 2000
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q402-01 ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: AGGREGATE OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 4 OPERATOR: SUBPLAN OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 5 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- ID: 3
-- MX: 3

-- # EXPLAIN shows the plan.
SELECT step, description, optimizations FROM EXPLAIN('SELECT MIN(id), MAX(id) FROM t');
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT step, description, optimizations FROM EXPLAIN('SELECT MAX(x) FROM t');
-- STEP: 1 DESCRIPTION: Read T by its primary key, only the first and last rows OPTIMIZATIONS: Q402-01
-- STEP: 2 DESCRIPTION: Calculate MIN(ID), MAX(ID) for all of the rows of step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2 from step 2 OPTIMIZATIONS: NULL
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X, only the first and last rows OPTIMIZATIONS: Q402-02
-- STEP: 2 DESCRIPTION: Calculate MAX(X) for all of the rows of step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2 OPTIMIZATIONS: NULL

-- # The estimate of the rows is at most 2 (3 for an index with a NULL value).
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT step, operator, estimated_rows FROM EXPLAIN('SELECT MIN(id), MAX(id) FROM big');
-- msg: VACUUM ANALYZE 2287
-- STEP: 1 OPERATOR: PK_RANGE ESTIMATED_ROWS: 2
-- STEP: 2 OPERATOR: AGGREGATE ESTIMATED_ROWS: 1
-- STEP: 3 OPERATOR: PROJECT ESTIMATED_ROWS: 1
