/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10 */
CREATE TABLE pair (x INT NOT NULL, y INT NOT NULL, z INT, PRIMARY KEY (x, y));
INSERT INTO pair (x, y, z) VALUES (1, 1, 10), (1, 2, 20), (2, 1, 30), (2, 2, 40), (3, 3, 50);

-- # An OR of = on the same column of the primary key reads a range for each
-- # value, the same as an IN list.
SELECT COUNT(*) AS c FROM big WHERE id = 5 OR id = 500;
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 2
-- STEP: 1 OPERATOR: PK_RANGE R: 2 L: 1 RR: 2
-- STEP: 2 OPERATOR: FILTER R: 2 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # The same for an index. Each side can also be an IN list, or an OR in
-- # parentheses.
SELECT COUNT(*) AS c FROM big WHERE b = 1 OR b IN (2, 3);
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
SELECT COUNT(*) AS c FROM big WHERE b = 1 OR (b = 2 OR b = 3);
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 56
-- STEP: 1 OPERATOR: INDEX_RANGE R: 56 L: 1 RR: 112
-- STEP: 2 OPERATOR: FILTER R: 56 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0
-- C: 56
-- STEP: 1 OPERATOR: INDEX_RANGE R: 56 L: 1 RR: 112
-- STEP: 2 OPERATOR: FILTER R: 56 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # An OR in parentheses can be one part of an AND.
SELECT COUNT(*) AS c FROM big WHERE c > 0 AND (id = 10 OR id = 20 OR id = 25);
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- C: 3
-- STEP: 1 OPERATOR: PK_RANGE R: 3 L: 1 RR: 3
-- STEP: 2 OPERATOR: FILTER R: 3 L: 1 RR: 0
-- STEP: 3 OPERATOR: AGGREGATE R: 1 L: 1 RR: 0
-- STEP: 4 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # The OR can be on a later column of the key, after a column with =.
SELECT z FROM pair WHERE x = 2 AND (y = 1 OR y = 2) ORDER BY z;
SELECT operator, actual_rows AS r FROM vsql.last_explain WHERE step = 1;
-- Z: 30
-- Z: 40
-- OPERATOR: PK_RANGE R: 2

-- # A value two times, and NULL, give the same rows as before. NULL has no
-- # range.
SELECT id FROM big WHERE id = 7 OR id = 7 OR id = CAST(NULL AS INT);
SELECT step, operator, actual_rows AS r, actual_loops AS l, actual_rows_read AS rr FROM vsql.last_explain;
-- ID: 7
-- STEP: 1 OPERATOR: PK_RANGE R: 1 L: 1 RR: 1
-- STEP: 2 OPERATOR: FILTER R: 1 L: 1 RR: 0
-- STEP: 3 OPERATOR: PROJECT R: 1 L: 1 RR: 0

-- # A value of a different type compares as before.
SELECT id FROM big WHERE id = CAST(8 AS DOUBLE PRECISION) OR id = 9 ORDER BY id;
-- ID: 8
-- ID: 9

-- # A value that the column cannot hold exactly makes no condition, so all
-- # rows are read.
SELECT COUNT(*) AS c FROM big WHERE id = 8.5 OR id = 9;
SELECT operator FROM vsql.last_explain WHERE step = 1;
-- C: 1
-- OPERATOR: SCAN

-- # An OR is not one range of a key when a side of the OR is not a key
-- # condition, has an AND, compares with an operator that is not =, or uses a
-- # different column of the key. All rows are read when a side has no key
-- # (c, and y is not the first column of the key). When each side has a key,
-- # each side reads its own range (Q202-03, KEY_UNION). A side with an AND uses
-- # the key of one of its parts.
SELECT COUNT(*) AS c FROM big WHERE b = 42 OR c = 7;
SELECT operator FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c FROM big WHERE id = 5 OR id = 6 AND c = 1;
SELECT operator FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c FROM big WHERE id = 5 OR (id = 6 AND c = 1);
SELECT operator FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c FROM big WHERE id = 5 OR id > 1990;
SELECT operator FROM vsql.last_explain WHERE step = 1;
SELECT z FROM pair WHERE x = 3 OR y = 2 ORDER BY z;
SELECT operator FROM vsql.last_explain WHERE step = 1;
-- C: 214
-- OPERATOR: SCAN
-- C: 1
-- OPERATOR: KEY_UNION
-- C: 1
-- OPERATOR: SCAN
-- C: 11
-- OPERATOR: KEY_UNION
-- Z: 20
-- Z: 40
-- Z: 50
-- OPERATOR: SCAN

-- # A condition in parentheses that is not an OR is not used for a range.
SELECT COUNT(*) AS c FROM big WHERE (id = 5 AND c = 5);
SELECT operator FROM vsql.last_explain WHERE step = 1;
-- C: 0
-- OPERATOR: SCAN
