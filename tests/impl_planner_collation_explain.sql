/* setup */
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci PRIMARY KEY, y VARCHAR(10));
INSERT INTO t (x, y) VALUES ('a', 'a'), ('B', 'B');

-- # A key of a column with a collation holds the folded value, so a
-- # comparison with the same collation (or with no collation) uses it.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE x = 'A';
SELECT * FROM t WHERE x = 'A';
EXPLAIN SELECT * FROM t WHERE x = 'A' COLLATE ucs_basic_ci;
-- STEP: 1 DESCRIPTION: Read T by its primary key where X = 'A'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'A'
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
-- X: a Y: a
-- STEP: 1 DESCRIPTION: Read T by its primary key where X = 'A' COLLATE "INFORMATION_SCHEMA"."UCS_BASIC_CI"
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'A' COLLATE "INFORMATION_SCHEMA"."UCS_BASIC_CI"
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

-- # A comparison with a different collation cannot use the key, so it reads
-- # all of the rows.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE x COLLATE ucs_basic = 'B';
SELECT * FROM t WHERE x COLLATE ucs_basic = 'B';
SELECT * FROM t WHERE x COLLATE ucs_basic = 'b';
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X COLLATE "INFORMATION_SCHEMA"."UCS_BASIC" = 'B'
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
-- X: B Y: B

-- # An index of a column without a collation is not used for a comparison
-- # with a collation.
/* extensions V001-01 V002-01 */
CREATE INDEX t_y ON t (y);
EXPLAIN SELECT * FROM t WHERE y = 'A';
EXPLAIN SELECT * FROM t WHERE y COLLATE ucs_basic_ci = 'A';
SELECT * FROM t WHERE y COLLATE ucs_basic_ci = 'A';
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_Y where Y = 'A'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'A'
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y COLLATE "INFORMATION_SCHEMA"."UCS_BASIC_CI" = 'A'
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
-- X: a Y: a

-- # An explicit collation of the value is the collation of the comparison
-- # (9.15), so a key of a different collation is not used.
/* extensions V001-01 V002-01 */
CREATE INDEX t_y ON t (y);
EXPLAIN SELECT * FROM t WHERE x = 'B' COLLATE ucs_basic;
EXPLAIN SELECT * FROM t WHERE y = 'A' COLLATE ucs_basic_ci;
SELECT * FROM t WHERE y = 'A' COLLATE ucs_basic_ci;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'B' COLLATE "INFORMATION_SCHEMA"."UCS_BASIC"
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'A' COLLATE "INFORMATION_SCHEMA"."UCS_BASIC_CI"
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
-- X: a Y: a

-- # So is the collation of a CAST.
/* extensions V001-01 V002-01 V303-02 */
CREATE INDEX t_y ON t (y);
EXPLAIN SELECT * FROM t WHERE y = CAST('A' AS VARCHAR(10) COLLATE ucs_basic_ci);
SELECT * FROM t WHERE y = CAST('A' AS VARCHAR(10) COLLATE ucs_basic_ci);
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'A'
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
-- X: a Y: a

-- # The SQL-session collation is used for a comparison without a COLLATE, so
-- # only a key of the same collation can be used.
/* extensions V001-01 */
SET COLLATION 'ucs_basic';
EXPLAIN SELECT * FROM t WHERE x = 'A';
SET COLLATION 'ucs_basic_ci';
EXPLAIN SELECT * FROM t WHERE x = 'A';
-- msg: SET COLLATION
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'A'
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
-- msg: SET COLLATION
-- STEP: 1 DESCRIPTION: Read T by its primary key where X = 'A'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'A'
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2

-- # EXPLAIN shows COLLATION FOR as it is written.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE COLLATION FOR (y) <> y;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where COLLATION FOR (Y) <> Y
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
