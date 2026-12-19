/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10, nn range 1 20 nulls 50 index */
/* generate mid 500: id serial primary key, big_id range 1 2000 index, v range 1 50 */
/* generate small 50: id serial primary key, w range 1 10 */

-- # A primary key is read for each value of an IN list, and for each side of
-- # an OR.
SELECT COUNT(*) AS c FROM big WHERE id IN (5, 500, 1500);
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big WHERE id = 5 OR id = 500;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 3
-- STEP: 1 OPERATOR: PK_RANGE R: 3 L: 1 RR: 3
-- STEP: 2 OPERATOR: FILTER R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0
-- C: 2
-- STEP: 1 OPERATOR: PK_RANGE R: 2 L: 1 RR: 2
-- STEP: 2 OPERATOR: FILTER R: 2 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # An index is used for an IN list in the same way. Each row reads its index
-- # entry and the row.
SELECT COUNT(*) AS c FROM big WHERE b IN (1, 2, 3);
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 56
-- STEP: 1 OPERATOR: INDEX_RANGE R: 56 L: 1 RR: 112
-- STEP: 2 OPERATOR: FILTER R: 56 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # An OR of two conditions that each can use a different index reads both
-- # ranges, one after the other (Q202-03).
SELECT COUNT(*) AS c FROM big WHERE b = 42 OR a = 77;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 25
-- STEP: 1 OPERATOR: KEY_UNION R: 25 L: 1 RR: 50
-- STEP: 2 OPERATOR: FILTER R: 25 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # An index has the NULL values, so IS NULL can use it. Now, all rows are
-- # read.
SELECT COUNT(*) AS c FROM big WHERE nn IS NULL;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 973
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: FILTER R: 973 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # When almost all rows are in the range of an index, reading all of the
-- # table is less work. The index reads each row two times (the index entry,
-- # then the row), but a scan reads each row one time. An equality reads few
-- # rows, so it still uses the index. An ORDER BY still uses the index,
-- # because the rows of a scan are not in order, and the FETCH FIRST stops
-- # the index after its rows (Q204-01).
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT COUNT(*) AS c FROM big WHERE b < 99;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big WHERE b < 199;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big WHERE b = 42;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
SELECT b FROM big WHERE b < 199 ORDER BY b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- msg: VACUUM ANALYZE 2579
-- C: 1961
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: FILTER R: 1961 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0
-- C: 2000
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: FILTER R: 2000 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0
-- C: 24
-- STEP: 1 OPERATOR: INDEX_RANGE R: 24 L: 1 RR: 48
-- STEP: 2 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 1 L: 1 RR: 0
-- B: 1
-- B: 1
-- B: 1
-- STEP: 1 OPERATOR: INDEX_RANGE R: 3 L: 1 RR: 6
-- STEP: 2 OPERATOR: FILTER R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: LIMIT R: 3 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 3 L: 1 RR: 0

-- # MIN and MAX of the primary key need only the first and last rows (see
-- # Q402-01).
SELECT MIN(id) AS mn, MAX(id) AS mx FROM big;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- MN: 1 MX: 2000
-- STEP: 1 OPERATOR: PK_RANGE R: 2 L: 1 RR: 2
-- STEP: 2 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 1 L: 1 RR: 0
