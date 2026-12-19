-- # The ESTIMATED_ columns of EXPLAIN() and VSQL.LAST_EXPLAIN are the loops,
-- # work and cost that the planner expects of each step, from the statistics
-- # that VACUUM ANALYZE (V004-01) collects. Like the ACTUAL_ columns, they are
-- # for all of the loops of the step, so that they can be compared.

/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10 */
/* generate mid 500: id serial primary key, big_id range 1 2000 index, v range 1 50 */
/* generate small 50: id serial primary key, w range 1 10 */

-- # Without statistics, the work is NULL. A step runs one time, unless it is
-- # the inner side of a join that finds its rows with a key. Then it runs one
-- # time for each row of the outer side, which is NULL here.
SELECT step, operator, estimated_loops AS l, estimated_rows_read AS rr, estimated_pages_read AS pr, estimated_evaluations AS ev, estimated_hash_probes AS hp, estimated_cost AS cost FROM EXPLAIN('SELECT w FROM small WHERE w = 3');
SELECT step, operator, estimated_loops AS l, estimated_rows_read AS rr FROM EXPLAIN('SELECT COUNT(*) FROM small JOIN mid ON mid.id = small.id');
-- STEP: 1 OPERATOR: SCAN L: 1 RR: NULL PR: NULL EV: NULL HP: NULL COST: NULL
-- STEP: 2 OPERATOR: FILTER L: 1 RR: NULL PR: NULL EV: NULL HP: NULL COST: NULL
-- STEP: 3 OPERATOR: PROJECT L: 1 RR: NULL PR: NULL EV: NULL HP: NULL COST: NULL
-- STEP: 1 OPERATOR: SCAN L: 1 RR: NULL
-- STEP: 2 OPERATOR: PK_RANGE L: NULL RR: NULL
-- STEP: 3 OPERATOR: INDEX_NL_JOIN L: 1 RR: NULL
-- STEP: 4 OPERATOR: AGGREGATE L: 1 RR: 0
-- STEP: 5 OPERATOR: PROJECT L: 1 RR: 0

-- # A scan reads every row, and its leaf pages and the pages above them. A
-- # filter calculates its condition one time for each row. With a weight of 1
-- # for each kind of work (a row read is always 1), the cost is the sum of
-- # the rows, loops and work.
/* extensions V004-01 V018-01 */
VACUUM ANALYZE;
SET COSTS ROW, LOOP, PAGE_READ, EVALUATION, HASH_PROBE TO 1, SORT_COMPARISON TO 0;
SELECT w FROM small WHERE w = 3;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_rows_read AS err, actual_rows_read AS arr, estimated_pages_read AS epr, actual_pages_read AS apr, estimated_evaluations AS eev, actual_evaluations AS aev FROM vsql.last_explain;
SELECT w FROM small WHERE w = 3 AND id < 20;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_loops AS el, actual_loops AS al, estimated_rows_read AS err, actual_rows_read AS arr, estimated_pages_read AS epr, actual_pages_read AS apr, estimated_evaluations AS eev, actual_evaluations AS aev, estimated_cost AS ec, actual_cost AS ac FROM vsql.last_explain;
SELECT step, operator, estimated_rows_read AS rr, estimated_evaluations AS ev, estimated_cost AS cost FROM EXPLAIN('SELECT * FROM (VALUES 1, 2) AS t (x) UNION ALL SELECT w FROM small');
-- msg: VACUUM ANALYZE 2138
-- msg: SET COSTS 6
-- W: 3
-- W: 3
-- W: 3
-- W: 3
-- W: 3
-- STEP: 1 OPERATOR: SCAN ER: 50 AR: 50 ERR: 50 ARR: 50 EPR: 19 APR: 32 EEV: 0 AEV: 0
-- STEP: 2 OPERATOR: FILTER ER: 5 AR: 5 ERR: 0 ARR: 0 EPR: 0 APR: 0 EEV: 50 AEV: 50
-- STEP: 3 OPERATOR: PROJECT ER: 5 AR: 5 ERR: 0 ARR: 0 EPR: 0 APR: 0 EEV: 5 AEV: 5
-- W: 3
-- STEP: 1 OPERATOR: PK_RANGE ER: 19 AR: 19 EL: 1 AL: 1 ERR: 19 ARR: 19 EPR: 12 APR: 20 EEV: 0 AEV: 0 EC: 51.775510204082e0 AC: 59e0
-- STEP: 2 OPERATOR: FILTER ER: 2 AR: 1 EL: 1 AL: 1 ERR: 0 ARR: 0 EPR: 0 APR: 0 EEV: 19 AEV: 19 EC: 22.326530612245e0 AC: 21e0
-- STEP: 3 OPERATOR: PROJECT ER: 2 AR: 1 EL: 1 AL: 1 ERR: 0 ARR: 0 EPR: 0 APR: 0 EEV: 2 AEV: 1 EC: 4.877551020408e0 AC: 3e0
-- STEP: 1 OPERATOR: VALUES RR: 0 EV: 0 COST: 3e0
-- STEP: 2 OPERATOR: SUBPLAN RR: 0 EV: 0 COST: 3e0
-- STEP: 3 OPERATOR: PROJECT RR: 0 EV: 2 COST: 5e0
-- STEP: 4 OPERATOR: SCAN RR: 50 EV: 0 COST: 120e0
-- STEP: 5 OPERATOR: PROJECT RR: 0 EV: 50 COST: 101e0
-- STEP: 6 OPERATOR: UNION RR: 0 EV: 0 COST: 53e0

