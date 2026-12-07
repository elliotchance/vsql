/* setup */
CREATE TABLE t1 (f1 INT, f2 INT);
INSERT INTO t1 (f1, f2) VALUES (123, 1);
INSERT INTO t1 (f1, f2) VALUES (456, 2);
INSERT INTO t1 (f1, f2) VALUES (789, 3);
INSERT INTO t1 (f1, f2) VALUES (234, 4);
CREATE TABLE t2 (f3 INT, f4 INT);
INSERT INTO t2 (f3, f4) VALUES (123, 5);
INSERT INTO t2 (f3, f4) VALUES (789, 6);
INSERT INTO t2 (f3, f4) VALUES (345, 7);

-- # INNER is the default join type (Syntax Rules, 5). Only the pairs of rows
-- # where ON is TRUE are kept, so ON TRUE keeps every pair
-- # (General Rules, 1.b).
SELECT * FROM t1 INNER JOIN t2 ON f1 = f3;
-- F1: 123 F2: 1 F3: 123 F4: 5
-- F1: 789 F2: 3 F3: 789 F4: 6

SELECT * FROM t1 JOIN t2 ON TRUE;
-- F1: 123 F2: 1 F3: 123 F4: 5
-- F1: 123 F2: 1 F3: 789 F4: 6
-- F1: 123 F2: 1 F3: 345 F4: 7
-- F1: 456 F2: 2 F3: 123 F4: 5
-- F1: 456 F2: 2 F3: 789 F4: 6
-- F1: 456 F2: 2 F3: 345 F4: 7
-- F1: 789 F2: 3 F3: 123 F4: 5
-- F1: 789 F2: 3 F3: 789 F4: 6
-- F1: 789 F2: 3 F3: 345 F4: 7
-- F1: 234 F2: 4 F3: 123 F4: 5
-- F1: 234 F2: 4 F3: 789 F4: 6
-- F1: 234 F2: 4 F3: 345 F4: 7

SELECT * FROM t1 JOIN t2 ON f1 = f3;
-- F1: 123 F2: 1 F3: 123 F4: 5
-- F1: 789 F2: 3 F3: 789 F4: 6

SELECT * FROM t1 JOIN t2 ON f1 = f3 ORDER BY f3 DESC;
-- F1: 789 F2: 3 F3: 789 F4: 6
-- F1: 123 F2: 1 F3: 123 F4: 5

SELECT * FROM t1 JOIN t2 ON f1 > f3;
-- F1: 456 F2: 2 F3: 123 F4: 5
-- F1: 456 F2: 2 F3: 345 F4: 7
-- F1: 789 F2: 3 F3: 123 F4: 5
-- F1: 789 F2: 3 F3: 345 F4: 7
-- F1: 234 F2: 4 F3: 123 F4: 5

-- # Both tables have an ID column. Unqualified, each is shown as ID; a
-- # qualified name picks the side, and * gives every column, the left table's
-- # first.
CREATE TABLE a (id INT, v VARCHAR(5));
CREATE TABLE b (id INT, w VARCHAR(5));
INSERT INTO a (id, v) VALUES (1, 'a1');
INSERT INTO b (id, w) VALUES (2, 'b2');
SELECT a.id, b.id FROM a JOIN b ON TRUE;
SELECT * FROM a JOIN b ON TRUE;
SELECT b.id, a.id, b.w FROM a JOIN b ON TRUE;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- ID: 1 ID: 2
-- ID: 1 V: a1 ID: 2 W: b2
-- ID: 2 ID: 1 W: b2

-- # The same column can be selected more than once.
SELECT id, id FROM (VALUES 7) AS t (id);
-- ID: 7 ID: 7
