-- # A query with a subquery that has an outer reference reads only the columns
-- # that it uses (see Subquery.plan). This is important for a large value
-- # (such as NOTES), because vsql reads it from other pages. A table with a
-- # correlation name ("mixes AS m") also reads only these columns.

/* setup */
CREATE TABLE mixes (path VARCHAR(100) NOT NULL PRIMARY KEY, k INT, j INT, notes VARCHAR(10000));
INSERT INTO mixes VALUES ('m1', 1, 2, CAST('x' AS CHAR(5000))), ('m2', 2, 3, CAST('y' AS CHAR(5000))), ('m3', 3, 1, NULL);
CREATE TABLE listened (id INT NOT NULL PRIMARY KEY, path VARCHAR(100), n INT);
INSERT INTO listened VALUES (1, 'm1', 10), (2, 'm1', 20), (3, 'm2', 30);
CREATE VIEW mix_view AS SELECT m.path AS mix_path, m.notes AS mix_notes, (SELECT COUNT(*) FROM listened l WHERE l.path = m.path) AS mix_count FROM mixes AS m;

-- # The large values are not read.
SELECT path, (SELECT COUNT(*) FROM listened l WHERE l.path = m.path) AS c FROM mixes AS m;
SELECT step, operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
-- PATH: m1 C: 2
-- PATH: m2 C: 1
-- PATH: m3 C: 0
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 11

SELECT mix_path, mix_count FROM mix_view;
SELECT step, operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
-- MIX_PATH: m1 MIX_COUNT: 2
-- MIX_PATH: m2 MIX_COUNT: 1
-- MIX_PATH: m3 MIX_COUNT: 0
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 11

SELECT COUNT(*) AS n FROM mixes AS m;
SELECT step, operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
-- N: 3
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 11

-- # The view reads the large values when the query uses them.
SELECT mix_path, CHAR_LENGTH(mix_notes) AS len, mix_count FROM mix_view;
SELECT step, operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
-- MIX_PATH: m1 LEN: 5000 MIX_COUNT: 2
-- MIX_PATH: m2 LEN: 5000 MIX_COUNT: 1
-- MIX_PATH: m3 LEN: NULL MIX_COUNT: 0
-- STEP: 1 OPERATOR: SCAN ACTUAL_PAGES_READ: 117