-- # A primary key reads only the rows of its range. An index reads its entry of
-- # each row and then the row, and an OR can read a key for each side.
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT COUNT(*) AS c FROM big WHERE id BETWEEN 100 AND 199;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_rows_read AS err, actual_rows_read AS arr, estimated_pages_read AS epr, actual_pages_read AS apr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big WHERE b = 42;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_rows_read AS err, actual_rows_read AS arr, estimated_pages_read AS epr, actual_pages_read AS apr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big WHERE b = 42 OR a = 77;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_rows_read AS err, actual_rows_read AS arr, estimated_pages_read AS epr, actual_pages_read AS apr FROM vsql.last_explain;
-- msg: VACUUM ANALYZE 2138
-- C: 100
-- STEP: 1 OPERATOR: PK_RANGE ER: 99 AR: 100 ERR: 99 ARR: 100 EPR: 41 APR: 55
-- STEP: 2 OPERATOR: AGGREGATE ER: 1 AR: 1 ERR: 0 ARR: 0 EPR: 0 APR: 0
-- STEP: 3 OPERATOR: PROJECT ER: 1 AR: 1 ERR: 0 ARR: 0 EPR: 0 APR: 0
-- C: 24
-- STEP: 1 OPERATOR: INDEX_RANGE ER: 20 AR: 24 ERR: 40 ARR: 48 EPR: 147 APR: 214
-- STEP: 2 OPERATOR: AGGREGATE ER: 1 AR: 1 ERR: 0 ARR: 0 EPR: 0 APR: 0
-- STEP: 3 OPERATOR: PROJECT ER: 1 AR: 1 ERR: 0 ARR: 0 EPR: 0 APR: 0
-- C: 25
-- STEP: 1 OPERATOR: KEY_UNION ER: 21 AR: 25 ERR: 42 ARR: 50 EPR: 161 APR: 237
-- STEP: 2 OPERATOR: FILTER ER: 1 AR: 25 ERR: 0 ARR: 0 EPR: 0 APR: 0
-- STEP: 3 OPERATOR: AGGREGATE ER: 1 AR: 1 ERR: 0 ARR: 0 EPR: 0 APR: 0
-- STEP: 4 OPERATOR: PROJECT ER: 1 AR: 1 ERR: 0 ARR: 0 EPR: 0 APR: 0

-- # A sort, a GROUP BY and DISTINCT calculate their keys for each row, and a
-- # GROUP BY and DISTINCT look for each row in a hash table.
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT c, COUNT(*) AS n FROM big GROUP BY c ORDER BY c FETCH FIRST 2 ROWS ONLY;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_evaluations AS eev, actual_evaluations AS aev, estimated_hash_probes AS ehp, actual_hash_probes AS ahp FROM vsql.last_explain;
SELECT DISTINCT v FROM mid ORDER BY v DESC FETCH FIRST 1 ROW ONLY;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_evaluations AS eev, actual_evaluations AS aev, estimated_hash_probes AS ehp, actual_hash_probes AS ahp FROM vsql.last_explain;
-- msg: VACUUM ANALYZE 2138
-- C: 1 N: 206
-- C: 2 N: 212
-- STEP: 1 OPERATOR: SCAN ER: 2000 AR: 2000 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 2 OPERATOR: HASH_AGGREGATE ER: 10 AR: 10 EEV: 2000 AEV: 2010 EHP: 2000 AHP: 2000
-- STEP: 3 OPERATOR: SORT ER: 10 AR: 2 EEV: 10 AEV: 10 EHP: 0 AHP: 0
-- STEP: 4 OPERATOR: LIMIT ER: 2 AR: 2 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 5 OPERATOR: PROJECT ER: 2 AR: 2 EEV: 4 AEV: 4 EHP: 0 AHP: 0
-- V: 50
-- STEP: 1 OPERATOR: SCAN ER: 500 AR: 500 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 2 OPERATOR: DISTINCT ER: 500 AR: 50 EEV: 500 AEV: 500 EHP: 500 AHP: 500
-- STEP: 3 OPERATOR: SORT ER: 500 AR: 1 EEV: 500 AEV: 50 EHP: 0 AHP: 0
-- STEP: 4 OPERATOR: LIMIT ER: 1 AR: 1 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 5 OPERATOR: PROJECT ER: 1 AR: 1 EEV: 1 AEV: 1 EHP: 0 AHP: 0

