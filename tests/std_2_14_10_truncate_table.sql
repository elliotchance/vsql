-- # TRUNCATE TABLE deletes all of the rows, but keeps the table and its
-- # definition, so it can be used again.
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (1), (2), (3);
TRUNCATE TABLE t;
SELECT * FROM t;
INSERT INTO t (x) VALUES (4);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: TRUNCATE TABLE 3
-- msg: INSERT 1
-- X: 4

-- # A table with no rows is not an error, but it is a no data warning.
CREATE TABLE t (x INT);
TRUNCATE TABLE t;
-- msg: CREATE TABLE 1
-- warning 02000: no data
-- msg: TRUNCATE TABLE 0

-- # A table in another schema, and a table name in lower case.
CREATE SCHEMA s;
CREATE TABLE s.t (x INT);
INSERT INTO s.t (x) VALUES (1), (2);
truncate table s.t;
SELECT * FROM s.t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: TRUNCATE TABLE 2

-- # CONTINUE IDENTITY is the default, so the identity column continues after
-- # the TRUNCATE. RESTART IDENTITY restarts it with START WITH.
CREATE TABLE t (id INT GENERATED ALWAYS AS IDENTITY, x INT);
INSERT INTO t (x) VALUES (1), (2);
TRUNCATE TABLE t;
INSERT INTO t (x) VALUES (3);
SELECT * FROM t;
TRUNCATE TABLE t CONTINUE IDENTITY;
INSERT INTO t (x) VALUES (4);
SELECT * FROM t;
TRUNCATE TABLE t RESTART IDENTITY;
INSERT INTO t (x) VALUES (5);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: TRUNCATE TABLE 2
-- msg: INSERT 1
-- ID: 3 X: 3
-- msg: TRUNCATE TABLE 1
-- msg: INSERT 1
-- ID: 4 X: 4
-- msg: TRUNCATE TABLE 1
-- msg: INSERT 1
-- ID: 1 X: 5

-- # A rollback restores the rows, because TRUNCATE is a data change.
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (1), (2);
START TRANSACTION;
TRUNCATE TABLE t;
ROLLBACK;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: START TRANSACTION
-- msg: TRUNCATE TABLE 2
-- msg: ROLLBACK
-- X: 1
-- X: 2

-- # A committed TRUNCATE is kept.
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (1), (2);
START TRANSACTION;
TRUNCATE TABLE t;
COMMIT;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: START TRANSACTION
-- msg: TRUNCATE TABLE 2
-- msg: COMMIT

-- # The indexes are kept, but empty, so a new row can have an old key. The
-- # test suite also checks that each index has an entry for each row.
/* extensions V002-01 */
CREATE TABLE t (id INT PRIMARY KEY, x INT);
CREATE INDEX t_x ON t (x);
INSERT INTO t (id, x) VALUES (1, 10), (2, 20), (3, 30);
TRUNCATE TABLE t;
SELECT * FROM t WHERE id = 1;
SELECT * FROM t WHERE x = 20;
INSERT INTO t (id, x) VALUES (1, 10), (2, 20);
SELECT * FROM t WHERE id = 2;
SELECT * FROM t WHERE x = 10;
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: INSERT 3
-- msg: TRUNCATE TABLE 3
-- msg: INSERT 2
-- ID: 2 X: 20
-- ID: 1 X: 10

-- # A FOREIGN KEY of another table references the table, so the standard does
-- # not permit the TRUNCATE (which would leave the FOREIGN KEY referencing
-- # rows that don't exist), also when the referencing table has no rows. It's
-- # the same error as a DROP TABLE RESTRICT. After the referencing table is
-- # dropped, the TRUNCATE works.
/* extensions V104-01 */
CREATE TABLE parent (id INT PRIMARY KEY);
CREATE TABLE child (id INT, parent_id INT REFERENCES parent (id));
INSERT INTO parent (id) VALUES (1);
INSERT INTO child (id, parent_id) VALUES (1, 1);
DELETE FROM child;
TRUNCATE TABLE parent;
SELECT * FROM parent;
DROP TABLE child;
TRUNCATE TABLE parent;
SELECT * FROM parent;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: DELETE 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.PARENT
-- ID: 1
-- msg: DROP TABLE 1
-- msg: TRUNCATE TABLE 1

