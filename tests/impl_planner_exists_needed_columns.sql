/* setup */
CREATE TABLE mixes (path VARCHAR(20) PRIMARY KEY, title VARCHAR(20), notes VARCHAR(5000));
CREATE TABLE listened (id INTEGER PRIMARY KEY, path VARCHAR(20));
INSERT INTO mixes (path, title, notes) VALUES ('m1', 'one', CAST('x' AS CHAR(5000))), ('m2', 'two', CAST('y' AS CHAR(5000))), ('m3', 'three', CAST('z' AS CHAR(5000)));
INSERT INTO listened (id, path) VALUES (1, 'm1'), (2, 'm3'), (3, 'm3');

-- # A correlated EXISTS that uses a hash table (Q103-02) has a column of its
-- # subquery, which is not a column of the query that contains it. Thus, the
-- # table still reads only the columns that the query uses, and not the large
-- # values of NOTES (#2548).
SELECT path, EXISTS (SELECT 1 FROM listened l WHERE l.path = m.path) AS heard FROM mixes m ORDER BY path;
SELECT operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS n FROM mixes m WHERE EXISTS (SELECT 1 FROM listened l WHERE m.path = l.path AND l.id > 1);
SELECT operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(heard) AS n FROM (SELECT m.path, m.notes, EXISTS (SELECT 1 FROM listened l WHERE l.path = m.path) AS heard FROM mixes m) AS v;
SELECT operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
-- PATH: m1 HEARD: TRUE
-- PATH: m2 HEARD: FALSE
-- PATH: m3 HEARD: TRUE
-- OPERATOR: SCAN ACTUAL_PAGES_READ: 11
-- N: 1
-- OPERATOR: SCAN ACTUAL_PAGES_READ: 11
-- N: 3
-- OPERATOR: SCAN ACTUAL_PAGES_READ: 11

-- # A column that the EXISTS or the select list uses is read.
SELECT path, CHAR_LENGTH(notes) AS c, EXISTS (SELECT 1 FROM listened l WHERE l.path = m.path) AS heard FROM mixes m ORDER BY path;
SELECT operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
SELECT path, EXISTS (SELECT 1 FROM listened l WHERE l.path = m.notes) AS heard FROM mixes m ORDER BY path;
SELECT operator, actual_pages_read FROM vsql.last_explain WHERE step = 1;
-- PATH: m1 C: 5000 HEARD: TRUE
-- PATH: m2 C: 5000 HEARD: FALSE
-- PATH: m3 C: 5000 HEARD: TRUE
-- OPERATOR: SCAN ACTUAL_PAGES_READ: 168
-- PATH: m1 HEARD: FALSE
-- PATH: m2 HEARD: FALSE
-- PATH: m3 HEARD: FALSE
-- OPERATOR: SCAN ACTUAL_PAGES_READ: 168
