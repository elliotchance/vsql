/* setup */
/* generate big 2000: id serial primary key, b range 1 100 index, c range 1 10, nn range 1 20 nulls 50 index */

-- # An ORDER BY that is the reverse order of the PRIMARY KEY reads the table in
-- # reverse order, without a sort. FETCH FIRST stops the scan after the first
-- # batch of rows.
SELECT id FROM big ORDER BY id DESC FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, description, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 2000
-- ID: 1999
-- ID: 1998
-- STEP: 1 OPERATOR: SCAN DESCRIPTION: Read all of BIG in reverse order R: 1024 RR: 1024
-- STEP: 2 OPERATOR: LIMIT DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 1 R: 3 RR: 0
-- STEP: 3 OPERATOR: PROJECT DESCRIPTION: Calculate ID from step 2 R: 3 RR: 0

-- # A range of the PRIMARY KEY is also read in reverse order.
SELECT id FROM big WHERE id BETWEEN 10 AND 20 ORDER BY id DESC FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, description, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 20
-- ID: 19
-- ID: 18
-- STEP: 1 OPERATOR: PK_RANGE DESCRIPTION: Read BIG by its primary key in reverse order where ID >= 10 AND ID <= 20 R: 11 RR: 11
-- STEP: 2 OPERATOR: LIMIT DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 1 R: 3 RR: 0
-- STEP: 3 OPERATOR: PROJECT DESCRIPTION: Calculate ID from step 2 R: 3 RR: 0

-- # An index is read in reverse order. The NULLs are first in the index, so they
-- # are last for DESC (NULLS LAST is the default for DESC).
SELECT nn FROM big ORDER BY nn DESC FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, description, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
SELECT nn FROM big ORDER BY nn DESC NULLS LAST FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, description, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- NN: 20
-- NN: 20
-- NN: 20
-- STEP: 1 OPERATOR: INDEX_RANGE DESCRIPTION: Read BIG by index BIG_NN in reverse order R: 2000 RR: 4000
-- STEP: 2 OPERATOR: LIMIT DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 1 R: 3 RR: 0
-- STEP: 3 OPERATOR: PROJECT DESCRIPTION: Calculate NN from step 2 R: 3 RR: 0
-- NN: 20
-- NN: 20
-- NN: 20
-- STEP: 1 OPERATOR: INDEX_RANGE DESCRIPTION: Read BIG by index BIG_NN in reverse order R: 2000 RR: 4000
-- STEP: 2 OPERATOR: LIMIT DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 1 R: 3 RR: 0
-- STEP: 3 OPERATOR: PROJECT DESCRIPTION: Calculate NN from step 2 R: 3 RR: 0

-- # NULLS FIRST is not the reverse order of the index, so the rows are sorted.
SELECT nn FROM big ORDER BY nn DESC NULLS FIRST FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, description, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- NN: NULL
-- NN: NULL
-- NN: NULL
-- STEP: 1 OPERATOR: SCAN DESCRIPTION: Read all of BIG R: 2000 RR: 2000
-- STEP: 2 OPERATOR: SORT DESCRIPTION: Sort the rows of step 1 by NN DESC NULLS FIRST R: 3 RR: 0
-- STEP: 3 OPERATOR: LIMIT DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 2 R: 3 RR: 0
-- STEP: 4 OPERATOR: PROJECT DESCRIPTION: Calculate NN from step 3 R: 3 RR: 0

-- # A sort key that is not in the reverse order of the key needs a sort.
SELECT id FROM big ORDER BY c DESC, id DESC FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, description, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 1974
-- ID: 1971
-- ID: 1954
-- STEP: 1 OPERATOR: SCAN DESCRIPTION: Read all of BIG R: 2000 RR: 2000
-- STEP: 2 OPERATOR: SORT DESCRIPTION: Sort the rows of step 1 by C DESC, ID DESC R: 3 RR: 0
-- STEP: 3 OPERATOR: LIMIT DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 2 R: 3 RR: 0
-- STEP: 4 OPERATOR: PROJECT DESCRIPTION: Calculate ID from step 3 R: 3 RR: 0

-- # An index with a DESC column is read in reverse order when each sort key has
-- # the other direction.
/* extensions V002-01 */
CREATE INDEX big_c_b ON big (c DESC, b);
SELECT c, b FROM big ORDER BY c, b DESC FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, description, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
SELECT c, b FROM big ORDER BY c, b FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, description, actual_rows AS r, actual_rows_read AS rr FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- C: 1 B: 100
-- C: 1 B: 98
-- C: 1 B: 97
-- STEP: 1 OPERATOR: INDEX_RANGE DESCRIPTION: Read BIG by index BIG_C_B in reverse order R: 2000 RR: 4000
-- STEP: 2 OPERATOR: LIMIT DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 1 R: 3 RR: 0
-- STEP: 3 OPERATOR: PROJECT DESCRIPTION: Calculate C, B from step 2 R: 3 RR: 0
-- C: 1 B: 1
-- C: 1 B: 1
-- C: 1 B: 1
-- STEP: 1 OPERATOR: SCAN DESCRIPTION: Read all of BIG R: 2000 RR: 2000
-- STEP: 2 OPERATOR: SORT DESCRIPTION: Sort the rows of step 1 by C ASC, B ASC R: 3 RR: 0
-- STEP: 3 OPERATOR: LIMIT DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 2 R: 3 RR: 0
-- STEP: 4 OPERATOR: PROJECT DESCRIPTION: Calculate C, B from step 3 R: 3 RR: 0
