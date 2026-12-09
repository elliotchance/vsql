-- # A read by a key (a PRIMARY KEY or an index) reads only the columns that
-- # the query uses (see Plan.read_only_needed_columns). This is important for
-- # a large value (such as NOTES), because vsql reads it from other pages.

/* setup */
CREATE TABLE mixes (path VARCHAR(100) NOT NULL PRIMARY KEY, grp VARCHAR(10) NOT NULL, size INT, notes VARCHAR(10000), UNIQUE (grp, path));
INSERT INTO mixes VALUES ('m1', 'a', 10, CAST('x' AS CHAR(5000))), ('m2', 'a', 20, CAST('y' AS CHAR(5000))), ('m3', 'b', 30, CAST('z' AS CHAR(5000))), ('m4', 'b', NULL, NULL);
CREATE TABLE grps (name VARCHAR(10) NOT NULL PRIMARY KEY);
INSERT INTO grps VALUES ('a'), ('b'), ('c');

-- # The large values are read only when the query uses them.
SELECT size FROM mixes WHERE path = 'm1';
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
SELECT CHAR_LENGTH(notes) AS n FROM mixes WHERE path = 'm1';
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
-- SIZE: 10
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 11
-- STEP: 2 OPERATOR: FILTER ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0
-- N: 5000
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 62
-- STEP: 2 OPERATOR: FILTER ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0

-- # The same for an index, with a correlation name, and in a subquery that
-- # uses a column of the outer query (an outer reference).
SELECT m.path, m.size FROM mixes AS m WHERE m.grp = 'a';
SELECT g.name, (SELECT SUM(m.size) FROM mixes m WHERE m.grp = g.name) AS total, (SELECT MAX(CHAR_LENGTH(m.notes)) FROM mixes m WHERE m.grp = g.name) AS longest FROM grps g;
-- PATH: m1 SIZE: 10
-- PATH: m2 SIZE: 20
-- warning 01003: null value eliminated in set function
-- warning 01003: null value eliminated in set function
-- NAME: a TOTAL: 30 LONGEST: 5000
-- NAME: b TOTAL: 30 LONGEST: 5000
-- NAME: c TOTAL: NULL LONGEST: NULL

-- # The pages read for the correlation name, and for the subqueries (in the
-- # select list). Only the second subquery reads the large value.
SELECT m.size FROM mixes AS m WHERE m.path = 'm1';
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
SELECT (SELECT SUM(m.size) FROM mixes m WHERE m.path = 'm' || CAST(CHAR_LENGTH(g.name) AS VARCHAR(5))) AS total FROM grps g WHERE g.name = 'a';
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
SELECT (SELECT MAX(CHAR_LENGTH(m.notes)) FROM mixes m WHERE m.path = 'm' || CAST(CHAR_LENGTH(g.name) AS VARCHAR(5))) AS longest FROM grps g WHERE g.name = 'a';
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
-- SIZE: 10
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 11
-- STEP: 2 OPERATOR: SUBPLAN ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: FILTER ACTUAL_PAGES_READ: 0
-- STEP: 4 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0
-- TOTAL: 10
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 6
-- STEP: 2 OPERATOR: SUBPLAN ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: FILTER ACTUAL_PAGES_READ: 0
-- STEP: 4 OPERATOR: PROJECT ACTUAL_PAGES_READ: 11
-- LONGEST: 5000
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 6
-- STEP: 2 OPERATOR: SUBPLAN ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: FILTER ACTUAL_PAGES_READ: 0
-- STEP: 4 OPERATOR: PROJECT ACTUAL_PAGES_READ: 62

-- # A column that only the WHERE clause, ORDER BY, GROUP BY or an aggregate
-- # function uses is read.
SELECT path FROM mixes WHERE grp = 'a' AND notes LIKE 'y%';
SELECT path FROM mixes WHERE grp = 'b' ORDER BY size DESC;
SELECT COUNT(*) AS c FROM mixes WHERE grp = 'b' GROUP BY notes;
SELECT COUNT(notes) AS c FROM mixes WHERE grp = 'b';
-- PATH: m2
-- PATH: m3
-- PATH: m4
-- C: 1
-- C: 1
-- warning 01003: null value eliminated in set function
-- C: 1
