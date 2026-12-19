-- # Q202-02: A scan is used instead of an index when reading the index takes
-- # more work (see docs/query-optimizations.rst). Each test runs a query with
-- # the optimization, and again after SET OPTIMIZATIONS DISABLE, to show what
-- # it changes in the plan that runs. The results are the same.
/* setup */
/* generate big 2000: id serial primary key, s range 1 1 index */

-- # Every row has S = 1, so the index reads all 2000 rows, which is more work
-- # than a scan (a read of an index reads each row two times).
/* extensions V004-01 V017-01 */
VACUUM ANALYZE;
SELECT COUNT(*) FROM big WHERE s = 1;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q202-02';
SELECT COUNT(*) FROM big WHERE s = 1;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: VACUUM ANALYZE 905
-- COL1: 2000
-- STEP: 1 DESCRIPTION: Read all of BIG (estimated 2000 rows, cost 3537.6) OPTIMIZATIONS: Q202-02
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S = 1 (estimated 2000 rows, cost 1004.8) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 2 (estimated 1 row, cost 0.2) OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate COL1 from step 3 (estimated 1 row, cost 0.5) OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- COL1: 2000
-- STEP: 1 DESCRIPTION: Read BIG by index BIG_S where S = 1 (estimated 2000 rows, cost 31376.1) OPTIMIZATIONS: Q202-01, Q203-01
-- STEP: 2 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 1 (estimated 1 row, cost 0.2) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2 (estimated 1 row, cost 0.5) OPTIMIZATIONS: NULL

-- # An equality with a value that's outside the range of S has an estimate of
-- # 0 rows after VACUUM ANALYZE, so the index is read.
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT COUNT(*) FROM big WHERE s = 8;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: VACUUM ANALYZE 905
-- COL1: 0
-- STEP: 1 DESCRIPTION: Read BIG by index BIG_S where S = 8 (estimated 0 rows, cost 13.5) OPTIMIZATIONS: Q202-01, Q203-01
-- STEP: 2 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 1 (estimated 1 row, cost 0.2) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2 (estimated 1 row, cost 0.5) OPTIMIZATIONS: NULL

-- # A table with a correlation name has the same choice.
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT COUNT(*) FROM big AS b WHERE b.s = 1;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: VACUUM ANALYZE 905
-- COL1: 2000
-- STEP: 1 DESCRIPTION: Read all of BIG (estimated 2000 rows, cost 3537.6) OPTIMIZATIONS: Q202-02
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as B (estimated 2000 rows, cost 400.7) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where B.S = 1 (estimated 2000 rows, cost 1004.8) OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 3 (estimated 1 row, cost 0.2) OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Calculate COL1 from step 4 (estimated 1 row, cost 0.5) OPTIMIZATIONS: NULL

-- # The preserved side of an outer join has the same choice. The WHERE clause
-- # is applied after the join.
/* extensions V004-01 */
CREATE TABLE u (x INTEGER);
VACUUM ANALYZE;
SELECT COUNT(*) FROM big LEFT JOIN u ON big.id = u.x WHERE big.s = 1;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: VACUUM ANALYZE 906
-- COL1: 2000
-- STEP: 1 DESCRIPTION: Read all of BIG (estimated 2000 rows, cost 3537.6) OPTIMIZATIONS: Q202-02
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where BIG.S = 1 (estimated 2000 rows, cost 1004.8) OPTIMIZATIONS: Q303-01
-- STEP: 3 DESCRIPTION: Read all of U (estimated 0 rows, cost 13.5) OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Build a hash table of step 3 by U.X (estimated 0 rows, cost 0.0) OPTIMIZATIONS: Q301-01
-- STEP: 5 DESCRIPTION: LEFT join step 2 to the hash table of step 4: BIG.ID = U.X (estimated 2000 rows, cost 4631.4) OPTIMIZATIONS: Q301-01
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where BIG.S = 1 (estimated 2000 rows, cost 1004.8) OPTIMIZATIONS: NULL
-- STEP: 7 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 6 (estimated 1 row, cost 0.2) OPTIMIZATIONS: NULL
-- STEP: 8 DESCRIPTION: Calculate COL1 from step 7 (estimated 1 row, cost 0.5) OPTIMIZATIONS: NULL

-- # The preserved side of an outer join with a correlation name has the same
-- # choice.
/* extensions V004-01 */
CREATE TABLE u (x INTEGER);
VACUUM ANALYZE;
SELECT COUNT(*) FROM big AS b LEFT JOIN u ON b.id = u.x WHERE b.s = 1;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: VACUUM ANALYZE 906
-- COL1: 2000
-- STEP: 1 DESCRIPTION: Read all of BIG (estimated 2000 rows, cost 3537.6) OPTIMIZATIONS: Q202-02
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as B (estimated 2000 rows, cost 400.7) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where B.S = 1 (estimated 2000 rows, cost 1004.8) OPTIMIZATIONS: Q303-01
-- STEP: 4 DESCRIPTION: Read all of U (estimated 0 rows, cost 13.5) OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by U.X (estimated 0 rows, cost 0.0) OPTIMIZATIONS: Q301-01
-- STEP: 6 DESCRIPTION: LEFT join step 3 to the hash table of step 5: B.ID = U.X (estimated 2000 rows, cost 4631.4) OPTIMIZATIONS: Q301-01
-- STEP: 7 DESCRIPTION: Keep the rows of step 6 where B.S = 1 (estimated 2000 rows, cost 1004.8) OPTIMIZATIONS: NULL
-- STEP: 8 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 7 (estimated 1 row, cost 0.2) OPTIMIZATIONS: NULL
-- STEP: 9 DESCRIPTION: Calculate COL1 from step 8 (estimated 1 row, cost 0.5) OPTIMIZATIONS: NULL
