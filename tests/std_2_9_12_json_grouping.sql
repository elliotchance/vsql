-- # A JSON can be an operand of a grouping operation (9.12, Syntax Rules, 1),
-- # which is Feature T880 (9.12, Conformance Rules, 2). Equal values (see
-- # std_2_8_2_json_comparison.sql) are in the same group. The value of a group
-- # is one of its values.
CREATE TABLE t (id INT, j JSON);
INSERT INTO t VALUES (1, JSON('{"a": 1, "b": [1.5, "x"]}')), (2, JSON('{"b": [1.50, "x"], "a": 1e0}')), (3, JSON('[1, 2]')), (4, NULL), (5, JSON('null')), (6, NULL), (7, JSON('"x"')), (8, JSON('"x "'));
SELECT COUNT(*) AS c, MIN(id) AS first_id FROM t GROUP BY j;
SELECT COUNT(DISTINCT j) FROM t;
SELECT COUNT(*) FROM (SELECT DISTINCT j FROM t) AS d;
-- msg: CREATE TABLE 1
-- msg: INSERT 8
-- C: 2 FIRST_ID: 4
-- C: 1 FIRST_ID: 5
-- C: 1 FIRST_ID: 7
-- C: 1 FIRST_ID: 8
-- C: 1 FIRST_ID: 3
-- C: 2 FIRST_ID: 1
-- warning 01003: null value eliminated in set function
-- COL1: 5
-- COL1: 6

-- # UNION, EXCEPT and INTERSECT remove the duplicates.
VALUES JSON('[1.0]') UNION VALUES JSON('[1]');
VALUES JSON('{"a": 1, "a": 2}') EXCEPT VALUES JSON('{"a": 2, "a": 1}');
VALUES JSON('1') INTERSECT VALUES JSON('1e0');
-- COL1: [1.0]
-- COL1: 1

-- # The UNIQUE predicate.
VALUES (UNIQUE (VALUES JSON('1.5'), JSON('1.50')), UNIQUE (VALUES JSON('1.5'), JSON('15')));
-- COL1: FALSE COL2: TRUE

-- # A JSON can be in a PRIMARY KEY, UNIQUE constraint or FOREIGN KEY. Each
-- # kind of value has a key.
CREATE TABLE t (j JSON PRIMARY KEY);
INSERT INTO t VALUES (JSON('null')), (JSON('false')), (JSON('true')), (JSON('""')), (JSON('"a\u0000b"')), (JSON('-1.5')), (JSON('0')), (JSON('2.5e10')), (JSON('[]')), (JSON('[1, [2]]')), (JSON('{}')), (JSON('{"a": {"b": null}, "c": -2}'));
INSERT INTO t VALUES (JSON('25000000000'));
INSERT INTO t VALUES (JSON('{"c": -2.0, "a": {"b": null}}'));
SELECT COUNT(*) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 12
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- COL1: 12

-- # A UNIQUE constraint finds the rows by its index.
CREATE TABLE t (id INT, j JSON, UNIQUE (j, id));
INSERT INTO t VALUES (1, JSON('null')), (2, JSON('true')), (3, JSON('"a\u0000b"')), (4, JSON('-1.5')), (5, JSON('0')), (6, JSON('[1, [2]]')), (7, JSON('{"a": {"b": null}, "c": "x"}'));
SELECT id FROM t WHERE j = JSON('null') AND id = 1;
SELECT id FROM t WHERE j = JSON('true') AND id = 2;
SELECT id FROM t WHERE j = JSON('"a\u0000b"') AND id = 3;
SELECT id FROM t WHERE j = JSON('-1.50') AND id = 4;
SELECT id FROM t WHERE j = JSON('0.0') AND id = 5;
SELECT id FROM t WHERE j = JSON('[1, [2.0]]') AND id = 6;
SELECT id FROM t WHERE j = JSON('{"c": "x", "a": {"b": null}}') AND id = 7;
-- msg: CREATE TABLE 1
-- msg: INSERT 7
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4
-- ID: 5
-- ID: 6
-- ID: 7

CREATE TABLE p (j JSON PRIMARY KEY);
CREATE TABLE c (j JSON REFERENCES p);
INSERT INTO p VALUES (JSON('{"a": [1]}'));
INSERT INTO c VALUES (JSON('{"a": [1.0]}'));
INSERT INTO c VALUES (JSON('{"a": [2]}'));
DELETE FROM p;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- error 23503: violates foreign key constraint: FOREIGN KEY (J) REFERENCES ":memory:".PUBLIC.P (J) on ":memory:".PUBLIC.C
-- error 23503: violates foreign key constraint: FOREIGN KEY (J) REFERENCES ":memory:".PUBLIC.P (J) on ":memory:".PUBLIC.C

/* flags */
SELECT j FROM (VALUES JSON('1')) AS t (j) GROUP BY j;
-- #flags F591, F641, F661, T801, T880
-- J: 1

/* flags */
SELECT DISTINCT j FROM (VALUES JSON('1')) AS t (j);
-- #flags F591, F641, F661, T801, T880
-- J: 1

/* flags */
CREATE TABLE t (id INT, j JSON UNIQUE, k JSON REFERENCES t (j));
-- #flags T591, T801, T880
-- msg: CREATE TABLE 1
