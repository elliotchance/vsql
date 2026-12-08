-- # VSQL.LAST_EXPLAIN is the plan of the last statement that planned a query,
-- # with the rows and loops of each step that ran (V603-01). The time of a
-- # step changes, so these tests only check that it isn't negative.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT);
INSERT INTO t VALUES (1, 10), (2, 20), (3, 30);
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO u VALUES (1, 1), (2, 1), (3, 3), (4, 9);

SELECT x FROM t WHERE x > 10 ORDER BY x DESC;
SELECT step, operator, actual_rows, actual_loops, actual_time >= 0 AS ok, error_code, error_message FROM vsql.last_explain;
-- X: 30
-- X: 20
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1 OK: TRUE ERROR_CODE: NULL ERROR_MESSAGE: NULL
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1 OK: TRUE ERROR_CODE: NULL ERROR_MESSAGE: NULL
-- STEP: 3 OPERATOR: SORT ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1 OK: TRUE ERROR_CODE: NULL ERROR_MESSAGE: NULL
-- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1 OK: TRUE ERROR_CODE: NULL ERROR_MESSAGE: NULL

-- # Reading it is flagged.
/* flags */
VALUES 1;
SELECT COUNT(*) AS c FROM vsql.last_explain;
-- #flags F641, F661
-- COL1: 1
-- #flags V603-01
-- C: 1

-- # It has the same columns as the EXPLAIN() table function.
/* types */
VALUES 1;
SELECT step, operator, input_1, input_2, join_type, object_name, predicate, blocking, description, actual_rows, actual_loops, actual_time >= 0 AS ok, error_code, error_message FROM vsql.last_explain;
-- COL1: 1 (INTEGER)
-- STEP: 1 (INTEGER) OPERATOR: VALUES (CHARACTER VARYING(10485760)) INPUT_1: NULL (INTEGER) INPUT_2: NULL (INTEGER) JOIN_TYPE: NULL (CHARACTER VARYING(10485760)) OBJECT_NAME: NULL (CHARACTER VARYING(10485760)) PREDICATE: NULL (CHARACTER VARYING(10485760)) BLOCKING: FALSE (BOOLEAN) DESCRIPTION: VALUES (COL1 INTEGER) = ROW(1) (CHARACTER VARYING(10485760)) ACTUAL_ROWS: 1 (BIGINT) ACTUAL_LOOPS: 1 (BIGINT) OK: TRUE (BOOLEAN) ERROR_CODE: NULL (CHARACTER VARYING(10485760)) ERROR_MESSAGE: NULL (CHARACTER VARYING(10485760))

-- # The lookup of a join runs one time for each row of the other side.
SELECT t.x FROM u JOIN t ON t.id = u.t_id;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- X: 10
-- X: 10
-- X: 30
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: PK_RANGE ACTUAL_ROWS: 3 ACTUAL_LOOPS: 4
-- STEP: 3 OPERATOR: INDEX_NL_JOIN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1

-- # A join with FETCH FIRST stops when it has enough rows, so the lookup
-- # doesn't run for the other rows.
SELECT t.x FROM u JOIN t ON t.id = u.t_id WHERE u.id + t.x > 0 FETCH FIRST 1 ROW ONLY;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- X: 10
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: PK_RANGE ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: INDEX_NL_JOIN ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: FILTER ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- STEP: 5 OPERATOR: LIMIT ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- STEP: 6 OPERATOR: PROJECT ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1

-- # The steps of a set operation and a derived table.
SELECT * FROM (SELECT x FROM t UNION SELECT t_id FROM u) AS s;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- X: 10
-- X: 20
-- X: 30
-- X: 1
-- X: 3
-- X: 9
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: PROJECT ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
-- STEP: 5 OPERATOR: UNION ACTUAL_ROWS: 6 ACTUAL_LOOPS: 1
-- STEP: 6 OPERATOR: SUBPLAN ACTUAL_ROWS: 6 ACTUAL_LOOPS: 1
-- STEP: 7 OPERATOR: PROJECT ACTUAL_ROWS: 6 ACTUAL_LOOPS: 1

