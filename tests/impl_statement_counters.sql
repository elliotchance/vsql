-- # The counters of the work of a statement (see StatementCounters). The
-- # counters directive shows them after the rows of each statement. A counter
-- # that is zero is not shown.

/* setup */
CREATE TABLE t1 (id INT PRIMARY KEY, a INT);
CREATE TABLE t2 (b INT, c INT);
INSERT INTO t1 VALUES (1, 10), (2, 20), (3, 30);
INSERT INTO t2 VALUES (1, 100), (2, 200), (4, 400), (5, 500);

-- # A table without a key reads all of its rows. A WHERE counts the rows it
-- # evaluated and the rows it kept, a key counts the rows it read, and ORDER BY
-- # counts the rows it sorted.
/* counters */
SELECT * FROM t2;
SELECT * FROM t2 WHERE b > 1;
SELECT * FROM t1 WHERE id = 2;
SELECT * FROM t2 ORDER BY c DESC FETCH FIRST 1 ROW ONLY;
-- B: 1 C: 100
-- B: 2 C: 200
-- B: 4 C: 400
-- B: 5 C: 500
-- #counters rows_read=4
-- B: 2 C: 200
-- B: 4 C: 400
-- B: 5 C: 500
-- #counters rows_read=4 filtered_rows=4 kept_rows=3
-- ID: 2 A: 20
-- #counters key_rows_read=1
-- B: 5 C: 500
-- #counters rows_read=4 sorted_rows=4

-- # A join counts the pairs of rows it evaluated its condition for. With a key,
-- # it reads only the rows of the inner side that can match.
/* counters */
SELECT * FROM t1 JOIN t2 ON a = c / 10;
SELECT * FROM t2 JOIN t1 ON id = b;
VALUES 1;
-- ID: 1 A: 10 B: 1 C: 100
-- ID: 2 A: 20 B: 2 C: 200
-- #counters rows_read=7 join_pairs=12
-- B: 1 C: 100 ID: 1 A: 10
-- B: 2 C: 200 ID: 2 A: 20
-- #counters rows_read=4 key_rows_read=2 join_pairs=2
-- COL1: 1
-- #counters
