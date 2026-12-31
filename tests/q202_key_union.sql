-- # Q202-03: An OR reads the rows of a key for each of its sides, without
-- # duplicate rows (see docs/query-optimizations.rst). Each test runs a query
-- # with the optimization, and again after SET OPTIMIZATIONS DISABLE, to show
-- # what it changes in the plan that runs. The results are the same.
/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10 */

-- # Each side of the OR uses its own index, and the WHERE clause checks each
-- # row again. A row that both sides read is there one time.
/* extensions V017-01 */
SELECT COUNT(*) FROM big WHERE b = 42 OR a = 77;
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT COUNT(*) FROM big WHERE b = 42 OR a = 77 OR b = 42;
SET OPTIMIZATIONS DISABLE 'Q202-03';
SELECT COUNT(*) FROM big WHERE b = 42 OR a = 77;
SELECT step, description, optimizations FROM vsql.last_explain;
-- COL1: 25
-- STEP: 1 DESCRIPTION: Read BIG by index BIG_B where B = 42, then by index BIG_A where A = 77, without a row that was already read OPTIMIZATIONS: Q202-01, Q202-03
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 42 OR A = 77 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 2 OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate COL1 from step 3 OPTIMIZATIONS: NULL
-- COL1: 25
-- msg: SET OPTIMIZATIONS 1
-- COL1: 25
-- STEP: 1 DESCRIPTION: Read all of BIG OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 42 OR A = 77 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 2 OPTIMIZATIONS: NULL
-- STEP: 4 DESCRIPTION: Calculate COL1 from step 3 OPTIMIZATIONS: NULL

-- # A side can use the PRIMARY KEY, and a side with AND uses the key of one of
-- # its parts. The OR can be a part of an AND, in parentheses.
SELECT id FROM big WHERE id = 5 OR b = 42 AND c = 3 ORDER BY id FETCH FIRST 3 ROWS ONLY;
SELECT step, operator, optimizations FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) FROM big WHERE c = 3 AND (id < 10 OR a = 77);
SELECT step, operator, optimizations FROM vsql.last_explain WHERE step = 1;
-- ID: 5
-- ID: 366
-- ID: 1343
-- STEP: 1 OPERATOR: KEY_UNION OPTIMIZATIONS: Q201-01, Q202-01, Q202-03
-- COL1: 3
-- STEP: 1 OPERATOR: KEY_UNION OPTIMIZATIONS: Q201-01, Q202-01, Q202-03

-- # A key of all of the WHERE clause is used instead, and a side without a key
-- # reads all of the rows. So does a NOT of the OR, and an IS TRUE (or the
-- # others) of it.
SELECT COUNT(*) FROM big WHERE id = 5 AND (b = 42 OR a = 77);
SELECT step, operator FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) FROM big WHERE b = 42 OR c = 7;
SELECT step, operator FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) FROM big WHERE NOT (b = 42 OR a = 77);
SELECT step, operator FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) FROM big WHERE (b = 42 OR a = 77) IS TRUE;
SELECT step, operator FROM vsql.last_explain WHERE step = 1;
-- COL1: 0
-- STEP: 1 OPERATOR: PK_RANGE
-- COL1: 214
-- STEP: 1 OPERATOR: SCAN
-- COL1: 1975
-- STEP: 1 OPERATOR: SCAN
-- COL1: 25
-- STEP: 1 OPERATOR: SCAN

-- # After VACUUM ANALYZE, b > 10 has most of the rows of BIG. Reading the
-- # index for it (and the other side) is more work than reading all of the
-- # rows (see Q202-02).
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT COUNT(*) FROM big WHERE b > 10 OR a = 77;
SELECT step, operator FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) FROM big WHERE b = 42 OR a = 77;
SELECT step, operator, estimated_rows FROM vsql.last_explain WHERE step <= 2;
SELECT COUNT(*) FROM big WHERE (b = 42 OR a = 77) AND NOT (a = 77);
SELECT step, operator, estimated_rows FROM vsql.last_explain WHERE step <= 2;
-- msg: VACUUM ANALYZE 1843
-- COL1: 1789
-- STEP: 1 OPERATOR: SCAN
-- COL1: 25
-- STEP: 1 OPERATOR: KEY_UNION ESTIMATED_ROWS: 21
-- STEP: 2 OPERATOR: FILTER ESTIMATED_ROWS: 21
-- COL1: 24
-- STEP: 1 OPERATOR: KEY_UNION ESTIMATED_ROWS: 21
-- STEP: 2 OPERATOR: FILTER ESTIMATED_ROWS: 21

-- # UPDATE and DELETE change each row one time.
UPDATE big SET c = 0 WHERE b = 42 OR a = 77;
DELETE FROM big WHERE a = 77 OR c = 0 AND b = 42;
SELECT COUNT(*) FROM big WHERE c = 0;
-- msg: UPDATE 25
-- msg: DELETE 25
-- COL1: 0
