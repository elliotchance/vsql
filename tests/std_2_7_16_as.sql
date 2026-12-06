/* setup */
CREATE TABLE t1 (x INT);
INSERT INTO t1 (x) VALUES (0);

-- # AS names a result column (Syntax Rules, 19.a). Like any other identifier,
-- # an unquoted name is folded to upper case and a quoted one keeps its case.
/* extensions V001-01 */
EXPLAIN SELECT 1 AS bob FROM t1;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate BOB from step 1

SELECT 1 AS bob FROM t1;
-- BOB: 1

/* extensions V001-01 */
EXPLAIN SELECT 1 AS "Bob" FROM t1;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate "Bob" from step 1

SELECT 1 AS "Bob" FROM t1;
-- Bob: 1

-- # An expression can be named too, as can more than one column, and the AS
-- # keyword is optional.
SELECT 'foo' || 'bar' AS Str FROM t1;
SELECT 1 + 2 AS total1, 3 + 4 AS total2 FROM t1;
SELECT 1 + 2 total FROM t1;
-- STR: foobar
-- TOTAL1: 3 TOTAL2: 7
-- TOTAL: 3
