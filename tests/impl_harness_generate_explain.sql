/* setup */
/* generate g 1000: id serial primary key, u unique, r range 5 9, s skew 90, t text 20, nn range 1 10 nulls 25 index */

-- # primary key and index are used by a plan.
/* extensions V001-01 */
EXPLAIN SELECT id FROM g WHERE id = 3;
EXPLAIN SELECT id FROM g WHERE nn = 2;
-- STEP: 1 DESCRIPTION: Read G by its primary key where ID = 3
-- STEP: 2 DESCRIPTION: Calculate ID from step 1
-- STEP: 1 DESCRIPTION: Read G by index G_NN where NN = 2
-- STEP: 2 DESCRIPTION: Calculate ID from step 1
