-- # Two JSON values are equal if they are equivalent (4.48.3, SQL/JSON data
-- # model, and 8.2, General Rules, 10.a). Numbers compare as SQL numbers, so
-- # an exact number and an approximate number can be equal.
VALUES (JSON('1.50') = JSON('1.5'), JSON('1') = JSON('1e0'), JSON('-0') = JSON('0'), JSON('12345678901') = JSON('12345678901.0'), JSON('2') = JSON('3'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: TRUE COL5: FALSE

-- # An approximate number is compared as the shortest exact number that has
-- # the same approximate value.
VALUES (JSON('1e-1') = JSON('0.1'), JSON('0.1e0') = JSON('0.10000000000000001'), JSON('-2.5e300') = JSON('-25e299'), JSON('-0e0') = JSON('0'), JSON('1e-1') = JSON('0.2e0'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: TRUE COL5: FALSE

-- # Strings compare their code points, with no padding.
VALUES (JSON('"a"') = JSON('"a"'), JSON('"a"') = JSON('"a "'), JSON('"é"') = JSON('"é"'), JSON('""') = JSON('""'), JSON('""') = JSON('" "'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: TRUE COL5: FALSE

-- # Booleans and the SQL/JSON null.
VALUES (JSON('true') = JSON('true'), JSON('true') = JSON('false'), JSON('null') = JSON('null'), JSON('null') = JSON('false'), JSON('0') = JSON('false'), JSON('"1"') = JSON('1'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: FALSE COL5: FALSE COL6: FALSE

-- # Arrays are equal if they have equal elements in the same order.
VALUES (JSON('[1, [2, "x"]]') = JSON('[1.0, [2, "x"]]'), JSON('[1, 2]') = JSON('[2, 1]'), JSON('[1, 2]') = JSON('[1, 2, 3]'), JSON('[]') = JSON('[]'), JSON('[]') = JSON('{}'), JSON('[1]') = JSON('1'));
-- COL1: TRUE COL2: FALSE COL3: FALSE COL4: TRUE COL5: FALSE COL6: FALSE

-- # Objects are equal if each member has an equal member in the other object,
-- # in any order. A key can be in an object more than once.
VALUES (JSON('{"a": 1, "b": [true]}') = JSON('{"b": [true], "a": 1.0}'), JSON('{"a": 1}') = JSON('{"a": 2}'), JSON('{"a": 1}') = JSON('{"b": 1}'), JSON('{"a": 1}') = JSON('{"a": 1, "b": 2}'), JSON('{}') = JSON('{}'));
-- COL1: TRUE COL2: FALSE COL3: FALSE COL4: FALSE COL5: TRUE

VALUES (JSON('{"a": 2, "a": 1}') = JSON('{"a": 1, "a": 2}'), JSON('{"a": [3], "b": 0, "a": 2, "a": 1}') = JSON('{"a": 1, "b": 0, "a": [3], "a": 2}'), JSON('{"a": 1, "a": 1}') = JSON('{"a": 1}'), JSON('{"a": 1, "a": 1}') = JSON('{"a": 1, "a": 2}'));
-- COL1: TRUE COL2: TRUE COL3: FALSE COL4: FALSE

-- # A NULL is not the SQL/JSON null, and a comparison with a NULL is unknown.
VALUES (JSON('null') = CAST(NULL AS JSON), CAST(NULL AS JSON) <> CAST(NULL AS JSON), JSON('null') <> JSON('1'));
-- COL1: UNKNOWN COL2: UNKNOWN COL3: TRUE

-- # A JSON can be in each equality operation (9.11, Syntax Rules, 1).
CREATE TABLE t (id INT, j JSON);
INSERT INTO t VALUES (1, JSON('{"a": [1, 2]}')), (2, JSON('[1, 2]')), (3, JSON('"x"')), (4, NULL);
SELECT id FROM t WHERE j = JSON('{"a": [1.0, 2]}');
SELECT id FROM t WHERE j <> JSON('[1, 2]');
SELECT id FROM t WHERE j IN (JSON('"x"'), JSON('[1, 2]'));
SELECT id FROM t WHERE j NOT IN (JSON('"x"'));
SELECT id, j IS DISTINCT FROM JSON('"x"'), j IS NOT DISTINCT FROM CAST(NULL AS JSON) FROM t;
SELECT id, NULLIF(j, JSON('"x"')) FROM t;
SELECT id FROM t WHERE (id, j) = (2, JSON('[1, 2]'));
SELECT id FROM t WHERE j = ANY (SELECT j FROM t WHERE id > 1);
SELECT id, CASE j WHEN JSON('"x"') THEN 'x' ELSE 'other' END FROM t;
SELECT a.id, b.id FROM t a JOIN t b USING (j);
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- ID: 1
-- ID: 1
-- ID: 3
-- ID: 2
-- ID: 3
-- ID: 1
-- ID: 2
-- ID: 1 COL2: TRUE COL3: FALSE
-- ID: 2 COL2: TRUE COL3: FALSE
-- ID: 3 COL2: FALSE COL3: FALSE
-- ID: 4 COL2: TRUE COL3: TRUE
-- ID: 1 COL2: {"a":[1,2]}
-- ID: 2 COL2: [1,2]
-- ID: 3 COL2: NULL
-- ID: 4 COL2: NULL
-- ID: 2
-- ID: 2
-- ID: 3
-- ID: 1 COL2: other
-- ID: 2 COL2: other
-- ID: 3 COL2: x
-- ID: 4 COL2: other
-- ID: 1 ID: 1
-- ID: 2 ID: 2
-- ID: 3 ID: 3

-- # A long value is compared like any other.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('["abcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghij", "abcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghij"]'));
SELECT a.j = b.j, a.j = JSON('[]') FROM t a, t b;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: TRUE COL2: FALSE

-- # A JSON can only be compared with a JSON.
VALUES JSON('1') = 1;
VALUES JSON('"a"') = 'a';
VALUES NULLIF(JSON('1'), 1);
-- error 42883: cannot compare JSON and INTEGER
-- error 42883: cannot compare JSON and CHARACTER(1)
-- error 42804: data type mismatch in NULLIF: expected JSON but got INTEGER

/* flags */
VALUES JSON('1') = JSON('1');
-- #flags F641, F661, T801, T879
-- COL1: TRUE

/* flags */
VALUES NULLIF(JSON('1'), JSON('2'));
-- #flags F641, F661, T801, T879
-- COL1: 1
