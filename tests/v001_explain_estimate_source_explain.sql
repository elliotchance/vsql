-- # ESTIMATE_SOURCE of EXPLAIN() and VSQL.LAST_EXPLAIN is where the
-- # ESTIMATED_ROWS of a step come from: STATISTICS, or DEFAULT when the planner
-- # had to guess part of them (such as for a condition that the statistics
-- # can't estimate). A step that uses the rows of a guess is also a guess. It's
-- # NULL without an estimate.

/* setup */
/* generate big 2000: id serial primary key, b range 1 100 index, s text 10 */
CREATE TABLE flags (id INT PRIMARY KEY, f BOOLEAN);
INSERT INTO flags VALUES (1, TRUE), (2, FALSE), (3, TRUE);

SELECT step, operator, estimated_rows AS r, estimate_source AS src FROM EXPLAIN('SELECT id FROM big WHERE b = 3');
-- STEP: 1 OPERATOR: INDEX_RANGE R: NULL SRC: NULL
-- STEP: 2 OPERATOR: PROJECT R: NULL SRC: NULL

/* extensions V004-01 */
VACUUM ANALYZE;
SELECT step, operator, estimated_rows AS r, estimate_source AS src FROM EXPLAIN('SELECT id FROM big WHERE b = 3');
SELECT step, operator, estimated_rows AS r, estimate_source AS src FROM EXPLAIN('SELECT id FROM big WHERE s LIKE ''a%''');
SELECT step, operator, estimated_rows AS r, estimate_source AS src FROM EXPLAIN('SELECT id FROM flags WHERE f');
SELECT step, operator, estimated_rows AS r, estimate_source AS src FROM EXPLAIN('SELECT COUNT(*) FROM big WHERE s > ''m''');
-- msg: VACUUM ANALYZE 1218
-- STEP: 1 OPERATOR: INDEX_RANGE R: 20 SRC: STATISTICS
-- STEP: 2 OPERATOR: PROJECT R: 20 SRC: STATISTICS
-- STEP: 1 OPERATOR: SCAN R: 2000 SRC: STATISTICS
-- STEP: 2 OPERATOR: FILTER R: 667 SRC: DEFAULT
-- STEP: 3 OPERATOR: PROJECT R: 667 SRC: DEFAULT
-- STEP: 1 OPERATOR: SCAN R: 3 SRC: STATISTICS
-- STEP: 2 OPERATOR: FILTER R: 1 SRC: DEFAULT
-- STEP: 3 OPERATOR: PROJECT R: 1 SRC: DEFAULT
-- STEP: 1 OPERATOR: SCAN R: 2000 SRC: STATISTICS
-- STEP: 2 OPERATOR: FILTER R: 667 SRC: DEFAULT
-- STEP: 3 OPERATOR: AGGREGATE R: 1 SRC: DEFAULT
-- STEP: 4 OPERATOR: PROJECT R: 1 SRC: DEFAULT
