-- # With many outer rows, a join with a PRIMARY KEY lookup first reads the
-- # inner table, and stops when it has more rows than the outer rows (see
-- # JoinOperation.scan_plan). BIG has more rows than MID, so the join uses the
-- # lookup. It stops reading BIG also when BIG has a correlation name. The
-- # rows that a subquery reads are in the step that evaluates it, so the rows
-- # of the first read are in TOTAL.
/* setup */
/* generate big 2000: id serial primary key */
/* generate mid 500: id serial primary key, big_id range 1 2000 index */

SELECT COUNT(*) AS c FROM mid JOIN big ON big.id = mid.big_id;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
VALUES (SELECT COUNT(*) FROM mid JOIN big ON big.id = mid.big_id);
SELECT SUM(actual_rows_read) AS total FROM vsql.last_explain;
-- C: 500
-- STEP: 1 OPERATOR: SCAN R: 500 RR: 500
-- STEP: 2 OPERATOR: PK_RANGE R: 500 RR: 500
-- STEP: 3 OPERATOR: INDEX_NL_JOIN R: 500 RR: 0
-- STEP: 4 OPERATOR: AGGREGATE R: 1 RR: 0
-- STEP: 5 OPERATOR: PROJECT R: 1 RR: 0
-- COL1: 500
-- TOTAL: 2024

SELECT COUNT(*) AS c FROM mid AS m JOIN big AS b ON b.id = m.big_id;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
VALUES (SELECT COUNT(*) FROM mid AS m JOIN big AS b ON b.id = m.big_id);
SELECT SUM(actual_rows_read) AS total FROM vsql.last_explain;
-- C: 500
-- STEP: 1 OPERATOR: SCAN R: 500 RR: 500
-- STEP: 2 OPERATOR: SUBPLAN R: 500 RR: 0
-- STEP: 3 OPERATOR: PK_RANGE R: 500 RR: 500
-- STEP: 4 OPERATOR: SUBPLAN R: NULL RR: NULL
-- STEP: 5 OPERATOR: INDEX_NL_JOIN R: 500 RR: 0
-- STEP: 6 OPERATOR: AGGREGATE R: 1 RR: 0
-- STEP: 7 OPERATOR: PROJECT R: 1 RR: 0
-- COL1: 500
-- TOTAL: 2024
