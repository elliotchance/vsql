-- # The indexes of a table are read when a statement first needs them. A plan
-- # that can't read them doesn't use them, but it reads them again for the next
-- # step. The first read is for a view with the name of the table.
/* extensions V001-01 V002-01 */
/* connection 1 */
CREATE TABLE t (id INT NOT NULL, x INT, PRIMARY KEY (id));
CREATE INDEX t_x ON t (x);
INSERT INTO t (id, x) VALUES (1, 10), (2, 20);
/* connection 2 */
/* fault lazy_schema 2 */
EXPLAIN SELECT id FROM t WHERE x = 20;
SELECT id FROM t WHERE x = 20;
-- 1: msg: CREATE TABLE 1
-- 1: msg: CREATE INDEX 1
-- 1: msg: INSERT 2
-- 2: STEP: 1 DESCRIPTION: Read T by index T_X where X = 20
-- 2: STEP: 2 DESCRIPTION: Calculate ID from step 1
-- 2: ID: 2

-- # The same for an ORDER BY.
/* extensions V001-01 V002-01 */
/* connection 1 */
CREATE TABLE t (id INT NOT NULL, x INT, PRIMARY KEY (id));
CREATE INDEX t_x ON t (x);
INSERT INTO t (id, x) VALUES (1, 20), (2, 10);
/* connection 2 */
/* fault lazy_schema 3 */
EXPLAIN SELECT id FROM t ORDER BY x;
SELECT id FROM t ORDER BY x;
-- 1: msg: CREATE TABLE 1
-- 1: msg: CREATE INDEX 1
-- 1: msg: INSERT 2
-- 2: STEP: 1 DESCRIPTION: Read T by index T_X
-- 2: STEP: 2 DESCRIPTION: Calculate ID from step 1
-- 2: ID: 2
-- 2: ID: 1

-- # A view that can't be read fails the statement.
/* extensions V119-01 */
/* connection 1 */
CREATE TABLE t (x INT);
CREATE VIEW v AS SELECT x FROM t;
/* connection 2 */
/* fault lazy_schema */
DROP VIEW v;
DROP VIEW v;
-- 1: msg: CREATE TABLE 1
-- 1: msg: CREATE VIEW 1
-- 2: error 58030: lazy_schema failed (fault injected by test)
-- 2: msg: DROP VIEW 1

-- # Without the index of a FOREIGN KEY, the referencing rows are read.
/* extensions V002-01 */
/* connection 1 */
CREATE TABLE p (id INT NOT NULL, PRIMARY KEY (id));
CREATE TABLE c (id INT NOT NULL, p INT REFERENCES p (id), PRIMARY KEY (id));
CREATE INDEX c_p ON c (p);
INSERT INTO p (id) VALUES (1), (2);
INSERT INTO c (id, p) VALUES (1, 1);
/* connection 2 */
/* fault lazy_schema 5 */
DELETE FROM p WHERE id = 2;
DELETE FROM p WHERE id = 1;
-- 1: msg: CREATE TABLE 1
-- 1: msg: CREATE TABLE 1
-- 1: msg: CREATE INDEX 1
-- 1: msg: INSERT 2
-- 1: msg: INSERT 1
-- 2: msg: DELETE 1
-- 2: error 23503: violates foreign key constraint: FOREIGN KEY (P) REFERENCES "test".PUBLIC.P (ID) on "test".PUBLIC.C


-- # A view that can't be read when a query is planned is read again later, so
-- # the query still works.
/* connection 1 */
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (1);
CREATE VIEW v AS SELECT x FROM t;
/* connection 2 */
/* fault lazy_schema */
SELECT * FROM v;
SELECT * FROM v;
-- 1: msg: CREATE TABLE 1
-- 1: msg: INSERT 1
-- 1: msg: CREATE VIEW 1
-- 2: X: 1
-- 2: X: 1
