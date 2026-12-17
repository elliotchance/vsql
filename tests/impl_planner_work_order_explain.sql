/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10, nn range 1 20 nulls 50 index */
/* generate mid 500: id serial primary key, big_id range 1 2000 index, v range 1 50 */
/* generate small 50: id serial primary key, w range 1 10 */

-- # The primary key is read in reverse order, so there is no sort. The scan
-- # stops after the first batch of rows for FETCH FIRST.
SELECT id FROM big ORDER BY id DESC FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 2000
-- ID: 1999
-- ID: 1998
-- STEP: 1 OPERATOR: SCAN R: 1024 L: 1 RR: 1024
-- STEP: 2 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # A sort for FETCH FIRST keeps only the first rows (top-N).
SELECT id FROM big ORDER BY c, id FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 11
-- ID: 17
-- ID: 26
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: SORT R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # OFFSET skips rows after the sort, so the sort keeps OFFSET + FETCH FIRST.
SELECT id FROM big ORDER BY c DESC, id DESC OFFSET 5 ROWS FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 1966
-- ID: 1957
-- ID: 1956
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: SORT R: 8 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # WITH TIES can keep more rows than FETCH FIRST, so the sort reads all rows.
SELECT id FROM big ORDER BY c, id DESC FETCH FIRST 3 ROWS WITH TIES;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 1992
-- ID: 1989
-- ID: 1979
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: SORT R: 2000 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # A percentage is of all of the rows, so the sort reads all rows.
SELECT id FROM big ORDER BY c, id FETCH FIRST 0.1 PERCENT ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 11
-- ID: 17
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: SORT R: 2000 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 2 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 2 L: 1 RR: 0

-- # An index that is in the order of ORDER BY stops after FETCH FIRST.
SELECT b FROM big ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
SELECT id FROM big WHERE b > 50 ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- B: 1
-- B: 1
-- B: 1
-- STEP: 1 OPERATOR: INDEX_RANGE R: 3 L: 1 RR: 6
-- STEP: 2 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 3 L: 1 RR: 0
-- ID: 15
-- ID: 332
-- ID: 388
-- STEP: 1 OPERATOR: INDEX_RANGE R: 3 L: 1 RR: 6
-- STEP: 2 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # A join that reads the left side in the order of ORDER BY is in that order
-- # too, so it stops after FETCH FIRST.
SELECT mid.id FROM mid JOIN big ON big.id = mid.big_id ORDER BY mid.id FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 OPERATOR: SCAN R: 500 L: 1 RR: 500
-- STEP: 2 OPERATOR: PK_RANGE R: 3 L: 3 RR: 3
-- STEP: 3 OPERATOR: INDEX_NL_JOIN R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 5 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # The first sort key is a column of the inner side, so the join is not in
-- # the order of the sort keys, and it sorts all of the joined rows.
SELECT mid.id FROM mid JOIN big ON big.id = mid.big_id ORDER BY big.id, mid.v FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 441
-- ID: 491
-- ID: 94
-- STEP: 1 OPERATOR: SCAN R: 500 L: 1 RR: 500
-- STEP: 2 OPERATOR: PK_RANGE R: 500 L: 500 RR: 500
-- STEP: 3 OPERATOR: INDEX_NL_JOIN R: 500 L: 1 RR: 0
-- STEP: 4 OPERATOR: SORT R: 3 L: 1 RR: 0
-- STEP: 5 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 6 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # An index that is in the order of ORDER BY stops after FETCH FIRST, also
-- # when FETCH FIRST is more than the rows (the last read is empty).
SELECT a FROM big WHERE a > 1990 ORDER BY a FETCH FIRST 5000 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- A: 1991
-- A: 1992
-- A: 1993
-- A: 1994
-- A: 1995
-- A: 1996
-- A: 1997
-- A: 1998
-- A: 1999
-- A: 2000
-- STEP: 1 OPERATOR: INDEX_RANGE R: 10 L: 1 RR: 20
-- STEP: 2 OPERATOR: LIMIT R: 10 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 10 L: 1 RR: 0

-- # The PRIMARY KEY that is in the order of ORDER BY stops after FETCH FIRST.
SELECT id FROM big WHERE id > 0 ORDER BY id FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 OPERATOR: PK_RANGE R: 3 L: 1 RR: 3
-- STEP: 2 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # An error in the operations that stream the rows of a key is returned.
SELECT b FROM big WHERE 1 / (b - 1) > 0 ORDER BY b FETCH FIRST 20 ROWS ONLY;
-- error 22012: division by zero

-- # A key read with no rows still runs the operations after it once.
SELECT b FROM big WHERE b > 100 ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- STEP: 1 OPERATOR: INDEX_RANGE R: 0 L: 1 RR: 0
-- STEP: 2 OPERATOR: LIMIT R: 0 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 0 L: 1 RR: 0

