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

-- # An exception of the FETCH FIRST or OFFSET is the same.
SELECT x FROM t FETCH FIRST 0 ROWS ONLY;
-- error 2201W: invalid row count in fetch first clause

SELECT x FROM t OFFSET -1 ROWS FETCH FIRST 1 ROW ONLY;
-- error 2201X: invalid row count in result offset clause
