-- # JSON_QUERY is the JSON value that a path finds. The context item is always
-- # a JSON, so without a RETURNING, the result is a JSON (Syntax Rules, 1.a and
-- # 2).
/* types */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"name": "Bob", "tags": ["a", "b"], "address": {"city": "Paris"}, "age": 42}'));
SELECT JSON_QUERY(j, 'lax $.tags'), JSON_QUERY(j, 'lax $.address'), JSON_QUERY(j, 'lax $.name'), JSON_QUERY(j, 'lax $.age') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: ["a","b"] (JSON) COL2: {"city":"Paris"} (JSON) COL3: "Bob" (JSON) COL4: 42 (JSON)

/* flags */
VALUES JSON_QUERY(JSON('[1]'), 'lax $[0]');
-- flags: F641, F661, T801, T821, T828
-- COL1: 1

-- # The result is a JSON, so it can be stored in a JSON column.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON_QUERY(JSON('{"a": [1, {"b": 2}]}'), 'lax $.a'));
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- J: [1,{"b":2}]

-- # A NULL is NULL (General Rules, 1). The SQL/JSON null is a JSON value, so
-- # it's not NULL.
/* types */
VALUES (JSON_QUERY(CAST(NULL AS JSON), 'lax $'), JSON_QUERY(JSON('{"a": null}'), 'lax $.a'));
-- COL1: NULL (JSON) COL2: null (JSON)

-- # RETURNING must be a JSON. vsql doesn't support a character string yet
-- # (Feature T803).
/* types */
VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING JSON);
-- COL1: [1] (JSON)

VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10));
-- error 42804: data type mismatch in RETURNING: expected JSON but got CHARACTER VARYING(10)

VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING INT);
-- error 42804: data type mismatch in RETURNING: expected JSON but got INTEGER

-- # Without a wrapper, the path must find one item. More than one item is a
-- # 22034 error, which is NULL by default (Syntax Rules, 5 and 6; 9.44,
-- # General Rules, 4.c.iii).
VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $[*]');
-- COL1: NULL

VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' ERROR ON ERROR);
-- error 22034: more than one SQL/JSON item

/* flags */
VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' WITHOUT ARRAY WRAPPER EMPTY ARRAY ON ERROR);
-- flags: F641, F661, T801, T821, T825, T828, T829
-- COL1: []

VALUES (JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' WITHOUT WRAPPER EMPTY OBJECT ON ERROR), JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' NULL ON ERROR));
-- COL1: {} COL2: NULL

