-- # When a step has an estimate from the statistics of a table, its
-- # DESCRIPTION (which the EXPLAIN statement shows) ends with the estimated
-- # rows and cost. It says "guessed" when a part of the rows is a guess
-- # (ESTIMATE_SOURCE is DEFAULT), and has the loops of a step that runs more
-- # than once. ESTIMATE_ERROR of VSQL.LAST_EXPLAIN is how many times more or
-- # fewer rows each loop of the step gave than ESTIMATED_ROWS.

/* setup */
/* generate big 2000: id serial primary key, c range 1 10, s text 10 */
/* generate mid 500: id serial primary key, big_id range 1 2000 index */

-- # Without statistics, there is no estimate.
/* extensions V001-01 */
EXPLAIN SELECT COUNT(*) FROM big WHERE c = 3;
-- STEP: 1 DESCRIPTION: Read all of BIG
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where C = 3
-- STEP: 3 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 2
-- STEP: 4 DESCRIPTION: Calculate COL1 from step 3

/* extensions V001-01 V004-01 V018-01 */
VACUUM ANALYZE;
SET COSTS ROW, LOOP, PAGE_READ, EVALUATION, HASH_PROBE TO 1, SORT_COMPARISON TO 0;
EXPLAIN SELECT COUNT(*) FROM big WHERE c = 3;
EXPLAIN SELECT id FROM big WHERE s LIKE 'a%';
EXPLAIN SELECT COUNT(*) FROM big JOIN mid ON mid.big_id = big.id WHERE big.c = 3;
-- msg: VACUUM ANALYZE 954
-- msg: SET COSTS 6
-- STEP: 1 DESCRIPTION: Read all of BIG (estimated 2000 rows, cost 4675.0)
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where C = 3 (estimated 200 rows, cost 2201.0)
-- STEP: 3 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 2 (estimated 1 row, cost 2.0)
-- STEP: 4 DESCRIPTION: Calculate COL1 from step 3 (estimated 1 row, cost 3.0)
-- STEP: 1 DESCRIPTION: Read all of BIG (estimated 2000 rows, cost 4675.0)
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE 'a%' (guessed 667 rows, cost 2667.7)
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 (guessed 667 rows, cost 1334.3)
-- STEP: 1 DESCRIPTION: Read all of BIG (estimated 2000 rows, cost 4675.0)
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where BIG.C = 3 (estimated 200 rows, cost 2201.0)
-- STEP: 3 DESCRIPTION: Read MID by index MID_BIG_ID where MID.BIG_ID = BIG.ID (estimated 1 row in each of 200 loops, cost 3302.7)
-- STEP: 4 DESCRIPTION: INNER join each row of step 2 to the rows of MID found by index MID_BIG_ID where MID.BIG_ID = BIG.ID (estimated 211 rows, cost 423.8)
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where BIG.C = 3 (estimated 211 rows, cost 423.8)
-- STEP: 6 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 5 (estimated 1 row, cost 2.0)
-- STEP: 7 DESCRIPTION: Calculate COL1 from step 6 (estimated 1 row, cost 3.0)

-- # ESTIMATE_ERROR is 1 for an exact estimate, and NULL without an estimate.
/* extensions V004-01 */
SELECT COUNT(*) AS n FROM big WHERE c = 3;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimate_error AS err FROM vsql.last_explain;
VACUUM ANALYZE;
SELECT COUNT(*) AS n FROM big WHERE c = 3;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimate_error AS err FROM vsql.last_explain;
SELECT COUNT(*) AS n FROM big JOIN mid ON mid.big_id = big.id WHERE big.c = 3;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, actual_loops AS al, estimate_error AS err FROM vsql.last_explain;
-- N: 220
-- STEP: 1 OPERATOR: SCAN ER: NULL AR: 2000 ERR: NULL
-- STEP: 2 OPERATOR: FILTER ER: NULL AR: 220 ERR: NULL
-- STEP: 3 OPERATOR: AGGREGATE ER: 1 AR: 1 ERR: 1e0
-- STEP: 4 OPERATOR: PROJECT ER: 1 AR: 1 ERR: 1e0
-- msg: VACUUM ANALYZE 954
-- N: 220
-- STEP: 1 OPERATOR: SCAN ER: 2000 AR: 2000 ERR: 1e0
-- STEP: 2 OPERATOR: FILTER ER: 200 AR: 220 ERR: 1.1e0
-- STEP: 3 OPERATOR: AGGREGATE ER: 1 AR: 1 ERR: 1e0
-- STEP: 4 OPERATOR: PROJECT ER: 1 AR: 1 ERR: 1e0
-- N: 58
-- STEP: 1 OPERATOR: SCAN ER: 2000 AR: 2000 AL: 1 ERR: 1e0
-- STEP: 2 OPERATOR: FILTER ER: 200 AR: 220 AL: 1 ERR: 1.1e0
-- STEP: 3 OPERATOR: INDEX_RANGE ER: 1 AR: 58 AL: 220 ERR: 1.057082452431e0
-- STEP: 4 OPERATOR: INDEX_NL_JOIN ER: 211 AR: 58 AL: 1 ERR: 3.645111904935e0
-- STEP: 5 OPERATOR: FILTER ER: 211 AR: 58 AL: 1 ERR: 3.645111904935e0
-- STEP: 6 OPERATOR: AGGREGATE ER: 1 AR: 1 AL: 1 ERR: 1e0
-- STEP: 7 OPERATOR: PROJECT ER: 1 AR: 1 AL: 1 ERR: 1e0
