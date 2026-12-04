/* define t */
CREATE TABLE t (x INT, d DATE);
INSERT INTO t (x, d) VALUES (1, DATE '2020-01-01'), (2, DATE '2020-01-02'), (NULL, NULL);

-- # Comparability is checked from the declared types, so it doesn't depend on
-- # the order of the list, the values or whether there are any rows.
VALUES 1 IN (1, 'a');
VALUES 1 IN ('a', 1);
-- error 42883: cannot compare INTEGER and CHARACTER(1)
-- error 42883: cannot compare INTEGER and CHARACTER(1)

CREATE TABLE t0 (x INT);
SELECT * FROM t0 WHERE x IN (1, 'a');
SELECT * FROM t0 WHERE x NOT IN (1, 'a');
SELECT * FROM t0 WHERE x = 'a';
-- msg: CREATE TABLE 1
-- error 42883: cannot compare INTEGER and CHARACTER(1)
-- error 42883: cannot compare INTEGER and CHARACTER(1)
-- error 42883: cannot compare INTEGER and CHARACTER(1)

VALUES CAST(NULL AS INTEGER) = 'a';
-- error 42883: cannot compare INTEGER and CHARACTER(1)

/* include t */
SELECT * FROM t WHERE d IN (TIME '10:00:00');
SELECT * FROM t WHERE d IN (TIMESTAMP '2020-01-01 00:00:00');
-- error 42883: cannot compare DATE and TIME(0) WITHOUT TIME ZONE
-- error 42883: cannot compare DATE and TIMESTAMP(0) WITHOUT TIME ZONE

/* include t */
CREATE TABLE t0 (x INT);
SELECT * FROM t0 WHERE x IN (SELECT d FROM t);
SELECT * FROM t0 WHERE x = ANY (SELECT d FROM t);
-- msg: CREATE TABLE 1
-- error 42883: cannot compare INTEGER and DATE
-- error 42883: cannot compare INTEGER and DATE

-- # It stops at the first value that's equal, so the rest of the list isn't
-- # evaluated.
VALUES 1 IN (1, 1 / 0);
VALUES 1 NOT IN (1, 1 / 0);
VALUES 2 IN (1, 1 / 0);
-- COL1: TRUE
-- COL1: FALSE
-- error 22012: division by zero

/* include t */
SELECT x, x IN (1, 2 / (x - 1)) FROM t;
-- X: 1 COL2: TRUE
-- X: 2 COL2: TRUE
-- X: NULL COL2: UNKNOWN

-- # A null value doesn't decide the result.
VALUES 1 IN (CAST(NULL AS INTEGER), 1);
VALUES 2 IN (CAST(NULL AS INTEGER), 1);
VALUES 2 NOT IN (1, CAST(NULL AS INTEGER));
VALUES 2 NOT IN (1, 3);
-- COL1: TRUE
-- COL1: UNKNOWN
-- COL1: UNKNOWN
-- COL1: TRUE

/* include t */
SELECT x FROM t WHERE x IN (2, 1.0, 3e0);
-- X: 1
-- X: 2

/* include t */
SELECT d FROM t WHERE d IN (DATE '2020-01-02', DATE '2020-01-05');
-- D: 2020-01-02

VALUES ROW(2 = ANY (VALUES 1, 2, 3), 2 = ALL (VALUES 2, 3, 2), 2 = ANY (VALUES 1, CAST(NULL AS INTEGER)));
-- COL1: TRUE COL2: FALSE COL3: UNKNOWN

-- # A dynamic parameter has the type of the value it's compared with, so a
-- # NULL of any type can be compared.
/* params NULL VARCHAR NULL VARCHAR NULL VARCHAR NULL VARCHAR NULL VARCHAR */
VALUES ROW(1 = ?, ? < 1, 1 IN (2, ?), ? IN (VALUES 1), ? = ANY (VALUES 1));
-- #params VALUES ROW(1 = CAST(NULL AS CHARACTER VARYING), CAST(NULL AS CHARACTER VARYING) < 1, 1 IN (2, CAST(NULL AS CHARACTER VARYING)), CAST(NULL AS CHARACTER VARYING) IN (VALUES 1), CAST(NULL AS CHARACTER VARYING) = ANY (VALUES 1))
-- COL1: UNKNOWN COL2: UNKNOWN COL3: UNKNOWN COL4: UNKNOWN COL5: UNKNOWN

-- # A value that isn't NULL must be cast to the type it's compared with.
/* params 'a' */
VALUES 1 = ?;
-- #params VALUES 1 = 'a'
-- error 22018: invalid character value for cast