-- # WITH ARRAY WRAPPER puts the items in an array. It's UNCONDITIONAL unless
-- # it's CONDITIONAL, which only puts more than one item in an array, even if
-- # the one item is a scalar (Syntax Rules, 7; 9.44, General Rules, 4.a and
-- # 4.b).
VALUES (JSON_QUERY(JSON('[1, "a", {"b": null}]'), 'lax $[*]' WITH ARRAY WRAPPER), JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' WITH WRAPPER));
-- COL1: [1,"a",{"b":null}] COL2: [1,2]

VALUES (JSON_QUERY(JSON('[[1, 2]]'), 'lax $[0]' WITH UNCONDITIONAL ARRAY WRAPPER), JSON_QUERY(JSON('[[1, 2]]'), 'lax $[0]' WITH UNCONDITIONAL WRAPPER), JSON_QUERY(JSON('"a"'), 'lax $' WITH UNCONDITIONAL WRAPPER));
-- COL1: [[1,2]] COL2: [[1,2]] COL3: ["a"]

VALUES (JSON_QUERY(JSON('[[1, 2]]'), 'lax $[0]' WITH CONDITIONAL ARRAY WRAPPER), JSON_QUERY(JSON('"a"'), 'lax $' WITH CONDITIONAL WRAPPER), JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' WITH CONDITIONAL WRAPPER));
-- COL1: [1,2] COL2: "a" COL3: [1,2]

-- # The path finds nothing. That's NULL by default, even with a wrapper (Syntax
-- # Rules, 4; 9.44, General Rules, 4.a.i and 5.a.i).
/* types */
VALUES (JSON_QUERY(JSON('{}'), 'lax $.a'), JSON_QUERY(JSON('[]'), 'lax $[*]' WITH ARRAY WRAPPER));
-- COL1: NULL (JSON) COL2: NULL (JSON)

VALUES (JSON_QUERY(JSON('{}'), 'lax $.a' EMPTY ARRAY ON EMPTY), JSON_QUERY(JSON('{}'), 'lax $.a' EMPTY OBJECT ON EMPTY), JSON_QUERY(JSON('{}'), 'lax $.a' NULL ON EMPTY ERROR ON ERROR));
-- COL1: [] COL2: {} COL3: NULL

-- # ERROR ON EMPTY is a 22035 error, which is handled by ON ERROR (9.44,
-- # General Rules, 4.c.i.1 and 5.b).
VALUES JSON_QUERY(JSON('{}'), 'lax $.a' ERROR ON EMPTY);
-- COL1: NULL

VALUES JSON_QUERY(JSON('{}'), 'lax $.a' ERROR ON EMPTY EMPTY ARRAY ON ERROR);
-- COL1: []

VALUES JSON_QUERY(JSON('{}'), 'lax $.a' ERROR ON EMPTY ERROR ON ERROR);
-- error 22035: no SQL/JSON item

-- # An error of the path is the result of ON ERROR (General Rules, 3 and 6).
VALUES (JSON_QUERY(JSON('"a"'), 'lax $ * 2'), JSON_QUERY(JSON('"a"'), 'lax $ * 2' EMPTY OBJECT ON ERROR));
-- COL1: NULL COL2: {}

VALUES JSON_QUERY(JSON('"a"'), 'lax $ * 2' ERROR ON ERROR);
-- error 22038: singleton SQL/JSON item required

-- # KEEP QUOTES is the default. OMIT QUOTES needs a character string type
-- # (Syntax Rules, 3 and 9), so it can't be used yet. A WITH wrapper can't have
-- # QUOTES (Syntax Rules, 8).
VALUES (JSON_QUERY(JSON('"a"'), 'lax $' KEEP QUOTES), JSON_QUERY(JSON('"a"'), 'lax $' WITHOUT ARRAY WRAPPER KEEP QUOTES ON SCALAR STRING));
-- COL1: "a" COL2: "a"

VALUES JSON_QUERY(JSON('"a"'), 'lax $' OMIT QUOTES);
-- error 42601: syntax error: OMIT QUOTES needs RETURNING a character string

VALUES JSON_QUERY(JSON('"a"'), 'lax $' WITH ARRAY WRAPPER KEEP QUOTES);
-- error 42601: syntax error: QUOTES cannot be used with WITH UNCONDITIONAL ARRAY WRAPPER

VALUES JSON_QUERY(JSON('"a"'), 'lax $' WITH CONDITIONAL WRAPPER OMIT QUOTES);
-- error 42601: syntax error: QUOTES cannot be used with WITH CONDITIONAL ARRAY WRAPPER

-- # The path can have variables (10.14).
VALUES JSON_QUERY(JSON('[[1], [2, 3]]'), 'lax $[$I][*]' PASSING 1 AS i WITH ARRAY WRAPPER);
-- COL1: [2,3]

-- # The context item must be a JSON.
VALUES JSON_QUERY('[1]', 'lax $');
-- error 42804: data type mismatch in JSON_QUERY: expected JSON but got CHARACTER(3)

-- # EXPLAIN shows the options that are specified.
/* extensions V001-01 */
CREATE TABLE t (j JSON, x INT);
EXPLAIN SELECT * FROM t WHERE JSON_QUERY(j, 'lax $[$X]' PASSING x AS x RETURNING JSON WITH CONDITIONAL WRAPPER EMPTY ARRAY ON EMPTY ERROR ON ERROR) IS NULL OR JSON_QUERY(j, 'lax $' WITHOUT WRAPPER KEEP QUOTES EMPTY OBJECT ON ERROR) IS NULL;
-- msg: CREATE TABLE 1
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (J JSON, X INTEGER)
-- EXPLAIN: WHERE JSON_QUERY(J, 'lax $[$X]' PASSING X AS X RETURNING JSON WITH CONDITIONAL ARRAY WRAPPER EMPTY ARRAY ON EMPTY ERROR ON ERROR) IS NULL OR JSON_QUERY(J, 'lax $' WITHOUT ARRAY WRAPPER KEEP QUOTES EMPTY OBJECT ON ERROR) IS NULL
-- EXPLAIN: EXPR (":memory:".PUBLIC.T.J JSON, ":memory:".PUBLIC.T.X INTEGER)
