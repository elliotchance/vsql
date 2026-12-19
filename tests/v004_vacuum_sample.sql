-- # VACUUM ANALYZE (V004-01) with TABLESAMPLE SYSTEM collects the statistics
-- # of each table from only some of its leaf pages. The rows, NULLs and
-- # distinct values are estimated for all of the pages. It does not calculate
-- # the space of the objects, so VSQL.LAST_VACUUM_ANALYZE has no rows.

/* setup */
CREATE TABLE t (id INT PRIMARY KEY, n INT, s VARCHAR(10), u INT);
INSERT INTO t WITH RECURSIVE g (x) AS (VALUES (1) UNION ALL SELECT x + 1 FROM g WHERE x < 1000) SELECT x, MOD(x, 20), CASE WHEN MOD(x, 4) = 0 THEN NULL ELSE 'v' || CAST(MOD(x, 5) AS VARCHAR(5)) END, x FROM g;
CREATE TABLE other (id INT PRIMARY KEY);
INSERT INTO other WITH RECURSIVE g (x) AS (VALUES (1) UNION ALL SELECT x + 1 FROM g WHERE x < 300) SELECT x FROM g;

-- # 100 percent reads each leaf page, so the statistics are the same as
-- # VACUUM ANALYZE without TABLESAMPLE.
/* page_size 256 */
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE n = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE s IS NULL') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u < 101') WHERE step = 2;
VACUUM ANALYZE TABLESAMPLE SYSTEM (100);
SELECT COUNT(*) AS c FROM vsql.last_vacuum_analyze;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE n = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE s IS NULL') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u < 101') WHERE step = 2;
-- msg: VACUUM ANALYZE 399
-- R: 1000
-- R: 50
-- R: 250
-- R: 1
-- R: 100
-- msg: VACUUM ANALYZE 395
-- C: 0
-- R: 1000
-- R: 50
-- R: 250
-- R: 1
-- R: 100

-- # A smaller sample reads fewer pages, and the estimates are close. The
-- # distinct values of a unique column (U) are estimated from the values that
-- # are only one time in the sample. 0 percent reads only the first and the
-- # last page, which also have the rows of other objects.
/* page_size 256 */
/* extensions V004-01 */
VACUUM ANALYZE ON TABLE t TABLESAMPLE SYSTEM (20);
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE n = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE s IS NULL') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u < 101') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM other') WHERE step = 1;
VACUUM ANALYZE ON TABLE t TABLESAMPLE SYSTEM (0);
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u < 101') WHERE step = 2;
VACUUM ANALYZE TABLESAMPLE SYSTEM (5.5) TIMEOUT 60;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM other') WHERE step = 1;
-- msg: VACUUM ANALYZE 68
-- R: 992
-- R: 50
-- R: 280
-- R: 2
-- R: 99
-- R: NULL
-- msg: VACUUM ANALYZE 2
-- R: 668
-- R: 67
-- msg: VACUUM ANALYZE 25
-- R: 969
-- R: 244

-- # TIMEOUT stops it before the next page, and the tables that it did not
-- # read all of the sample of keep their statistics.
/* page_size 256 */
/* extensions V004-01 */
VACUUM ANALYZE;
DELETE FROM t WHERE id > 500;
VACUUM ANALYZE TABLESAMPLE SYSTEM (50) TIMEOUT 0;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
-- msg: VACUUM ANALYZE 399
-- msg: DELETE 500
-- msg: VACUUM ANALYZE 0
-- R: 1000

-- # Only VACUUM ANALYZE can have TABLESAMPLE, and only SYSTEM, with a percent
-- # that is not more than 100.
VACUUM TABLESAMPLE SYSTEM (10);
VACUUM ANALYZE TABLESAMPLE SYSTEM (100.5);
VACUUM ANALYZE TABLESAMPLE BERNOULLI (10);
VACUUM ANALYZE TABLESAMPLE SYSTEM (10) TABLESAMPLE SYSTEM (20);
-- error 42601: syntax error: only VACUUM ANALYZE can have TABLESAMPLE
-- error 22023: invalid parameter value: TABLESAMPLE SYSTEM must be from 0 to 100 percent
-- error 42601: syntax error: unexpected BERNOULLI at line 1, column 28 near "VACUUM ANALYZE TABLESAMPLE BERNOULLI (", expecting SYSTEM
-- error 42601: syntax error: VACUUM TABLESAMPLE is given more than once
