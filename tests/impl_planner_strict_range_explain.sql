/* setup */
/* generate big 2000: id serial primary key, b range 1 100 index */
CREATE TABLE t (id INT PRIMARY KEY, x INT, s SMALLINT);
INSERT INTO t (id, x, s) VALUES (1, 10, -32768), (2, 20, 0), (3, 30, 32767), (4, NULL, NULL), (5, 20, 0);

-- # A range with < does not read the entries that are equal to its bound. The
-- # range covers the condition, so there is no FILTER step. A read of all of
-- # the table gives the same count.
SELECT COUNT(*) AS c FROM big WHERE b < 99;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big WHERE b < 99 OR id < 0;
-- C: 1977
-- STEP: 1 OPERATOR: INDEX_RANGE R: 1977 RR: 3954
-- STEP: 2 OPERATOR: AGGREGATE R: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 1 RR: 0
-- C: 1977

-- # A range with > starts after the entries that are equal to its bound.
SELECT COUNT(*) AS c FROM big WHERE b > 50;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big WHERE b > 50 OR id < 0;
-- C: 1010
-- STEP: 1 OPERATOR: INDEX_RANGE R: 1010 RR: 2020
-- STEP: 2 OPERATOR: AGGREGATE R: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 1 RR: 0
-- C: 1010

SELECT COUNT(*) AS c FROM big WHERE b > 50 AND b < 52;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big WHERE b = 51;
-- C: 26
-- STEP: 1 OPERATOR: INDEX_RANGE R: 26 RR: 52
-- STEP: 2 OPERATOR: AGGREGATE R: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 1 RR: 0
-- C: 26

-- # The same for the PRIMARY KEY.
SELECT COUNT(*) AS c FROM big WHERE id > 1990;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 10
-- STEP: 1 OPERATOR: PK_RANGE R: 10 RR: 10
-- STEP: 2 OPERATOR: AGGREGATE R: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 1 RR: 0

SELECT COUNT(*) AS c FROM big WHERE id < 11;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 10
-- STEP: 1 OPERATOR: PK_RANGE R: 10 RR: 10
-- STEP: 2 OPERATOR: AGGREGATE R: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 1 RR: 0

-- # A DESC index. NULL is never in the range. A bound that the column cannot
-- # hold exactly is not used for the range, so it is still checked.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x DESC);
SELECT id FROM t WHERE x > 10 AND x < 30 ORDER BY id;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
SELECT id FROM t WHERE x < 20 ORDER BY id;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
SELECT id FROM t WHERE x < 20.5 ORDER BY id;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- ID: 5
-- STEP: 1 OPERATOR: INDEX_RANGE R: 2 RR: 4
-- STEP: 2 OPERATOR: SORT R: 2 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 2 RR: 0
-- ID: 1
-- STEP: 1 OPERATOR: INDEX_RANGE R: 1 RR: 2
-- STEP: 2 OPERATOR: SORT R: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 1 RR: 0
-- ID: 1
-- ID: 2
-- ID: 5
-- STEP: 1 OPERATOR: SCAN R: 5 RR: 5
-- STEP: 2 OPERATOR: FILTER R: 3 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 3 RR: 0

-- # A bound that is the smallest or largest value of the column.
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE s > 32767;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
SELECT id FROM t WHERE s < -32768;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
SELECT id FROM t WHERE s > -32768 AND s < 32767 ORDER BY id;
SELECT step, operator, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- STEP: 1 OPERATOR: INDEX_RANGE R: 0 RR: 0
-- STEP: 2 OPERATOR: PROJECT R: 0 RR: 0
-- STEP: 1 OPERATOR: INDEX_RANGE R: 0 RR: 0
-- STEP: 2 OPERATOR: PROJECT R: 0 RR: 0
-- ID: 2
-- ID: 5
-- STEP: 1 OPERATOR: INDEX_RANGE R: 2 RR: 4
-- STEP: 2 OPERATOR: SORT R: 2 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 2 RR: 0
