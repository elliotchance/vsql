-- # A query with a subquery that has an outer reference reads only the columns
-- # that it uses, and the columns that are the outer references of the
-- # subquery (see Subquery.plan). The pages that it reads are in
-- # impl_planner_subquery_needed_columns_explain.sql.

/* setup */
CREATE TABLE mixes (path VARCHAR(100) NOT NULL PRIMARY KEY, k INT, j INT, notes VARCHAR(10000));
INSERT INTO mixes VALUES ('m1', 1, 2, CAST('x' AS CHAR(5000))), ('m2', 2, 3, CAST('y' AS CHAR(5000))), ('m3', 3, 1, NULL);
CREATE TABLE listened (id INT NOT NULL PRIMARY KEY, path VARCHAR(100), n INT);
INSERT INTO listened VALUES (1, 'm1', 10), (2, 'm1', 20), (3, 'm2', 30);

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
