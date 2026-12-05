-- # A FETCH FIRST right after the WHERE stops the scan of the table when it has
-- # its rows (see LimitOperation.max_rows). Plan.execute_scan reads 1024 rows
-- # at a time, so the table of 4096 rows is four batches, and the scan stops at
-- # the end of a batch.

/* setup */
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1);
INSERT INTO t SELECT x + 1 FROM t;
INSERT INTO t SELECT x + 2 FROM t;
INSERT INTO t SELECT x + 4 FROM t;
INSERT INTO t SELECT x + 8 FROM t;
INSERT INTO t SELECT x + 16 FROM t;
INSERT INTO t SELECT x + 32 FROM t;
INSERT INTO t SELECT x + 64 FROM t;
INSERT INTO t SELECT x + 128 FROM t;
INSERT INTO t SELECT x + 256 FROM t;
INSERT INTO t SELECT x + 512 FROM t;
INSERT INTO t SELECT x + 1024 FROM t;
INSERT INTO t SELECT x + 2048 FROM t;

-- # The first two rows are in the first batch. The rows with X > 1030 start in
-- # the second batch.
SELECT x FROM t FETCH FIRST 2 ROWS ONLY;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
SELECT x FROM t WHERE x > 1030 FETCH FIRST 2 ROWS ONLY;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- X: 1
-- X: 2
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 1024 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: LIMIT ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- X: 1031
-- X: 1032
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 2048 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 1018 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: LIMIT ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1

-- # The rows of OFFSET and FETCH FIRST can be in more than one batch.
SELECT x FROM t OFFSET 1022 ROWS FETCH FIRST 4 ROWS ONLY;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- X: 1023
-- X: 1024
-- X: 1025
-- X: 1026
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 2048 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: LIMIT ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1

-- # Without a FETCH FIRST, or when the rows that it needs are in the last
-- # batch, vsql reads all of the rows.
SELECT x FROM t WHERE x = 5;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
SELECT x FROM t WHERE x > 3000 OFFSET 1000 ROWS FETCH FIRST 1 ROW ONLY;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- X: 5
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4096 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- X: 4001
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4096 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 1096 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: LIMIT ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1

-- # A percentage is of all of the rows, so vsql reads all of them. So does WITH
-- # TIES, but it needs an ORDER BY, which is before the FETCH FIRST.
SELECT x FROM t FETCH FIRST 0.05 PERCENT ROWS ONLY;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
SELECT x FROM t ORDER BY x FETCH FIRST 1 ROW WITH TIES;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- X: 1
-- X: 2
-- X: 3
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4096 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: LIMIT ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- X: 1
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4096 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: SORT ACTUAL_ROWS: 4096 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: LIMIT ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1

-- # An exception of the FETCH FIRST or OFFSET is the same.
SELECT x FROM t FETCH FIRST 0 ROWS ONLY;
-- error 2201W: invalid row count in fetch first clause

SELECT x FROM t OFFSET -1 ROWS FETCH FIRST 1 ROW ONLY;
-- error 2201X: invalid row count in result offset clause
