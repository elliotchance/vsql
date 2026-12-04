-- # A JSON simplified accessor is the JSON value that its accessors find. It's
-- # the same as JSON_QUERY with the path 'lax $' and the accessors, WITH
-- # CONDITIONAL ARRAY WRAPPER, NULL ON EMPTY and NULL ON ERROR (Syntax Rules,
-- # 3.b).
/* types */
VALUES (JSON('{"a": [1, 2, 3]}')."a", JSON('[1, 2, 3]')[0], JSON('[1, 2, 3]')[last], JSON('[1, 2, 3]')[1 to 2], JSON('[1, 2, 3]')[*]);
-- COL1: [1,2,3] (JSON) COL2: 1 (JSON) COL3: 3 (JSON) COL4: [2,3] (JSON) COL5: [1,2,3] (JSON)

-- # The accessors can be in a chain. The key of a member accessor keeps its
-- # case.
VALUES (JSON('{"a": [{"b": "x"}, {"b": "y"}]}')."a"[1]."b", JSON('{"a": 1, "A": 2}')."a", JSON('{"a": 1, "A": 2}')."A");
-- COL1: "y" COL2: 1 COL3: 2

-- # Nothing (or an error) is NULL. In lax mode, a member accessor of an array
-- # is the member of each object in the array.
/* types */
VALUES (JSON('{"a": 1}')."b", JSON('[1]')[5], CAST(NULL AS JSON)[0], JSON('[{"a": 1}, {"a": 2}]')."a");
-- COL1: NULL (JSON) COL2: NULL (JSON) COL3: NULL (JSON) COL4: [1,2] (JSON)

-- # It can come after a column reference, an expression in parentheses or a
-- # function. It needs Feature T860, and also Feature T864 when it isn't after
-- # a column reference (Conformance Rules, 2 and 3).
/* flags */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('[[1, 2], [3]]'));
SELECT j[0][1] FROM t;
-- #flags T801
-- msg: CREATE TABLE 1
-- #flags T801
-- msg: INSERT 1
-- #flags T860
-- COL1: 2

/* flags */
VALUES (JSON('[1]'))[0];
-- #flags F641, F661, T801, T860, T864
-- COL1: 1

VALUES JSON_QUERY(JSON('[[1, 2]]'), 'lax $[0]')[1];
-- COL1: 2

-- # The value must be a JSON (Syntax Rules, 2).
VALUES '[1]'[0];
-- error 42804: data type mismatch in JSON simplified accessor: expected JSON but got CHARACTER(3)

-- # The accessors are a part of an SQL/JSON path.
VALUES JSON('[1]')[x];
-- error 42601: syntax error: unexpected "x" at position 7 of SQL/JSON path

VALUES JSON('[1]')[0;
-- error 42601: syntax error: unexpected end of statement at line 1, column 21 near "'[1]')[0"

-- # It's shown in EXPLAIN.
/* extensions V001-01 */
EXPLAIN VALUES JSON('{"a": [1]}')."a"[0];
-- EXPLAIN: VALUES (COL1 JSON) = ROW(JSON('{"a": [1]}')."a"[0])
