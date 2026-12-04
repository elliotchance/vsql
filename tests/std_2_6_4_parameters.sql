-- # A ? without a value is an error. A number is bound as a DOUBLE
-- # PRECISION, and the value of a ? is cast to the type of the column that it's
-- # stored in.
/* setup */
CREATE TABLE t1 (x FLOAT);

INSERT INTO t1 (x) VALUES (?);
-- error 42P02: parameter does not exist: ?1

/* params 2 */
INSERT INTO t1 (x) VALUES (?);
SELECT * FROM t1;
-- #params INSERT INTO t1 (x) VALUES (2.0e0)
-- msg: INSERT 1
-- X: 2e0

/* types */
/* params 2 */
VALUES CAST(? AS DOUBLE PRECISION);
-- #params VALUES CAST(2.0e0 AS DOUBLE PRECISION)
-- COL1: 2e0 (DOUBLE PRECISION)

-- # A string is cast to the FLOAT of the column, so it must be a number. It
-- # can be stored in a VARCHAR.
/* params 'hello' */
INSERT INTO t1 (x) VALUES (?);
-- #params INSERT INTO t1 (x) VALUES ('hello')
-- error 22018: invalid character value for cast

/* params '1.5' */
INSERT INTO t1 (x) VALUES (?);
SELECT * FROM t1;
-- #params INSERT INTO t1 (x) VALUES ('1.5')
-- msg: INSERT 1
-- X: 1.5e0

/* types */
/* params 'hello' */
VALUES CAST(? AS CHAR(5));
-- #params VALUES CAST('hello' AS CHAR(5))
-- COL1: hello (CHARACTER(5))

CREATE TABLE t2 (x VARCHAR(10));
/* params 'hello' */
INSERT INTO t2 (x) VALUES (?);
SELECT * FROM t2;
-- msg: CREATE TABLE 1
-- #params INSERT INTO t2 (x) VALUES ('hello')
-- msg: INSERT 1
-- X: hello

-- # EXPLAIN doesn't need the values, but the UPDATE does.
/* extensions V001-03 */
EXPLAIN UPDATE t1 SET x = ?;
-- EXPLAIN: TABLE ":memory:".PUBLIC.T1 (X DOUBLE PRECISION)

UPDATE t1 SET x = ?;
-- error 42P02: parameter does not exist: ?1

INSERT INTO t1 (x) VALUES (100);
/* params 321 */
UPDATE t1 SET x = ?;
SELECT * FROM t1;
-- msg: INSERT 1
-- #params UPDATE t1 SET x = 321.0e0
-- msg: UPDATE 1
-- X: 321e0

-- # The WHERE is checked even when there are no rows.
DELETE FROM t1 WHERE x = ?;
-- error 42P02: parameter does not exist: ?1

INSERT INTO t1 (x) VALUES (200);
DELETE FROM t1 WHERE x = ?;
-- msg: INSERT 1
-- error 42P02: parameter does not exist: ?1

INSERT INTO t1 (x) VALUES (100);
/* params 100 */
DELETE FROM t1 WHERE x = ?;
SELECT * FROM t1;
-- msg: INSERT 1
-- #params DELETE FROM t1 WHERE x = 100.0e0
-- msg: DELETE 1

-- # A NULL is bound with a type, as a CAST of NULL, and it still can't be
-- # stored in a NOT NULL column. vsql finds this from the statement, so it's an
-- # error even though the table has no rows.
INSERT INTO t1 (x) VALUES (100);
/* params NULL INT */
UPDATE t1 SET x = ?;
SELECT * FROM t1;
-- msg: INSERT 1
-- #params UPDATE t1 SET x = CAST(NULL AS INTEGER)
-- msg: UPDATE 1
-- X: NULL

/* types */
/* params NULL INT */
VALUES CAST(? AS BIGINT);
-- #params VALUES CAST(CAST(NULL AS INTEGER) AS BIGINT)
-- COL1: NULL (BIGINT)

-- # The type of a ? is the target of the CAST, so a null value of any type can
-- # be bound to it, but a value must be able to be cast to the target.
/* types */
/* params NULL INT */
VALUES CAST(? AS DATE);
-- #params VALUES CAST(CAST(NULL AS INTEGER) AS DATE)
-- COL1: NULL (DATE)

/* params 2 */
VALUES CAST(? AS DATE);
-- #params VALUES CAST(2.0e0 AS DATE)
-- error 07006: restricted data type attribute violation: cannot cast DOUBLE PRECISION to DATE

-- # With no rows to update, a NULL parameter doesn't break a NOT NULL column.
CREATE TABLE t2 (x INT NOT NULL);
/* params NULL INT */
UPDATE t2 SET x = ?;
SELECT * FROM t2;
-- msg: CREATE TABLE 1
-- #params UPDATE t2 SET x = CAST(NULL AS INTEGER)
-- warning 02000: no data
-- msg: UPDATE 0