-- # A recursive query.
WITH RECURSIVE n (i) AS (VALUES 1 UNION ALL SELECT i + 1 FROM n WHERE i < 3) SELECT i FROM n;
SELECT COUNT(*) AS steps, MIN(actual_loops) AS loops FROM vsql.last_explain;
-- I: 1
-- I: 2
-- I: 3
-- STEPS: 8 LOOPS: 1

-- # When the statement fails, the steps that didn't run are NULL, and each
-- # row has the error that the statement returned.
SELECT 10 / (x - 20) FROM t ORDER BY x;
SELECT step, operator, actual_rows, actual_loops, error_code, error_message FROM vsql.last_explain;
-- error 22012: division by zero
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1 ERROR_CODE: 22012 ERROR_MESSAGE: division by zero
-- STEP: 2 OPERATOR: SORT ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1 ERROR_CODE: 22012 ERROR_MESSAGE: division by zero
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 0 ACTUAL_LOOPS: 1 ERROR_CODE: 22012 ERROR_MESSAGE: division by zero

SELECT x FROM t WHERE 10 / (x - 20) > 0;
SELECT step, operator, actual_rows, actual_loops, error_code FROM vsql.last_explain;
-- error 22012: division by zero
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1 ERROR_CODE: 22012
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 0 ACTUAL_LOOPS: 1 ERROR_CODE: 22012
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: NULL ACTUAL_LOOPS: NULL ERROR_CODE: 22012

SELECT t.x FROM u JOIN t ON t.id = u.t_id WHERE 10 / (u.id + t.x - 11) > 0 FETCH FIRST 1 ROW ONLY;
SELECT step, operator, actual_rows, actual_loops, error_code FROM vsql.last_explain;
-- error 22012: division by zero
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1 ERROR_CODE: 22012
-- STEP: 2 OPERATOR: PK_RANGE ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1 ERROR_CODE: 22012
-- STEP: 3 OPERATOR: INDEX_NL_JOIN ACTUAL_ROWS: 0 ACTUAL_LOOPS: 1 ERROR_CODE: 22012
-- STEP: 4 OPERATOR: FILTER ACTUAL_ROWS: 0 ACTUAL_LOOPS: 1 ERROR_CODE: 22012
-- STEP: 5 OPERATOR: LIMIT ACTUAL_ROWS: NULL ACTUAL_LOOPS: NULL ERROR_CODE: 22012
-- STEP: 6 OPERATOR: PROJECT ACTUAL_ROWS: NULL ACTUAL_LOOPS: NULL ERROR_CODE: 22012

-- # A statement that fails before it plans has no plan.
SELECT * FROM no_such_table;
SELECT COUNT(*) AS c FROM vsql.last_explain;
-- error 42P01: no such table: ":memory:".PUBLIC.NO_SUCH_TABLE
-- C: 0

-- # Each statement clears it, and only a statement that plans a query sets it.
-- # ROLLBACK and COMMIT are statements, so they clear it too.
SELECT * FROM t;
CREATE TABLE z (a INT);
SELECT COUNT(*) AS c FROM vsql.last_explain;
-- ID: 1 X: 10
-- ID: 2 X: 20
-- ID: 3 X: 30
-- msg: CREATE TABLE 1
-- C: 0

SELECT * FROM t;
ROLLBACK;
SELECT COUNT(*) AS c FROM vsql.last_explain;
-- ID: 1 X: 10
-- ID: 2 X: 20
-- ID: 3 X: 30
-- msg: ROLLBACK
-- C: 0

-- # Reading it is also a query, so it then has its own plan.
VALUES 1;
SELECT COUNT(*) AS c FROM vsql.last_explain;
SELECT step, operator, object_name FROM vsql.last_explain;
-- COL1: 1
-- C: 1
-- STEP: 1 OPERATOR: VIRTUAL_TABLE OBJECT_NAME: ":memory:".VSQL.LAST_EXPLAIN
-- STEP: 2 OPERATOR: AGGREGATE OBJECT_NAME: NULL
-- STEP: 3 OPERATOR: PROJECT OBJECT_NAME: NULL

