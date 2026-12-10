-- # A query with a subquery that has an outer reference reads only the columns
-- # that it uses, and the columns that are the outer references of the
-- # subquery (see Subquery.plan). This is important for a large value (such as
-- # NOTES), because vsql reads it from other pages. A table with a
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

-- # An outer reference that only the subquery uses is read, in each part of
-- # the subquery.
SELECT path, (SELECT COUNT(*) FROM listened l WHERE l.id = m.k) AS c FROM mixes AS m;
-- PATH: m1 C: 1
-- PATH: m2 C: 1
-- PATH: m3 C: 1

SELECT path, (SELECT COUNT(*) FROM listened l WHERE l.id = m.k AND l.n > 0) AS c FROM mixes m;
-- PATH: m1 C: 1
-- PATH: m2 C: 1
-- PATH: m3 C: 1

SELECT path, (SELECT MAX(l.n + m.k) FROM listened l) AS c FROM mixes m;
-- PATH: m1 C: 31
-- PATH: m2 C: 32
-- PATH: m3 C: 33

SELECT path, (SELECT l.n FROM listened l ORDER BY ABS(l.n - m.k * 10), l.n FETCH FIRST 1 ROW ONLY) AS c FROM mixes m;
-- PATH: m1 C: 10
-- PATH: m2 C: 20
-- PATH: m3 C: 30

SELECT path, (SELECT COUNT(*) FROM listened l JOIN mixes m2 ON m2.path = l.path AND m2.j = m.j) AS c FROM mixes m;
-- PATH: m1 C: 2
-- PATH: m2 C: 1
-- PATH: m3 C: 0

SELECT path, (SELECT COUNT(*) FROM listened l WHERE l.n > (SELECT MIN(l2.n) FROM listened l2 WHERE l2.id = m.j)) AS c FROM mixes m;
-- PATH: m1 C: 1
-- PATH: m2 C: 0
-- PATH: m3 C: 2

SELECT path FROM mixes m WHERE EXISTS (SELECT 1 FROM listened l WHERE l.id = m.j AND l.n > 10);
-- PATH: m1
-- PATH: m2

/* extensions V202-02 V202-03 */
SELECT path FROM mixes m WHERE (SELECT COUNT(*) FROM listened l WHERE l.path = m.path) > 0 ORDER BY (SELECT MAX(l.n) FROM listened l WHERE l.id = m.k);
-- PATH: m1
-- PATH: m2

-- # The same with a view.
CREATE VIEW mix_view2 AS SELECT m.path AS mix_path, (SELECT COUNT(*) FROM listened l WHERE l.id = m.k) AS mix_k_count, (SELECT SUM(l.n) FROM listened l WHERE l.id <= m.j) AS mix_j_total FROM mixes AS m;
SELECT mix_path, mix_j_total FROM mix_view2;
SELECT mix_path, mix_k_count FROM mix_view2;
-- msg: CREATE VIEW 1
-- MIX_PATH: m1 MIX_J_TOTAL: 30
-- MIX_PATH: m2 MIX_J_TOTAL: 60
-- MIX_PATH: m3 MIX_J_TOTAL: 10
-- MIX_PATH: m1 MIX_K_COUNT: 1
-- MIX_PATH: m2 MIX_K_COUNT: 1
-- MIX_PATH: m3 MIX_K_COUNT: 1
