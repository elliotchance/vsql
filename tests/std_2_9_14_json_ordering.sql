-- # A JSON can be an operand of an ordering operation (9.14, Syntax Rules, 1),
-- # which is Feature T881 (9.14, Conformance Rules, 2). The SQL/JSON null is
-- # less than a scalar, a scalar is less than an array, and an array is less
-- # than an object (8.2, General Rules, 10.b). vsql puts strings before
-- # numbers, and numbers before Booleans (IA228).
CREATE TABLE t (id INT, j JSON);
INSERT INTO t VALUES (1, JSON('{"a": 1}')), (2, JSON('[2]')), (3, JSON('true')), (4, JSON('false')), (5, JSON('10')), (6, JSON('-1.5')), (7, JSON('"b"')), (8, JSON('"a"')), (9, JSON('null')), (10, NULL), (11, JSON('""')), (12, JSON('[]')), (13, JSON('{}')), (14, JSON('2.5e0'));
SELECT id, j FROM t ORDER BY j;
SELECT id FROM t ORDER BY j DESC NULLS LAST;
-- msg: CREATE TABLE 1
-- msg: INSERT 14
-- ID: 10 J: NULL
-- ID: 9 J: null
-- ID: 11 J: ""
-- ID: 8 J: "a"
-- ID: 7 J: "b"
-- ID: 6 J: -1.5
-- ID: 14 J: 2.5e0
-- ID: 5 J: 10
-- ID: 4 J: false
-- ID: 3 J: true
-- ID: 12 J: []
-- ID: 2 J: [2]
-- ID: 13 J: {}
-- ID: 1 J: {"a":1}
-- ID: 1
-- ID: 13
-- ID: 2
-- ID: 12
-- ID: 3
-- ID: 4
-- ID: 5
-- ID: 14
-- ID: 6
-- ID: 7
-- ID: 8
-- ID: 11
-- ID: 9
-- ID: 10

-- # Numbers compare by value, and strings compare their code points with no
-- # padding.
VALUES (JSON('1.50') < JSON('1.6'), JSON('-2') < JSON('-10'), JSON('1e-1') <= JSON('0.1'), JSON('"a"') < JSON('"a "'), JSON('"Z"') < JSON('"a"'), JSON('"é"') > JSON('"z"'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: TRUE COL5: TRUE COL6: TRUE

-- # Arrays compare their elements in order. An array that has the first
-- # elements of a longer array is less than it.
VALUES (JSON('[1, 3]') > JSON('[1, 2, 4]'), JSON('[1, 2]') < JSON('[1, 2, 0]'), JSON('[[1], 2]') < JSON('[[1, 0]]'), JSON('[1]') >= JSON('[1.0]'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: TRUE

-- # The order of objects that are not equivalent is implementation-defined
-- # (IA229). vsql sorts the members of each object by key and then by value,
-- # and compares them in that order, like arrays.
VALUES (JSON('{"a": 2}') < JSON('{"b": 1}'), JSON('{"a": 1}') < JSON('{"a": 2}'), JSON('{"b": 1, "a": 1}') < JSON('{"a": 2}'), JSON('{"a": 1}') < JSON('{"a": 1, "b": 0}'), JSON('{"a": 2, "a": 1}') < JSON('{"a": 1, "a": 3}'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: TRUE COL5: TRUE

-- # Each ordering operation.
CREATE TABLE t (id INT, j JSON);
INSERT INTO t VALUES (1, JSON('[1]')), (2, JSON('3')), (3, JSON('"x"')), (4, NULL);
SELECT MIN(j), MAX(j) FROM t;
SELECT id FROM t WHERE j BETWEEN JSON('"a"') AND JSON('10');
SELECT id FROM t WHERE j > ALL (SELECT j FROM t WHERE id > 1 AND id < 4);
SELECT id FROM t WHERE (id, j) >= (2, JSON('3'));
VALUES (GREATEST(JSON('1'), JSON('[]'), JSON('"z"')), LEAST(JSON('1'), JSON('[]'), JSON('"z"')));
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- warning 01003: null value eliminated in set function
-- COL1: "x" COL2: [1]
-- ID: 2
-- ID: 3
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4
-- COL1: [] COL2: "z"

-- # A JSON can be in an index, which keeps the values in order.
/* extensions V002-01 */
CREATE TABLE t (id INT, j JSON);
CREATE INDEX i ON t (j);
CREATE INDEX d ON t (j DESC, id);
INSERT INTO t VALUES (1, JSON('{"a": [1, null], "b": "x\u0000"}')), (2, JSON('[]')), (3, JSON('-1.25')), (4, JSON('true')), (5, JSON('""')), (6, JSON('null')), (7, JSON('{}'));
SELECT id FROM t WHERE j > JSON('false');
SELECT id FROM t WHERE j < JSON('0') ORDER BY j DESC;
SELECT id FROM t WHERE j = JSON('{"b": "x\u0000", "a": [1.0, null]}');
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: CREATE INDEX 1
-- msg: INSERT 7
-- ID: 1
-- ID: 7
-- ID: 2
-- ID: 4
-- ID: 3
-- ID: 5
-- ID: 6
-- ID: 1

/* flags */
VALUES JSON('1') < JSON('2');
-- #flags F641, F661, T801, T881
-- COL1: TRUE

/* flags */
SELECT j FROM (VALUES JSON('1')) AS t (j) ORDER BY j;
-- #flags F591, F641, F661, T801, T881
-- J: 1