-- # INSERT with a query, UPDATE, DELETE and OPEN also plan a query.
CREATE TABLE z (a INT);
INSERT INTO z SELECT x FROM t WHERE x > 10;
SELECT step, operator, actual_rows FROM vsql.last_explain;
UPDATE z SET a = a + 1 WHERE a > 20;
SELECT step, operator, actual_rows FROM vsql.last_explain;
DELETE FROM z WHERE a < 25;
SELECT step, operator, actual_rows FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 3
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2
-- msg: UPDATE 1
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 1
-- msg: DELETE 1
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 1

/* extensions V108-01 V109-01 */
START TRANSACTION;
DECLARE c CURSOR FOR SELECT x FROM t;
OPEN c;
SELECT step, operator, actual_rows FROM vsql.last_explain;
ROLLBACK;
-- msg: START TRANSACTION
-- msg: DECLARE CURSOR
-- msg: OPEN
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 3
-- STEP: 2 OPERATOR: PROJECT ACTUAL_ROWS: 3
-- msg: ROLLBACK

-- # EXPLAIN and the EXPLAIN() table function set it to the plan that they
-- # show, which didn't run. The last call of EXPLAIN() is the one that's kept.
/* extensions V001-01 */
EXPLAIN SELECT x FROM t;
SELECT step, operator, actual_rows, actual_loops, actual_time FROM vsql.last_explain;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate X from step 1
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: NULL ACTUAL_LOOPS: NULL ACTUAL_TIME: NULL
-- STEP: 2 OPERATOR: PROJECT ACTUAL_ROWS: NULL ACTUAL_LOOPS: NULL ACTUAL_TIME: NULL

SELECT a.step, b.step FROM EXPLAIN('SELECT x FROM t') AS a, EXPLAIN('VALUES 1') AS b;
SELECT step, operator, actual_rows FROM vsql.last_explain;
-- STEP: 1 STEP: 1
-- STEP: 2 STEP: 1
-- STEP: 1 OPERATOR: VALUES ACTUAL_ROWS: NULL

-- # When the value of the key fails for a row, the lookup doesn't use it, so
-- # it reads all of the rows. Then the join condition fails.
SELECT t.x FROM u JOIN t ON t.id = u.t_id / (u.id - 1);
SELECT step, operator, actual_rows, actual_loops, error_code FROM vsql.last_explain;
-- error 22012: division by zero
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1 ERROR_CODE: 22012
-- STEP: 2 OPERATOR: PK_RANGE ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1 ERROR_CODE: 22012
-- STEP: 3 OPERATOR: INDEX_NL_JOIN ACTUAL_ROWS: 0 ACTUAL_LOOPS: 1 ERROR_CODE: 22012
-- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS: NULL ACTUAL_LOOPS: NULL ERROR_CODE: 22012

-- # The other ACTUAL_ columns are the work of each step. A filter calculates
-- # its condition for each row, and the sort calculates its key.
SELECT x FROM t WHERE x > 10 ORDER BY x DESC;
SELECT step, actual_rows_read, actual_pages_read, actual_evaluations, actual_hash_probes, actual_allocated_bytes >= 0 AS ok FROM vsql.last_explain;
-- X: 30
-- X: 20
-- STEP: 1 ACTUAL_ROWS_READ: 3 ACTUAL_PAGES_READ: 9 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0 OK: TRUE
-- STEP: 2 ACTUAL_ROWS_READ: 0 ACTUAL_PAGES_READ: 0 ACTUAL_EVALUATIONS: 3 ACTUAL_HASH_PROBES: 0 OK: TRUE
-- STEP: 3 ACTUAL_ROWS_READ: 0 ACTUAL_PAGES_READ: 0 ACTUAL_EVALUATIONS: 2 ACTUAL_HASH_PROBES: 0 OK: TRUE
-- STEP: 4 ACTUAL_ROWS_READ: 0 ACTUAL_PAGES_READ: 0 ACTUAL_EVALUATIONS: 2 ACTUAL_HASH_PROBES: 0 OK: TRUE

