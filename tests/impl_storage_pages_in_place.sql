-- # The pager changes a page in place, without a copy, when the statement
-- # already copied it and nothing read it after that. These statements read
-- # and change the same pages, so each of them must see the rows as they were
-- # before the change.
/* setup */
CREATE TABLE t (x INT PRIMARY KEY, s VARCHAR(100));
INSERT INTO t (x, s) VALUES (1, 'a'), (2, 'b'), (3, 'c'), (4, 'd'), (5, 'e');

-- # The INSERT reads the rows of the table that it adds rows to.
INSERT INTO t (x, s) SELECT x + 10, s || s FROM t;
SELECT * FROM t;
-- msg: INSERT 5
-- X: 1 S: a
-- X: 2 S: b
-- X: 3 S: c
-- X: 4 S: d
-- X: 5 S: e
-- X: 11 S: aa
-- X: 12 S: bb
-- X: 13 S: cc
-- X: 14 S: dd
-- X: 15 S: ee

-- # Each UPDATE changes the page that it reads.
UPDATE t SET s = s || 'x';
UPDATE t SET s = s || 'y' WHERE x > 2;
SELECT * FROM t;
-- msg: UPDATE 5
-- msg: UPDATE 3
-- X: 1 S: ax
-- X: 2 S: bx
-- X: 3 S: cxy
-- X: 4 S: dxy
-- X: 5 S: exy

-- # A row that moves to a new key is deleted and added again.
UPDATE t SET x = x + 100 WHERE x < 3;
SELECT * FROM t;
-- msg: UPDATE 2
-- X: 3 S: c
-- X: 4 S: d
-- X: 5 S: e
-- X: 101 S: a
-- X: 102 S: b

-- # The DELETE removes rows from the page that it reads, and the end of the
-- # statement removes them from the page in place.
DELETE FROM t WHERE x <> 3;
SELECT * FROM t;
DELETE FROM t;
SELECT * FROM t;
INSERT INTO t (x, s) VALUES (1, 'z');
SELECT * FROM t;
-- msg: DELETE 4
-- X: 3 S: c
-- msg: DELETE 1
-- msg: INSERT 1
-- X: 1 S: z

-- # An index entry changes in the same pages as the rows.
/* extensions V002-01 */
CREATE INDEX ts ON t (s);
UPDATE t SET s = 'q' || s;
DELETE FROM t WHERE s = 'qa';
SELECT * FROM t;
-- msg: CREATE INDEX 1
-- msg: UPDATE 5
-- msg: DELETE 1
-- X: 2 S: qb
-- X: 3 S: qc
-- X: 4 S: qd
-- X: 5 S: qe

-- # A value that is larger than half a page is in blob objects. A delete of
-- # the row removes them too.
CREATE TABLE b (x INT PRIMARY KEY, s VARCHAR(10000));
INSERT INTO b (x, s) VALUES (1, REPEAT('a', 5000)), (2, REPEAT('b', 5000)), (3, 'c');
UPDATE b SET s = REPEAT('d', 6000) WHERE x = 3;
DELETE FROM b WHERE x < 3;
SELECT x, CHAR_LENGTH(s) AS len FROM b;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: UPDATE 1
-- msg: DELETE 2
-- X: 3 LEN: 6000