-- # The inner side of a join that finds its rows with a key runs one time for
-- # each row of the outer side.
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT COUNT(*) AS c FROM big JOIN mid ON mid.big_id = big.id WHERE big.c = 3;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_loops AS el, actual_loops AS al, estimated_rows_read AS err, actual_rows_read AS arr, estimated_evaluations AS eev, actual_evaluations AS aev FROM vsql.last_explain;
-- msg: VACUUM ANALYZE 2138
-- C: 52
-- STEP: 1 OPERATOR: SCAN ER: 2000 AR: 2000 EL: 1 AL: 1 ERR: 2000 ARR: 2000 EEV: 0 AEV: 0
-- STEP: 2 OPERATOR: FILTER ER: 200 AR: 195 EL: 1 AL: 1 ERR: 0 ARR: 0 EEV: 2000 AEV: 2000
-- STEP: 3 OPERATOR: INDEX_RANGE ER: 1 AR: 52 EL: 200 AL: 195 ERR: 423 ARR: 104 EEV: 0 AEV: 0
-- STEP: 4 OPERATOR: INDEX_NL_JOIN ER: 211 AR: 52 EL: 1 AL: 1 ERR: 0 ARR: 0 EEV: 211 AEV: 52
-- STEP: 5 OPERATOR: FILTER ER: 211 AR: 52 EL: 1 AL: 1 ERR: 0 ARR: 0 EEV: 211 AEV: 52
-- STEP: 6 OPERATOR: AGGREGATE ER: 1 AR: 1 EL: 1 AL: 1 ERR: 0 ARR: 0 EEV: 0 AEV: 0
-- STEP: 7 OPERATOR: PROJECT ER: 1 AR: 1 EL: 1 AL: 1 ERR: 0 ARR: 0 EEV: 1 AEV: 1

-- # A hash join calculates the keys of each row of both sides. The hash table
-- # is of the side with fewer rows, and each row of the other side looks for
-- # its keys in it. A join without "=" calculates its
-- # condition for each pair of rows.
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT COUNT(*) AS c FROM small JOIN mid ON mid.v = small.w;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_evaluations AS eev, actual_evaluations AS aev, estimated_hash_probes AS ehp, actual_hash_probes AS ahp FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM mid LEFT JOIN small ON small.w = mid.v;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_evaluations AS eev, actual_evaluations AS aev, estimated_hash_probes AS ehp, actual_hash_probes AS ahp FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM small JOIN mid ON mid.v < small.w;
SELECT step, operator, estimated_rows AS er, actual_rows AS ar, estimated_evaluations AS eev, actual_evaluations AS aev FROM vsql.last_explain;
-- msg: VACUUM ANALYZE 2138
-- C: 504
-- STEP: 1 OPERATOR: SCAN ER: 50 AR: 50 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 2 OPERATOR: SCAN ER: 500 AR: 500 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 3 OPERATOR: HASH_BUILD ER: 500 AR: 50 EEV: 550 AEV: 550 EHP: 500 AHP: 500
-- STEP: 4 OPERATOR: HASH_JOIN ER: 500 AR: 504 EEV: 500 AEV: 504 EHP: 0 AHP: 0
-- STEP: 5 OPERATOR: AGGREGATE ER: 1 AR: 1 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 6 OPERATOR: PROJECT ER: 1 AR: 1 EEV: 1 AEV: 1 EHP: 0 AHP: 0
-- C: 905
-- STEP: 1 OPERATOR: SCAN ER: 500 AR: 500 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 2 OPERATOR: SCAN ER: 50 AR: 50 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 3 OPERATOR: HASH_BUILD ER: 50 AR: 50 EEV: 50 AEV: 50 EHP: 0 AHP: 0
-- STEP: 4 OPERATOR: HASH_JOIN ER: 500 AR: 905 EEV: 1000 AEV: 1004 EHP: 500 AHP: 500
-- STEP: 5 OPERATOR: AGGREGATE ER: 1 AR: 1 EEV: 0 AEV: 0 EHP: 0 AHP: 0
-- STEP: 6 OPERATOR: PROJECT ER: 1 AR: 1 EEV: 1 AEV: 1 EHP: 0 AHP: 0
-- C: 2594
-- STEP: 1 OPERATOR: SCAN ER: 50 AR: 50 EEV: 0 AEV: 0
-- STEP: 2 OPERATOR: SCAN ER: 500 AR: 500 EEV: 0 AEV: 0
-- STEP: 3 OPERATOR: NL_JOIN ER: 8333 AR: 2594 EEV: 25000 AEV: 25000
-- STEP: 4 OPERATOR: AGGREGATE ER: 1 AR: 1 EEV: 0 AEV: 0
-- STEP: 5 OPERATOR: PROJECT ER: 1 AR: 1 EEV: 1 AEV: 1