-- # A join without a key or "=" calculates its condition for each pair of
-- # rows. A hash join hashes the rows of one side (in HASH_BUILD), then looks
-- # for each row of the other side in the hash table.
SELECT COUNT(*) AS c FROM u JOIN t ON t.x = u.t_id * 10;
SELECT step, operator, actual_rows_read, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM u JOIN t ON t.x = u.t_id;
SELECT step, operator, actual_rows_read, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- C: 3
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS_READ: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 OPERATOR: SCAN ACTUAL_ROWS_READ: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 OPERATOR: NL_JOIN ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 12 ACTUAL_HASH_PROBES: 0
-- STEP: 4 OPERATOR: AGGREGATE ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 5 OPERATOR: PROJECT ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 1 ACTUAL_HASH_PROBES: 0
-- C: 0
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS_READ: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 OPERATOR: SCAN ACTUAL_ROWS_READ: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 OPERATOR: HASH_BUILD ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 3 ACTUAL_HASH_PROBES: 0
-- STEP: 4 OPERATOR: HASH_JOIN ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 4 ACTUAL_HASH_PROBES: 4
-- STEP: 5 OPERATOR: AGGREGATE ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 6 OPERATOR: PROJECT ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 1 ACTUAL_HASH_PROBES: 0

-- # A GROUP BY and DISTINCT look for the group of each row in a hash table.
SELECT t_id, COUNT(*) AS c FROM u GROUP BY t_id;
SELECT step, operator, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
SELECT DISTINCT t_id FROM u;
SELECT step, operator, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- T_ID: 1 C: 2
-- T_ID: 3 C: 1
-- T_ID: 9 C: 1
-- STEP: 1 OPERATOR: SCAN ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 OPERATOR: HASH_AGGREGATE ACTUAL_EVALUATIONS: 7 ACTUAL_HASH_PROBES: 4
-- STEP: 3 OPERATOR: PROJECT ACTUAL_EVALUATIONS: 6 ACTUAL_HASH_PROBES: 0
-- T_ID: 1
-- T_ID: 3
-- T_ID: 9
-- STEP: 1 OPERATOR: SCAN ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 OPERATOR: DISTINCT ACTUAL_EVALUATIONS: 4 ACTUAL_HASH_PROBES: 4
-- STEP: 3 OPERATOR: PROJECT ACTUAL_EVALUATIONS: 3 ACTUAL_HASH_PROBES: 0

-- # A scan reads each page of the table, and a key reads only the pages on the
-- # way to its rows.
/* generate g 1000: id serial primary key, x range 1 10 */
SELECT COUNT(*) AS c FROM g;
SELECT step, operator, actual_rows_read, actual_pages_read FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM g WHERE id = 500;
SELECT step, operator, actual_rows_read, actual_pages_read FROM vsql.last_explain;
-- C: 1000
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS_READ: 1000 ACTUAL_PAGES_READ: 312
-- STEP: 2 OPERATOR: AGGREGATE ACTUAL_ROWS_READ: 0 ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS_READ: 0 ACTUAL_PAGES_READ: 0
-- C: 1
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS_READ: 1 ACTUAL_PAGES_READ: 6
-- STEP: 2 OPERATOR: AGGREGATE ACTUAL_ROWS_READ: 0 ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS_READ: 0 ACTUAL_PAGES_READ: 0

