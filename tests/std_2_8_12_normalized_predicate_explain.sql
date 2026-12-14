/* setup */
CREATE TABLE t (x VARCHAR(10));

-- # The normal form of IS NORMALIZED is NFC if it does not have one.
/* extensions V001-01 */
EXPLAIN SELECT x FROM t WHERE x IS NORMALIZED AND x IS NOT NFD NORMALIZED;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IS NFC NORMALIZED AND X IS NOT NFD NORMALIZED
-- STEP: 3 DESCRIPTION: Calculate X from step 2