-- # An operation between the key and FETCH FIRST stops the key read when it
-- # has enough rows, and it runs for each batch.
SELECT b FROM big WHERE b > 10 AND c > 0 ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- B: 11
-- B: 11
-- B: 11
-- STEP: 1 OPERATOR: INDEX_RANGE R: 3 L: 1 RR: 6
-- STEP: 2 OPERATOR: FILTER R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # A key read with no rows still runs the operation between it and FETCH
-- # FIRST once.
SELECT b FROM big WHERE b > 100 AND c > 0 ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- STEP: 1 OPERATOR: INDEX_RANGE R: 0 L: 1 RR: 0
-- STEP: 2 OPERATOR: FILTER R: 0 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 0 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 0 L: 1 RR: 0

-- # A filter that is not on the key drops rows after the key reads them, so
-- # the batches grow (3, then 6).
SELECT b FROM big WHERE c > 5 ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- B: 1
-- B: 1
-- B: 1
-- STEP: 1 OPERATOR: INDEX_RANGE R: 9 L: 1 RR: 18
-- STEP: 2 OPERATOR: FILTER R: 4 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # The filter keeps only rows near the end, so the whole range is read, in
-- # batches that grow to 1024.
SELECT b FROM big WHERE CAST(b AS VARCHAR(3)) = '100' ORDER BY b FETCH FIRST 2 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- B: 100
-- B: 100
-- STEP: 1 OPERATOR: INDEX_RANGE R: 2000 L: 1 RR: 4000
-- STEP: 2 OPERATOR: FILTER R: 16 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 2 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 2 L: 1 RR: 0

-- # There are no rows, but there are operations after the key.
SELECT b FROM big WHERE b = 999 ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- STEP: 1 OPERATOR: INDEX_RANGE R: 0 L: 1 RR: 0
-- STEP: 2 OPERATOR: LIMIT R: 0 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 0 L: 1 RR: 0

-- # A reverse key read stops after FETCH FIRST, also when a filter keeps only
-- # some rows (so it reads more than one batch).
SELECT b FROM big WHERE b < 90 AND c = 5 ORDER BY b DESC FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- B: 89
-- B: 88
-- B: 88
-- STEP: 1 OPERATOR: INDEX_RANGE R: 45 L: 1 RR: 90
-- STEP: 2 OPERATOR: FILTER R: 5 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # The outer side of the join can read a key, and the join keeps its order.
SELECT mid.id FROM mid JOIN big ON big.id = mid.big_id WHERE mid.id > 1 ORDER BY mid.id FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 2
-- ID: 3
-- ID: 4
-- STEP: 1 OPERATOR: PK_RANGE R: 499 L: 1 RR: 499
-- STEP: 2 OPERATOR: PK_RANGE R: 3 L: 3 RR: 3
-- STEP: 3 OPERATOR: INDEX_NL_JOIN R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: FILTER R: 3 L: 1 RR: 0
-- STEP: 5 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 6 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # A join with a derived table on the outer side, which has more than a read
-- # and a filter, is sorted.
/* extensions V203-01 */
SELECT m.id FROM (SELECT id, v FROM mid ORDER BY v LIMIT 5) AS m JOIN big ON big.id = m.id ORDER BY m.id FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 15
-- ID: 74
-- ID: 131
-- STEP: 1 OPERATOR: SCAN R: 500 L: 1 RR: 500
-- STEP: 2 OPERATOR: SORT R: 5 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 5 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 5 L: 1 RR: 0
-- STEP: 5 OPERATOR: SUBPLAN R: 5 L: 1 RR: 0
-- STEP: 6 OPERATOR: PK_RANGE R: 5 L: 5 RR: 5
-- STEP: 7 OPERATOR: INDEX_NL_JOIN R: 5 L: 1 RR: 0
-- STEP: 8 OPERATOR: SORT R: 3 L: 1 RR: 0
-- STEP: 9 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 10 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # A join on the outer side of another join has more than a read and a
-- # filter, so the rows are sorted.
SELECT small.id FROM small JOIN mid ON mid.id = small.id JOIN big ON big.id = mid.big_id ORDER BY small.id FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 OPERATOR: SCAN R: 50 L: 1 RR: 50
-- STEP: 2 OPERATOR: PK_RANGE R: 50 L: 50 RR: 50
-- STEP: 3 OPERATOR: INDEX_NL_JOIN R: 50 L: 1 RR: 0
-- STEP: 4 OPERATOR: PK_RANGE R: 50 L: 50 RR: 50
-- STEP: 5 OPERATOR: INDEX_NL_JOIN R: 50 L: 1 RR: 0
-- STEP: 6 OPERATOR: SORT R: 3 L: 1 RR: 0
-- STEP: 7 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 8 OPERATOR: PROJECT R: 3 L: 1 RR: 0