-- # ACTUAL_COST is the work of the step, with a weight for each kind of work
-- # (see scripts/calibrate-costs.v). The weights can change, so it is only
-- # checked that it is more than 0.
SELECT COUNT(*) AS c FROM t;
SELECT step, operator, actual_cost > 0 AS ok FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM u JOIN t ON t.id = u.t_id;
SELECT step, operator, actual_cost > 0 AS ok FROM vsql.last_explain;
-- C: 3
-- STEP: 1 OPERATOR: SCAN OK: TRUE
-- STEP: 2 OPERATOR: AGGREGATE OK: TRUE
-- STEP: 3 OPERATOR: PROJECT OK: TRUE
-- C: 3
-- STEP: 1 OPERATOR: SCAN OK: TRUE
-- STEP: 2 OPERATOR: PK_RANGE OK: TRUE
-- STEP: 3 OPERATOR: INDEX_NL_JOIN OK: TRUE
-- STEP: 4 OPERATOR: AGGREGATE OK: TRUE
-- STEP: 5 OPERATOR: PROJECT OK: TRUE

-- # The cost of a sort includes about n * log2(n) comparisons of its n rows.
SELECT x FROM t ORDER BY x DESC;
SELECT step, operator, actual_cost > 0 AS ok FROM vsql.last_explain;
-- X: 30
-- X: 20
-- X: 10
-- STEP: 1 OPERATOR: SCAN OK: TRUE
-- STEP: 2 OPERATOR: SORT OK: TRUE
-- STEP: 3 OPERATOR: PROJECT OK: TRUE

-- # The times of the statement are the same in each row. They change, so these
-- # tests only check how they compare: the time of the statement includes the
-- # time to plan and the times that it waited for locks, the disk and SLEEP. A
-- # statement that failed also has them. EXPLAIN() didn't run the statement, so
-- # they are NULL.
SELECT x FROM t WHERE x > 10;
SELECT COUNT(DISTINCT statement_time) AS c, MIN(statement_time) >= MIN(plan_time) + MIN(lock_wait_time) + MIN(io_wait_time) + MIN(sleep_time) AS ok, MIN(plan_time) > 0 AS planned, MIN(lock_wait_time) >= 0 AND MIN(io_wait_time) >= 0 AS waited, MIN(sleep_time) = 0 AS not_slept FROM vsql.last_explain;
SELECT x / 0 FROM t;
SELECT DISTINCT statement_time > 0 AS ok, error_code FROM vsql.last_explain;
SELECT DISTINCT statement_time, plan_time, lock_wait_time, io_wait_time, sleep_time, actual_wait_time FROM EXPLAIN('SELECT x FROM t');
-- X: 20
-- X: 30
-- C: 1 OK: TRUE PLANNED: TRUE WAITED: TRUE NOT_SLEPT: TRUE
-- error 22012: division by zero
-- OK: TRUE ERROR_CODE: 22012
-- STATEMENT_TIME: NULL PLAN_TIME: NULL LOCK_WAIT_TIME: NULL IO_WAIT_TIME: NULL SLEEP_TIME: NULL ACTUAL_WAIT_TIME: NULL

-- # The time of SLEEP is in SLEEP_TIME, and in the ACTUAL_WAIT_TIME of the step
-- # that calculated it. ACTUAL_WAIT_TIME is part of ACTUAL_TIME.
SELECT SLEEP(0.02) AS s FROM t WHERE x = 10;
SELECT step, operator, actual_wait_time >= 0.02 AS slept, actual_time >= actual_wait_time AS ok, sleep_time >= 0.02 AS statement_slept, statement_time >= plan_time + lock_wait_time + io_wait_time + sleep_time AS statement_ok FROM vsql.last_explain;
-- S: NULL
-- STEP: 1 OPERATOR: SCAN SLEPT: FALSE OK: TRUE STATEMENT_SLEPT: TRUE STATEMENT_OK: TRUE
-- STEP: 2 OPERATOR: FILTER SLEPT: FALSE OK: TRUE STATEMENT_SLEPT: TRUE STATEMENT_OK: TRUE
-- STEP: 3 OPERATOR: PROJECT SLEPT: TRUE OK: TRUE STATEMENT_SLEPT: TRUE STATEMENT_OK: TRUE
