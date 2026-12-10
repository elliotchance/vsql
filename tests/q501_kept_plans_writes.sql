-- # Q501-01 for a searched UPDATE and DELETE (see q501_kept_plans.sql). The
-- # kept plan reads the rows that the statement changes. Each test checks the
-- # rows after the statement, because a kept plan must see the changes that
-- # the statement made the last time that it ran.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT REFERENCES t (id) ON DELETE CASCADE ON UPDATE CASCADE);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);
CREATE VIEW v AS SELECT id, x FROM t WHERE x < 100;

-- # An UPDATE that runs again uses the kept plan, and sees the rows that it
-- # changed before.
/* extensions V017-01 */
UPDATE t SET x = x + 1 WHERE id = 2;
UPDATE t SET x = x + 1 WHERE id = 2;
SELECT step, optimizations FROM vsql.last_explain;
SELECT * FROM t;
SET OPTIMIZATIONS DISABLE 'Q501-01';
UPDATE t SET x = x + 1 WHERE id = 2;
UPDATE t SET x = x + 1 WHERE id = 2;
SELECT step, optimizations FROM vsql.last_explain;
SELECT * FROM t;
-- msg: UPDATE 1
-- msg: UPDATE 1
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01, Q501-01
-- ID: 1 X: 10 Y: a
-- ID: 2 X: 22 Y: b
-- ID: 3 X: 30 Y: c
-- msg: SET OPTIMIZATIONS 1
-- msg: UPDATE 1
-- msg: UPDATE 1
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01
-- ID: 1 X: 10 Y: a
-- ID: 2 X: 24 Y: b
-- ID: 3 X: 30 Y: c

-- # A kept plan uses the new values of the parameters.
/* params 100 2 */
UPDATE t SET x = ? WHERE id = ?;
/* params 200 1 */
UPDATE t SET x = ? WHERE id = ?;
/* params 300 3 */
UPDATE t SET x = ? WHERE id = ?;
SELECT step, optimizations, actual_rows FROM vsql.last_explain;
SELECT * FROM t;
-- #params UPDATE t SET x = 100.0e0 WHERE id = 2.0e0
-- msg: UPDATE 1
-- #params UPDATE t SET x = 200.0e0 WHERE id = 1.0e0
-- msg: UPDATE 1
-- #params UPDATE t SET x = 300.0e0 WHERE id = 3.0e0
-- msg: UPDATE 1
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01, Q501-01 ACTUAL_ROWS: 1
-- ID: 1 X: 200 Y: a
-- ID: 2 X: 100 Y: b
-- ID: 3 X: 300 Y: c

-- # A DELETE that runs again uses the kept plan, and doesn't find the rows
-- # that it deleted before. The referential actions run each time.
/* params 1 */
DELETE FROM t WHERE id = ?;
/* params 1 */
DELETE FROM t WHERE id = ?;
SELECT step, optimizations, actual_rows FROM vsql.last_explain;
/* params 3 */
DELETE FROM t WHERE id = ?;
SELECT * FROM t;
SELECT * FROM u;
-- #params DELETE FROM t WHERE id = 1.0e0
-- msg: DELETE 1
-- #params DELETE FROM t WHERE id = 1.0e0
-- warning 02000: no data
-- msg: DELETE 0
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01, Q501-01 ACTUAL_ROWS: 0
-- #params DELETE FROM t WHERE id = 3.0e0
-- msg: DELETE 1
-- ID: 2 X: 20 Y: b

-- # A subquery of the table that the statement changes sees the changes of
-- # the last run.
INSERT INTO t (id, x, y) VALUES (4, 40, 'd'), (5, 50, 'e'), (6, 60, 'f');
DELETE FROM t WHERE x = (SELECT MAX(x) FROM t);
DELETE FROM t WHERE x = (SELECT MAX(x) FROM t);
SELECT step, optimizations FROM vsql.last_explain WHERE step = 1;
SELECT * FROM t;
-- msg: INSERT 3
-- msg: DELETE 1
-- msg: DELETE 1
-- STEP: 1 OPTIMIZATIONS: Q501-01
-- ID: 1 X: 10 Y: a
-- ID: 2 X: 20 Y: b
-- ID: 3 X: 30 Y: c
-- ID: 4 X: 40 Y: d

