-- # VACUUM ANALYZE (V004-01) with SAMPLE collects the statistics
-- # of each table from only some of its leaf pages. The rows, NULLs and
-- # distinct values are estimated for all of the pages. It does not calculate
-- # the space of the objects, so VSQL.LAST_VACUUM_ANALYZE has no rows.

/* setup */
CREATE TABLE t (id INT PRIMARY KEY, n INT, s VARCHAR(10), u INT);
INSERT INTO t WITH RECURSIVE g (x) AS (VALUES (1) UNION ALL SELECT x + 1 FROM g WHERE x < 1000) SELECT x, MOD(x, 20), CASE WHEN MOD(x, 4) = 0 THEN NULL ELSE 'v' || CAST(MOD(x, 5) AS VARCHAR(5)) END, x FROM g;
CREATE TABLE other (id INT PRIMARY KEY);
INSERT INTO other WITH RECURSIVE g (x) AS (VALUES (1) UNION ALL SELECT x + 1 FROM g WHERE x < 300) SELECT x FROM g;

-- # 100 percent reads each leaf page, so the statistics are the same as
-- # VACUUM ANALYZE without SAMPLE.
/* page_size 256 */
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE n = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE s IS NULL') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u < 101') WHERE step = 2;
VACUUM ANALYZE SAMPLE 100 PERCENT;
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
VACUUM ANALYZE ON TABLE t SAMPLE 20 PERCENT;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE n = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE s IS NULL') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u = 3') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u < 101') WHERE step = 2;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM other') WHERE step = 1;
VACUUM ANALYZE ON TABLE t SAMPLE 0 PERCENT;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t WHERE u < 101') WHERE step = 2;
VACUUM ANALYZE SAMPLE 5.5 PERCENT TIMEOUT 60;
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
VACUUM ANALYZE SAMPLE 50 PERCENT TIMEOUT 0;
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM t') WHERE step = 1;
-- msg: VACUUM ANALYZE 399
-- msg: DELETE 500
-- msg: VACUUM ANALYZE 0
-- R: 1000

-- # Only VACUUM ANALYZE can have SAMPLE, with a percent
-- # that is not more than 100.
VACUUM SAMPLE 10 PERCENT;
VACUUM ANALYZE SAMPLE 100.5 PERCENT;
VACUUM ANALYZE SAMPLE 10;
VACUUM ANALYZE SAMPLE 10 PERCENT SAMPLE 20 PERCENT;
-- error 42601: syntax error: only VACUUM ANALYZE can have SAMPLE
-- error 22023: invalid parameter value: SAMPLE must be from 0 to 100 PERCENT
-- error 42601: syntax error: unexpected end of statement at line 1, column 25 near "VACUUM ANALYZE SAMPLE 10", expecting "." or E or PERCENT
-- error 42601: syntax error: VACUUM SAMPLE is given more than once
