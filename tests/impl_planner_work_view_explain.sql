/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10, nn range 1 20 nulls 50 index */
/* generate mid 500: id serial primary key, big_id range 1 2000 index, v range 1 50 */
/* generate small 50: id serial primary key, w range 1 10 */
CREATE VIEW vbig AS SELECT * FROM big;

-- # A WHERE condition on a view or a derived table is also used to read its
-- # table, such as by its primary key (see
-- # impl_planner_view_where_key_explain.sql).
SELECT COUNT(*) AS c FROM vbig WHERE id = 5;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM (SELECT * FROM big) AS x WHERE x.b = 42;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 1
-- STEP: 1 OPERATOR: PK_RANGE R: 1 L: 1 RR: 1
-- STEP: 2 OPERATOR: PROJECT R: 1 L: 1 RR: 0
-- STEP: 3 OPERATOR: SUBPLAN R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: FILTER R: 1 L: 1 RR: 0
-- STEP: 5 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 6 OPERATOR: PROJECT R: 1 L: 1 RR: 0
-- C: 24
-- STEP: 1 OPERATOR: INDEX_RANGE R: 24 L: 1 RR: 48
-- STEP: 2 OPERATOR: PROJECT R: 24 L: 1 RR: 0
-- STEP: 3 OPERATOR: SUBPLAN R: 24 L: 1 RR: 0
-- STEP: 4 OPERATOR: FILTER R: 24 L: 1 RR: 0
-- STEP: 5 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 6 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # A join with a view reads all of the view first.
SELECT COUNT(*) AS c FROM vbig JOIN mid ON mid.big_id = vbig.id;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 500
-- STEP: 1 OPERATOR: SCAN R: 2000 L: 1 RR: 2000
-- STEP: 2 OPERATOR: PROJECT R: 2000 L: 1 RR: 0
-- STEP: 3 OPERATOR: SUBPLAN R: 2000 L: 1 RR: 0
-- STEP: 4 OPERATOR: INDEX_RANGE R: 500 L: 2000 RR: 1000
-- STEP: 5 OPERATOR: INDEX_NL_JOIN R: 500 L: 1 RR: 0
-- STEP: 6 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 7 OPERATOR: PROJECT R: 1 L: 1 RR: 0