-- # An UPDATE and DELETE of a view, and with a correlation name. The third
-- # UPDATE of the view changes the row so that the view doesn't have it.
UPDATE v SET x = x * 2 WHERE id = 2;
UPDATE v SET x = x * 2 WHERE id = 2;
UPDATE v SET x = x * 2 WHERE id = 2;
UPDATE v SET x = x * 2 WHERE id = 2;
SELECT * FROM t;
UPDATE t AS a SET x = a.x - 1 WHERE a.id = 3;
UPDATE t AS a SET x = a.x - 1 WHERE a.id = 3;
SELECT step, optimizations FROM vsql.last_explain WHERE step = 1;
SELECT * FROM t;
DELETE FROM v WHERE id > 1;
INSERT INTO t (id, x, y) VALUES (7, 70, 'g');
DELETE FROM v WHERE id > 1;
SELECT * FROM t;
-- msg: UPDATE 1
-- msg: UPDATE 1
-- msg: UPDATE 1
-- warning 02000: no data
-- msg: UPDATE 0
-- ID: 1 X: 10 Y: a
-- ID: 2 X: 160 Y: b
-- ID: 3 X: 30 Y: c
-- msg: UPDATE 1
-- msg: UPDATE 1
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01, Q501-01
-- ID: 1 X: 10 Y: a
-- ID: 2 X: 160 Y: b
-- ID: 3 X: 28 Y: c
-- msg: DELETE 1
-- msg: INSERT 1
-- msg: DELETE 1
-- ID: 1 X: 10 Y: a
-- ID: 2 X: 160 Y: b

-- # A change of the schema makes the plan again, so it uses the new index.
/* extensions V002-01 */
UPDATE t SET y = 'j' WHERE x = 20;
CREATE INDEX t_x ON t (x);
UPDATE t SET y = 'k' WHERE x = 20;
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT * FROM t;
-- msg: UPDATE 1
-- msg: CREATE INDEX 1
-- msg: UPDATE 1
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 20 OPTIMIZATIONS: Q202-01, Q203-01
-- ID: 1 X: 10 Y: a
-- ID: 2 X: 20 Y: k
-- ID: 3 X: 30 Y: c

-- # An error in the SET clause is found each time, also with a kept plan.
UPDATE t SET x = x / 0 WHERE id = 2;
-- error 22012: division by zero
UPDATE t SET x = x / 0 WHERE id = 2;
-- error 22012: division by zero

-- # An UPDATE that changes a sequence isn't kept.
CREATE SEQUENCE s;
UPDATE t SET x = NEXT VALUE FOR s WHERE id = 3;
UPDATE t SET x = NEXT VALUE FOR s WHERE id = 3;
SELECT step, optimizations FROM vsql.last_explain;
SELECT * FROM t;
-- msg: CREATE SEQUENCE 1
-- msg: UPDATE 1
-- msg: UPDATE 1
-- STEP: 1 OPTIMIZATIONS: Q201-01, Q203-01
-- ID: 1 X: 10 Y: a
-- ID: 2 X: 20 Y: b
-- ID: 3 X: 2 Y: c

-- # The same UPDATE after a rolled back UPDATE changes the row again.
START TRANSACTION;
UPDATE t SET x = 100 WHERE id = 3;
ROLLBACK;
UPDATE t SET x = 100 WHERE id = 3;
SELECT * FROM t;
-- msg: START TRANSACTION
-- msg: UPDATE 1
-- msg: ROLLBACK
-- msg: UPDATE 1
-- ID: 1 X: 10 Y: a
-- ID: 2 X: 20 Y: b
-- ID: 3 X: 100 Y: c
