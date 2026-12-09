-- # The read of the inner table of a join (a lookup, or a read of all of a
-- # small table for a hash table) reads only the columns that the query uses
-- # (see Plan.read_only_needed_join_columns). This is important for a large
-- # value (such as NOTES), because vsql reads it from other pages.

/* setup */
CREATE TABLE mixes (id INT NOT NULL PRIMARY KEY, size INT, notes VARCHAR(10000));
INSERT INTO mixes VALUES (1, 10, CAST('w' AS CHAR(5000))), (2, 20, CAST('x' AS CHAR(5000))), (3, 30, CAST('y' AS CHAR(5000))), (4, NULL, NULL);
CREATE TABLE few (id INT NOT NULL PRIMARY KEY, mix_id INT);
INSERT INTO few VALUES (1, 1), (2, 2), (3, 4);
/* generate uses 300: id serial primary key, mix_id range 1 4 */

-- # A lookup for each of the few outer rows. Only the second query reads the
-- # large values.
SELECT f.id, m.size FROM few f JOIN mixes m ON m.id = f.mix_id;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
SELECT f.id, CHAR_LENGTH(m.notes) AS n FROM few f JOIN mixes m ON m.id = f.mix_id;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
-- ID: 1 SIZE: 10
-- ID: 2 SIZE: 20
-- ID: 3 SIZE: NULL
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 11
-- STEP: 2 OPERATOR: SUBPLAN ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 18
-- STEP: 4 OPERATOR: SUBPLAN ACTUAL_PAGES_READ: NULL
-- STEP: 5 OPERATOR: INDEX_NL_JOIN ACTUAL_PAGES_READ: 0
-- STEP: 6 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0
-- ID: 1 N: 5000
-- ID: 2 N: 5000
-- ID: 3 N: NULL
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 11
-- STEP: 2 OPERATOR: SUBPLAN ACTUAL_PAGES_READ: 0
-- STEP: 3 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 122
-- STEP: 4 OPERATOR: SUBPLAN ACTUAL_PAGES_READ: NULL
-- STEP: 5 OPERATOR: INDEX_NL_JOIN ACTUAL_PAGES_READ: 0
-- STEP: 6 OPERATOR: PROJECT ACTUAL_PAGES_READ: 0

-- # A hash table of the small table, for many outer rows. The same with and
-- # without a correlation name. The pages that the join reads are in the step
-- # that evaluates the subquery.
SELECT (SELECT SUM(m.size) FROM uses u JOIN mixes m ON m.id = u.mix_id) AS s FROM few WHERE id = 1;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
SELECT (SELECT SUM(mixes.size) FROM uses u JOIN mixes ON mixes.id = u.mix_id) AS s FROM few WHERE id = 1;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
SELECT (SELECT MAX(CHAR_LENGTH(m.notes)) FROM uses u JOIN mixes m ON m.id = u.mix_id) AS n FROM few WHERE id = 1;
SELECT step, operator, actual_pages_read FROM vsql.last_explain;
-- warning 01003: null value eliminated in set function
-- S: 4140
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 6
-- STEP: 2 OPERATOR: PROJECT ACTUAL_PAGES_READ: 113
-- warning 01003: null value eliminated in set function
-- S: 4140
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 6
-- STEP: 2 OPERATOR: PROJECT ACTUAL_PAGES_READ: 113
-- warning 01003: null value eliminated in set function
-- N: 5000
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_PAGES_READ: 6
-- STEP: 2 OPERATOR: PROJECT ACTUAL_PAGES_READ: 272

-- # A column that only the condition of a join, the WHERE clause or ORDER BY
-- # uses is read. A LEFT join has NULLs for the inner columns without a match.
SELECT f.id FROM few f JOIN mixes m ON m.id = f.mix_id AND m.notes LIKE 'x%';
SELECT f.id FROM few f JOIN mixes m ON m.id = f.mix_id WHERE m.notes LIKE 'w%';
SELECT f.id FROM few f JOIN mixes m ON m.id = f.mix_id ORDER BY m.notes DESC;
SELECT f.id, m.size FROM few f LEFT JOIN mixes m ON m.id = f.mix_id + 1 ORDER BY f.id;
-- ID: 2
-- ID: 1
-- ID: 2
-- ID: 1
-- ID: 3
-- ID: 1 SIZE: 20
-- ID: 2 SIZE: 30
-- ID: 3 SIZE: NULL

-- # The joins inside another join, and a join with common columns (USING),
-- # which reads all of the columns.
SELECT f.id, m.size, m2.size AS size2 FROM few f JOIN mixes m ON m.id = f.mix_id JOIN mixes m2 ON m2.id = m.id + 1 ORDER BY f.id;
SELECT id, CHAR_LENGTH(m.notes) AS n FROM few f JOIN mixes m USING (id) ORDER BY id;
-- ID: 1 SIZE: 10 SIZE2: 20
-- ID: 2 SIZE: 20 SIZE2: 30
-- ID: 1 N: 5000
-- ID: 2 N: 5000
-- ID: 3 N: 5000