-- # A FOREIGN KEY of the table itself also references the table, and SR 4
-- # makes no exception for it, so the TRUNCATE is an error (42601, because a
-- # Syntax Rule is a class 42 error). The rows are kept.
CREATE TABLE t (id INT PRIMARY KEY, parent_id INT REFERENCES t (id));
INSERT INTO t (id, parent_id) VALUES (1, NULL), (2, 1);
TRUNCATE TABLE t;
SELECT * FROM t ORDER BY id;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- error 42601: syntax error: FOREIGN KEY of ":memory:".PUBLIC.T references the table itself
-- ID: 1 PARENT_ID: NULL
-- ID: 2 PARENT_ID: 1

-- # A TRUNCATE of the current row of an open cursor, after a positioned
-- # UPDATE changed it, is a cursor operation conflict (01001), like the
-- # positioned UPDATE and DELETE. A ROLLBACK restores the rows.
/* extensions V108-01 V109-01 V110-01 V113-01 */
CREATE TABLE t (x INT, y INT);
INSERT INTO t (x, y) VALUES (1, 10), (2, 20);
START TRANSACTION;
DECLARE c CURSOR FOR SELECT * FROM t;
OPEN c;
FETCH c;
UPDATE t SET y = 11 WHERE CURRENT OF c;
TRUNCATE TABLE t;
ROLLBACK;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: START TRANSACTION
-- msg: DECLARE CURSOR
-- msg: OPEN
-- X: 1 Y: 10
-- msg: UPDATE 1
-- warning 01001: cursor operation conflict: C
-- msg: TRUNCATE TABLE 2
-- msg: ROLLBACK
-- X: 1 Y: 10
-- X: 2 Y: 20

-- # A failed TRUNCATE (with a FOREIGN KEY of another table) does not restart
-- # the identity column, because it changes nothing: the next row is 3, and
-- # not 1 (which would be a duplicate of the first row).
CREATE TABLE p (id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY);
CREATE TABLE c (pid INT REFERENCES p (id));
INSERT INTO p DEFAULT VALUES;
INSERT INTO p DEFAULT VALUES;
TRUNCATE TABLE p RESTART IDENTITY;
INSERT INTO p DEFAULT VALUES;
SELECT * FROM p ORDER BY id;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.P
-- msg: INSERT 1
-- ID: 1
-- ID: 2
-- ID: 3

-- # The table must exist, and it must be a table.
TRUNCATE TABLE foo;
-- error 42P01: no such table: ":memory:".PUBLIC.FOO

/* extensions V201-01 */
CREATE VIEW v AS SELECT 1 AS x;
TRUNCATE TABLE v;
-- msg: CREATE VIEW 1
-- error 42601: syntax error: ":memory:".PUBLIC.V is a view, not a table

TRUNCATE TABLE INFORMATION_SCHEMA.TABLES;
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only

-- # A TRUNCATE is not permitted in a READ ONLY transaction, because it
-- # changes the database.
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (1);
START TRANSACTION READ ONLY;
TRUNCATE TABLE t;
ROLLBACK;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute TRUNCATE TABLE
-- msg: ROLLBACK
-- X: 1

-- # TRUNCATE TABLE cannot be explained.
CREATE TABLE t (x INT);
EXPLAIN TRUNCATE TABLE t;
-- msg: CREATE TABLE 1
-- error 42601: syntax error: Cannot EXPLAIN TRUNCATE TABLE

-- # The syntax needs TABLE, and the identity option needs IDENTITY.
TRUNCATE t;
-- error 42601: syntax error: unexpected T at line 1, column 10 near "TRUNCATE t", expecting TABLE

TRUNCATE TABLE;
-- error 42601: syntax error: unexpected end of statement at line 1, column 15 near "TRUNCATE TABLE"

CREATE TABLE t (x INT);
TRUNCATE TABLE t CONTINUE;
-- msg: CREATE TABLE 1
-- error 42601: syntax error: unexpected end of statement at line 1, column 26 near "TRUNCATE TABLE t CONTINUE", expecting IDENTITY

TRUNCATE TABLE t RESTART;
-- error 42601: syntax error: unexpected end of statement at line 1, column 25 near "TRUNCATE TABLE t RESTART", expecting IDENTITY

TRUNCATE TABLE t RESTART IDENTITY CONTINUE IDENTITY;
-- error 42601: syntax error: unexpected CONTINUE at line 1, column 35 near "t RESTART IDENTITY CONTINUE IDENTITY"
