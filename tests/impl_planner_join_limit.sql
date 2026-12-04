-- # A FETCH FIRST after a join stops the join when it has its rows (see
-- # JoinOperation.execute_limited). The join evaluates its condition for each
-- # row of t2 (3 rows) for one row of t1 (4 rows) at a time.

/* setup */
CREATE TABLE t1 (a INT);
CREATE TABLE t2 (b INT, c INT);
CREATE TABLE u1 (x INT, p INT);
CREATE TABLE u2 (x INT, q INT);
INSERT INTO t1 VALUES (1), (2), (3), (4);
INSERT INTO t2 VALUES (1, 10), (2, 20), (4, 40);
INSERT INTO u1 VALUES (1, 1), (2, 2), (3, 3);
INSERT INTO u2 VALUES (2, 20), (3, 30);

-- # The first row of t1 makes 3 rows, which is enough for FETCH FIRST 2 ROWS.
-- # OFFSET 3 ROWS needs the rows of the second row of t1 too. Without a FETCH
-- # FIRST, all of the 12 pairs are joined.
/* counters */
SELECT * FROM t1 JOIN t2 ON a < c FETCH FIRST 2 ROWS ONLY;
SELECT * FROM t1 JOIN t2 ON a < c OFFSET 3 ROWS FETCH FIRST 2 ROWS ONLY;
SELECT * FROM t1 JOIN t2 ON a < c;
-- A: 1 B: 1 C: 10
-- A: 1 B: 2 C: 20
-- COUNTERS: rows_read=7 join_pairs=3
-- A: 2 B: 1 C: 10
-- A: 2 B: 2 C: 20
-- COUNTERS: rows_read=7 join_pairs=6
-- A: 1 B: 1 C: 10
-- A: 1 B: 2 C: 20
-- A: 1 B: 4 C: 40
-- A: 2 B: 1 C: 10
-- A: 2 B: 2 C: 20
-- A: 2 B: 4 C: 40
-- A: 3 B: 1 C: 10
-- A: 3 B: 2 C: 20
-- A: 3 B: 4 C: 40
-- A: 4 B: 1 C: 10
-- A: 4 B: 2 C: 20
-- A: 4 B: 4 C: 40
-- COUNTERS: rows_read=7 join_pairs=12

-- # The WHERE and the select list are applied to the joined rows of each row of
-- # t1, so only the rows that pass the WHERE count. The WHERE also removes the
-- # rows of t2 before the join, so each row of t1 joins only 1 row.
/* counters */
SELECT a * 100 AS z FROM t1 JOIN t2 ON a < c WHERE c = 40 FETCH FIRST 2 ROWS ONLY;
-- Z: 100
-- Z: 200
-- COUNTERS: rows_read=7 join_pairs=2 filtered_rows=5 kept_rows=3

-- # A row of t1 that matches no row of a LEFT join is NULL-extended, which is
-- # also a row.
/* counters */
SELECT * FROM t1 LEFT JOIN t2 ON a = b FETCH FIRST 2 ROWS ONLY;
SELECT * FROM t1 LEFT JOIN t2 ON a = b + 100 FETCH FIRST 2 ROWS ONLY;
-- A: 1 B: 1 C: 10
-- A: 2 B: 2 C: 20
-- COUNTERS: rows_read=7 join_pairs=2
-- A: 1 B: NULL C: NULL
-- A: 2 B: NULL C: NULL
-- COUNTERS: rows_read=7 join_pairs=6

-- # A FULL join adds the rows of t2 that matched no row after the rows of t1.
/* counters */
SELECT * FROM t1 FULL JOIN t2 ON a + 100 = b FETCH FIRST 6 ROWS ONLY;
-- A: 1 B: NULL C: NULL
-- A: 2 B: NULL C: NULL
-- A: 3 B: NULL C: NULL
-- A: 4 B: NULL C: NULL
-- A: NULL B: 1 C: 10
-- A: NULL B: 2 C: 20
-- COUNTERS: rows_read=7 join_pairs=12

-- # The common column of a named columns join is set before the WHERE. The
-- # first row of u1 (X = 1) is NULL-extended, and the WHERE removes it.
/* counters */
SELECT * FROM u1 FULL JOIN u2 USING (x) WHERE x > 1 FETCH FIRST 1 ROW ONLY;
-- X: 2 P: 2 Q: 20
-- COUNTERS: rows_read=5 join_pairs=1 filtered_rows=2 kept_rows=1
