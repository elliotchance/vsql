/* setup */
/* generate big 2000: id serial primary key, b range 1 100 index */
/* generate small 50: id serial primary key, w range 1 10 */

-- # The plan of an UPDATE has no step for the SET. Thus, the work of a
-- # subquery in the SET is in the last step of the plan.
UPDATE small SET w = (SELECT COUNT(*) FROM big WHERE big.b = small.id) WHERE id < 5;
SELECT step, operator, actual_rows_read AS rr, actual_evaluations AS e FROM vsql.last_explain;
-- msg: UPDATE 4
-- STEP: 1 OPERATOR: PK_RANGE RR: 4 E: 0
-- STEP: 2 OPERATOR: FILTER RR: 136 E: 76

-- # A SET without a subquery adds no work to the step.
UPDATE small SET w = w + 1 WHERE id < 5;
SELECT step, operator, actual_rows_read AS rr, actual_evaluations AS e FROM vsql.last_explain;
-- msg: UPDATE 4
-- STEP: 1 OPERATOR: PK_RANGE RR: 4 E: 0
-- STEP: 2 OPERATOR: FILTER RR: 0 E: 4

-- # The work of a subquery in the WHERE is in the FILTER step, as for a query.
UPDATE small SET w = 1 WHERE EXISTS (SELECT 1 FROM big WHERE big.b = small.id AND big.id > 1990);
SELECT step, operator, actual_rows_read AS rr, actual_evaluations AS e FROM vsql.last_explain;
-- msg: UPDATE 6
-- STEP: 1 OPERATOR: SCAN RR: 50 E: 0
-- STEP: 2 OPERATOR: FILTER RR: 10 E: 60
