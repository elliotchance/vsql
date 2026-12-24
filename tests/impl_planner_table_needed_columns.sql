-- # A table that is read all at one time, because no step after it is streamed
-- # (such as a GROUP BY or an aggregate function right after it), reads only
-- # the columns that the query uses (see Plan.read_only_needed_columns). This
-- # is important for a large value (such as NOTES), because vsql reads it from
-- # other pages.

/* setup */
CREATE TABLE mixes (path VARCHAR(100) NOT NULL PRIMARY KEY, grp VARCHAR(10) NOT NULL, size INT, notes VARCHAR(10000));
INSERT INTO mixes VALUES ('m1', 'a', 10, CAST('x' AS CHAR(5000))), ('m2', 'a', 20, CAST('y' AS CHAR(5000))), ('m3', 'b', 30, CAST('z' AS CHAR(5000))), ('m4', 'b', NULL, NULL);

SELECT COUNT(*) AS n FROM mixes;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
-- N: 4
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 15
-- STEP: 2 OPERATOR: AGGREGATE ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0

SELECT grp, SUM(size) AS total FROM mixes GROUP BY grp ORDER BY grp;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
-- warning 01003: null value eliminated in set function
-- GRP: a TOTAL: 30
-- GRP: b TOTAL: 30
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 15
-- STEP: 2 OPERATOR: HASH_AGGREGATE ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: SORT ACTUAL_PAGES_READ: 0
-- STEP: 4 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0

-- # A WHERE before the aggregate is streamed, and the table also reads only
-- # the columns that the WHERE and the aggregate use (#2520).
SELECT COUNT(*) AS n FROM mixes WHERE notes IS NOT NULL;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
SELECT COUNT(*) AS n FROM mixes WHERE size > 10;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
-- N: 3
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 15
-- STEP: 2 OPERATOR: FILTER ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: AGGREGATE ACTUAL_PAGES_READ: 0
-- STEP: 4 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0
-- N: 2
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 15
-- STEP: 2 OPERATOR: FILTER ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: AGGREGATE ACTUAL_PAGES_READ: 0
-- STEP: 4 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0

-- # IS [NOT] NULL of a column uses only the NULL flag of its large value, which
-- # is in the row. vsql reads the large value when the query also uses the
-- # value of the column (#2520).
SELECT COUNT(*) AS n FROM mixes WHERE notes IS NOT NULL AND CHAR_LENGTH(notes) > 1;
SELECT step, operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
SELECT path, notes IS NULL AS no_notes FROM mixes WHERE (size, notes) IS NOT NULL ORDER BY path;
SELECT step, operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
SELECT path, CHAR_LENGTH(notes) AS c FROM mixes WHERE notes IS NULL OR notes IS NOT NULL ORDER BY path;
SELECT step, operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
-- N: 3
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 172
-- PATH: m1 NO_NOTES: FALSE
-- PATH: m2 NO_NOTES: FALSE
-- PATH: m3 NO_NOTES: FALSE
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 15
-- PATH: m1 C: 5000
-- PATH: m2 C: 5000
-- PATH: m3 C: 5000
-- PATH: m4 C: NULL
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 172

-- # The large values are read when the query uses them.
SELECT MAX(CHAR_LENGTH(notes)) AS longest FROM mixes;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
-- warning 01003: null value eliminated in set function
-- LONGEST: 5000
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 172
-- STEP: 2 OPERATOR: AGGREGATE ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0

-- # A column that is not read is NULL in the row, so the aggregate functions
-- # must not see it as a value.
SELECT COUNT(*) AS n, COUNT(size) AS sizes, SUM(size) AS total FROM mixes;
-- warning 01003: null value eliminated in set function
-- N: 4 SIZES: 3 TOTAL: 60
