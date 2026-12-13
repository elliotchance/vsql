/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10, nn range 1 20 nulls 50 index */
/* generate mid 500: id serial primary key, big_id range 1 2000 index, v range 1 50 */
/* generate small 50: id serial primary key, w range 1 10 */

-- # A comma join with a WHERE condition that compares a column of each table
-- # can be planned like a join ON that condition. Now, each row of one table
-- # is joined to each row of the other table, then the WHERE is applied.
SELECT COUNT(*) AS c FROM small, mid WHERE mid.id = small.id;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 50
-- STEP: 1 OPERATOR: SCAN R: 50 L: 1 RR: 50
-- STEP: 2 OPERATOR: SCAN R: 500 L: 1 RR: 500
-- STEP: 3 OPERATOR: NL_JOIN R: 25000 L: 1 RR: 0
-- STEP: 4 OPERATOR: FILTER R: 50 L: 1 RR: 0
-- STEP: 5 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 6 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # The order of the tables in a join is not changed. The first table is read
-- # and the second is looked up for each row, even when the first table is
-- # larger.
SELECT COUNT(*) AS c FROM mid JOIN big ON big.id = mid.big_id;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big JOIN mid ON mid.big_id = big.id;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 500
-- STEP: 1 OPERATOR: SCAN R: 500 L: 1 RR: 500
-- STEP: 2 OPERATOR: PK_RANGE R: 500 L: 500 RR: 500
-- STEP: 3 OPERATOR: INDEX_NL_JOIN R: 500 L: 1 RR: 0
-- STEP: 4 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 5 OPERATOR: PROJECT R: 1 L: 1 RR: 0
-- C: 500
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: INDEX_RANGE R: 500 L: 2000 RR: 1000
-- STEP: 3 OPERATOR: INDEX_NL_JOIN R: 500 L: 1 RR: 0
-- STEP: 4 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 5 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # A WHERE condition on the second table that can use an index does not
-- # change which table is read first.
SELECT COUNT(*) AS c FROM mid JOIN big ON big.id = mid.big_id WHERE big.b = 42;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 6
-- STEP: 1 OPERATOR: INDEX_RANGE R: 6 L: 24 RR: 12
-- STEP: 2 OPERATOR: INDEX_RANGE R: 24 L: 1 RR: 48
-- STEP: 3 OPERATOR: INDEX_NL_JOIN R: 6 L: 1 RR: 0
-- STEP: 4 OPERATOR: FILTER R: 6 L: 1 RR: 0
-- STEP: 5 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 6 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # When a join changes to a hash join as it runs, its lookup step does not
-- # run. Its counts are NULL, and the hash build and join are shown.
SELECT COUNT(*) AS c FROM mid JOIN small ON small.id = mid.v;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 500
-- STEP: 1 OPERATOR: SCAN R: 500 L: 1 RR: 500
-- STEP: 2 OPERATOR: PK_RANGE R: NULL L: NULL RR: NULL
-- STEP: 3 OPERATOR: HASH_BUILD R: 50 L: 1 RR: 0
-- STEP: 4 OPERATOR: HASH_JOIN R: 500 L: 1 RR: 0
-- STEP: 5 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 6 OPERATOR: PROJECT R: 1 L: 1 RR: 0
