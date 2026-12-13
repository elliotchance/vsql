/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10, nn range 1 20 nulls 50 index */
/* generate mid 500: id serial primary key, big_id range 1 2000 index, v range 1 50 */
/* generate small 50: id serial primary key, w range 1 10 */

-- # The primary key can be read in reverse order, but the plan sorts the rows.
-- # The sort keeps only the first rows for FETCH FIRST (top-N).
SELECT id FROM big ORDER BY id DESC FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 2000
-- ID: 1999
-- ID: 1998
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: SORT R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 3 L: 1 RR: 0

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

-- # An index that is in the order of ORDER BY can stop after FETCH FIRST.
-- # Now, all of the index and all rows are read.
SELECT b FROM big ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
SELECT id FROM big WHERE b > 50 ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- B: 1
-- B: 1
-- B: 1
-- STEP: 1 OPERATOR: INDEX_RANGE R: 2000 L: 1 RR: 4000
-- STEP: 2 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 3 L: 1 RR: 0
-- ID: 15
-- ID: 332
-- ID: 388
-- STEP: 1 OPERATOR: INDEX_RANGE R: 1060 L: 1 RR: 2120
-- STEP: 2 OPERATOR: FILTER R: 1060 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # A join that reads the left side in the order of ORDER BY is in that order
-- # too, so it can stop after FETCH FIRST. Now, all rows are joined, and the
-- # sort keeps only the first rows.
SELECT mid.id FROM mid JOIN big ON big.id = mid.big_id ORDER BY mid.id FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 OPERATOR: SCAN R: 500 L: 1 RR: 500
-- STEP: 2 OPERATOR: PK_RANGE R: 500 L: 500 RR: 500
-- STEP: 3 OPERATOR: INDEX_NL_JOIN R: 500 L: 1 RR: 0
-- STEP: 4 OPERATOR: SORT R: 3 L: 1 RR: 0
-- STEP: 5 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 6 OPERATOR: PROJECT R: 3 L: 1 RR: 0
