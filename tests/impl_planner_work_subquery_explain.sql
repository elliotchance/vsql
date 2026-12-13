/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10, nn range 1 20 nulls 50 index */
/* generate mid 500: id serial primary key, big_id range 1 2000 index, v range 1 50 */
/* generate small 50: id serial primary key, w range 1 10 */

-- # An IN subquery is a hash lookup of its rows (ACTUAL_HASH_PROBES). An IN
-- # reads the index of its column for each row of the subquery (Q103-04), so
-- # the rows that the subquery reads are in the INDEX_RANGE step. NOT IN reads
-- # all rows, and the rows that the subquery reads are in the FILTER step.
SELECT COUNT(*) AS c FROM mid WHERE big_id IN (SELECT id FROM big WHERE b = 42);
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr, actual_hash_probes AS hp FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM small WHERE id NOT IN (SELECT v FROM mid);
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr, actual_hash_probes AS hp FROM vsql.last_explain;
-- C: 6
-- STEP: 1 OPERATOR: INDEX_RANGE R: 6 RR: 60 HP: 0
-- STEP: 2 OPERATOR: FILTER R: 6 RR: 0 HP: 6
-- STEP: 3 OPERATOR: AGGREGATE R: 1 RR: 0 HP: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 RR: 0 HP: 0
-- C: 0
-- STEP: 1 OPERATOR: SCAN R: 50 RR: 50 HP: 0
-- STEP: 2 OPERATOR: FILTER R: 0 RR: 500 HP: 50
-- STEP: 3 OPERATOR: AGGREGATE R: 1 RR: 0 HP: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 RR: 0 HP: 0

-- # The primary key is read for each row of an IN subquery (Q103-04).
SELECT COUNT(*) AS c FROM big WHERE id IN (SELECT big_id FROM mid WHERE id < 10);
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 9
-- STEP: 1 OPERATOR: PK_RANGE R: 9 L: 1 RR: 18
-- STEP: 2 OPERATOR: FILTER R: 9 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # The work of a correlated subquery is in the FILTER step that evaluates it.
SELECT COUNT(*) AS c FROM small WHERE EXISTS (SELECT 1 FROM big WHERE big.b = small.id);
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 50
-- STEP: 1 OPERATOR: SCAN R: 50 L: 1 RR: 50
-- STEP: 2 OPERATOR: FILTER R: 50 L: 1 RR: 2000
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0
