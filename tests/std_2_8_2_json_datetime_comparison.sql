-- # An SQL/JSON datetime (from the datetime() item method) is a scalar that
-- # compares as an SQL datetime (8.2, General Rules, 10.b.viii). A DATE is
-- # compared as a TIMESTAMP (10.b.viii.4), and a TIME WITH TIME ZONE is
-- # compared in UTC. A datetime is never equal to a value of another kind.
VALUES (JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()') = JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()'), JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()') = JSON_QUERY(JSON('"2024-01-02 00:00:00"'), 'lax $.datetime()'), JSON_QUERY(JSON('"12:00:00+01:00"'), 'lax $.datetime()') = JSON_QUERY(JSON('"11:00:00+00:00"'), 'lax $.datetime()'), JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()') = JSON('"2024-01-02"'), JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()') = JSON('20240102'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: FALSE COL5: FALSE

-- # Datetimes of the same kind are in the order of their values.
VALUES (JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()') < JSON_QUERY(JSON('"2024-01-02 03:04:05"'), 'lax $.datetime()'), JSON_QUERY(JSON('"2024-01-03"'), 'lax $.datetime()') > JSON_QUERY(JSON('"2024-01-02 03:04:05"'), 'lax $.datetime()'), JSON_QUERY(JSON('"11:00:00"'), 'lax $.datetime()') < JSON_QUERY(JSON('"12:00:00"'), 'lax $.datetime()'));
-- COL1: TRUE COL2: TRUE COL3: TRUE

-- # A datetime in an array or an object, in a grouping operation, a key and
-- # an index.
/* extensions V002-01 */
CREATE TABLE t (id INT, j JSON PRIMARY KEY);
CREATE INDEX i ON t (j);
INSERT INTO t VALUES (1, JSON_QUERY(JSON('["2024-01-02"]'), 'lax $[*].datetime()' WITH WRAPPER)), (2, JSON_QUERY(JSON('["2024-01-03"]'), 'lax $[*].datetime()' WITH WRAPPER));
INSERT INTO t VALUES (3, JSON_QUERY(JSON('["2024-01-02 00:00:00"]'), 'lax $[*].datetime()' WITH WRAPPER));
SELECT id FROM t WHERE j = JSON_QUERY(JSON('["2024-01-02 00:00:00"]'), 'lax $[*].datetime()' WITH WRAPPER);
SELECT id FROM t ORDER BY j DESC;
SELECT COUNT(DISTINCT j) FROM t;
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: INSERT 2
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- ID: 1
-- ID: 2
-- ID: 1
-- COL1: 2

-- # vsql puts a datetime after each number and before each Boolean, and a
-- # TIME before each DATE and TIMESTAMP (8.2, General Rules, 10.b.iv and
-- # 10.b.viii.1). A datetime without a time zone is compared as if it is in
-- # UTC, and a TIME WITH TIME ZONE is the time of day in UTC (00:30:00+01:00
-- # is 23:30:00). An index can have a datetime and another column, in both
-- # orders.
/* extensions V002-01 */
CREATE TABLE u (id INT, j JSON);
INSERT INTO u VALUES (1, JSON('true')), (2, JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()')), (3, JSON_QUERY(JSON('"23:00:00"'), 'lax $.datetime()')), (4, JSON('99999999999999999999')), (5, JSON_QUERY(JSON('"2024-01-01 23:00:00-02:00"'), 'lax $.datetime()')), (6, JSON_QUERY(JSON('"00:30:00+01:00"'), 'lax $.datetime()'));
SELECT id FROM u ORDER BY j;
VALUES JSON_QUERY(JSON('"2024-01-02 01:00:00"'), 'lax $.datetime()') = JSON_QUERY(JSON('"2024-01-02 02:00:00+01:00"'), 'lax $.datetime()');
CREATE INDEX ua ON u (j, id);
CREATE INDEX ud ON u (j DESC, id);
SELECT id FROM u WHERE j = JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()') AND id > 0;
-- msg: CREATE TABLE 1
-- msg: INSERT 6
-- ID: 4
-- ID: 3
-- ID: 6
-- ID: 2
-- ID: 5
-- ID: 1
-- COL1: TRUE
-- msg: CREATE INDEX 1
-- msg: CREATE INDEX 1
-- ID: 2
