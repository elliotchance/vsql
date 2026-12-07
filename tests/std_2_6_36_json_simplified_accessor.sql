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
-- STEP: 1 DESCRIPTION: VALUES (COL1 JSON) = ROW(JSON('{"a": [1]}')."a"[0])

-- # A member accessor can come directly after a column that has a table (or a
-- # correlation name). Then the identifier chain is the column and the
-- # accessors (6.6, Syntax Rules, 9.b.iv.2 and 11).
/* flags */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"a": {"b": [1, 2]}}'));
SELECT t.j."a"."b", u.j."a"."b"[1], t.j."a"."b"."c"."d" FROM t, t AS u;
-- #flags T801
-- msg: CREATE TABLE 1
-- #flags T801
-- msg: INSERT 1
-- #flags T860
-- COL1: [1,2] COL2: 2 COL3: NULL

CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"a": 1}'));
SELECT (SELECT t.j."a" FROM (VALUES 1) AS v (x)) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: 1

-- # The column must be a JSON (it's refinable). Otherwise, the identifier
-- # chain is a column reference (6.6, Syntax Rules, 6).
CREATE TABLE t (j INT);
SELECT t.j."a" FROM t;
-- msg: CREATE TABLE 1
-- error 42703: no such column: ":memory:".T.J."a"

CREATE TABLE t (j INT);
SELECT t.j."a"."b"."c" FROM t;
-- msg: CREATE TABLE 1
-- error 42804: data type mismatch in JSON simplified accessor: expected JSON but got INTEGER

CREATE SCHEMA s;
CREATE TABLE s.t ("c" INT, "d" JSON, e INT);
INSERT INTO s.t VALUES (1, JSON('[2]'), 3);
SELECT s.t."c", s.t."d"[0], s.t.e, NOT TRUE FROM s.t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- c: 1 COL2: 2 E: 3 COL4: FALSE

-- # An identifier chain that is both is ambiguous (6.6, Syntax Rules, 9.c).
CREATE SCHEMA s;
CREATE TABLE s.t ("c" INT);
CREATE TABLE s (t JSON);
SELECT s.t."c" FROM s.t, s;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 42702: ambiguous column: S.T."c"

-- # The column reference can also be an outer reference.
CREATE SCHEMA s;
CREATE TABLE s.t ("c" INT);
CREATE TABLE s (t JSON);
SELECT (SELECT s.t."c" FROM s) FROM s.t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 42702: ambiguous column: S.T."c"

-- # An identifier chain that can't be a part of an SQL/JSON path is only a
-- # column reference.
CREATE SCHEMA s;
CREATE TABLE s.t ("a""b" INT);
INSERT INTO s.t VALUES (1);
SELECT s.t."a""b" FROM s.t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- a"b: 1

CREATE TABLE t (j JSON);
SELECT t.j."a"."b"."c""d" FROM t;
-- msg: CREATE TABLE 1
-- error 42601: syntax error: unexpected "d" at position 18 of SQL/JSON path

-- # An identifier chain that is a column reference is shown as one. A
-- # function can have a name with three parts.
CREATE TABLE t (a INT, CHECK (public.t."A" > 0));
INSERT INTO t VALUES (0);
-- msg: CREATE TABLE 1
-- error 23514: violates check constraint: CHECK (PUBLIC.T.A > 0) on ":memory:".PUBLIC.T

VALUES ":memory:".vsql."GCD"(12, 8);
-- COL1: 4

-- # An identifier chain that has more than four identifiers can't be a
-- # column reference (6.6, Syntax Rules, 5).
SELECT a.b."c"."d"."e" FROM (VALUES 1) AS t (x);
-- error 42601: syntax error: invalid column reference: A.B."c"."d"."e"

-- # The wildcard member accessor (.*) is the value of each member of an
-- # object. It needs Feature T862 (Conformance Rules, 4).
/* flags */
VALUES JSON('{"a": 1, "b": [2]}').*;
-- #flags F641, F661, T801, T860, T862, T864
-- COL1: [1,[2]]

-- # The values are in an array, unless there is only one value (WITH
-- # CONDITIONAL ARRAY WRAPPER). An empty object, or a
-- # value that isn't an object, is NULL. In lax mode, it's also each member of
-- # each object in an array.
/* types */
VALUES (JSON('{"a": 1}').*, JSON('{"a": {"b": 1}}').*, JSON('{}').*, JSON('1').*, JSON('[{"a": 1}, {"b": 2}]').*);
-- COL1: 1 (JSON) COL2: {"b":1} (JSON) COL3: NULL (JSON) COL4: NULL (JSON) COL5: [1,2] (JSON)

-- # It can be anywhere in a chain of accessors, and a space can come after
-- # the period.
VALUES (JSON('{"a": {"b": 1, "c": 2}}').*.*, JSON('{"a": [1, 2]}').*[1], JSON('{"a": {"b": 1}}').*."b", JSON('[{"a": 1}]')[*].*, JSON('{"a": 1}'). *);
-- COL1: [1,2] COL2: 2 COL3: 1 COL4: 1 COL5: 1

-- # It can come after a column, and after an identifier chain that is a
-- # column and member accessors. In a select list, an identifier chain
-- # followed by ".*" is all of the columns of a table (7.16, Syntax Rules, 9),
-- # so the accessor must be in parentheses there.
/* flags */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"a": {"b": 1, "c": 2}}'));
SELECT (j.*), (t.j.*), (t.j."a".*), (t.j).* FROM t WHERE t.j."a".* IS NOT NULL;
-- #flags T801
-- msg: CREATE TABLE 1
-- #flags T801
-- msg: INSERT 1
-- #flags T860, T862, T864
-- COL1: {"b":1,"c":2} COL2: {"b":1,"c":2} COL3: [1,2] COL4: {"b":1,"c":2}

CREATE TABLE t (j JSON);
SELECT j.* FROM t;
-- msg: CREATE TABLE 1
-- error 42P01: no such table: ":memory:".PUBLIC.J

CREATE SCHEMA s;
CREATE TABLE s.t ("c" JSON);
INSERT INTO s.t VALUES (JSON('{"a": 1, "b": 2}'));
SELECT (s.t."c".*) FROM s.t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: [1,2]

/* extensions V001-01 */
EXPLAIN VALUES JSON('{"a": [1]}').*[0];
-- STEP: 1 DESCRIPTION: VALUES (COL1 JSON) = ROW(JSON('{"a": [1]}').*[0])

-- # A key can be a word. Its case doesn't change, and it can be a key word.
-- # A key that's a word, or that has a "\" or a double quote, needs Feature
-- # T861 (Conformance Rules, 1).
/* flags */
VALUES (JSON('{"a": 1, "A": 2, "value": 3}').a, JSON('{"a": 1, "A": 2, "value": 3}').A, JSON('{"a": 1, "A": 2, "value": 3}').value);
-- #flags F641, F661, T801, T860, T861, T864
-- COL1: 1 COL2: 2 COL3: 3

/* flags */
VALUES JSON('{"aA": 1}')."a\u0041";
-- #flags F641, F661, T801, T860, T861, T864
-- COL1: 1

/* flags */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"Key": {"value": [1, 2]}}'));
SELECT t.j.Key.value[1], t.j."Key"[0], t.j.key FROM t;
-- #flags T801
-- msg: CREATE TABLE 1
-- #flags T801
-- msg: INSERT 1
-- #flags T860, T861
-- COL1: 2 COL2: {"value":[1,2]} COL3: NULL

/* flags */
CREATE SCHEMA s;
CREATE TABLE s.t (c JSON);
INSERT INTO s.t VALUES (JSON('[1]'));
SELECT s.t.c[0] FROM s.t;
-- #flags F171
-- msg: CREATE SCHEMA 1
-- #flags T801
-- msg: CREATE TABLE 1
-- #flags T801
-- msg: INSERT 1
-- #flags T860
-- COL1: 1

CREATE TABLE t (j INT);
SELECT t.j.value FROM t;
-- msg: CREATE TABLE 1
-- error 42804: data type mismatch in JSON simplified accessor: expected JSON but got INTEGER

SELECT x.y.z FROM (VALUES 1) AS v (x);
-- error 42703: no such column: ":memory:".X.Y.Z

/* flags */
CREATE SCHEMA s;
CREATE TABLE s.t (c JSON);
INSERT INTO s.t VALUES (JSON('[{"k": 1}]'));
SELECT s.t.c[0].k FROM s.t;
-- #flags F171
-- msg: CREATE SCHEMA 1
-- #flags T801
-- msg: CREATE TABLE 1
-- #flags T801
-- msg: INSERT 1
-- #flags T860, T861
-- COL1: 1

VALUES JSON('1').;
-- error 42601: syntax error: unexpected "." at line 1, column 17 near "('1')."

VALUES JSON('1').(1);
-- error 42601: syntax error: unexpected "." at line 1, column 17 near "('1').("

SELECT t.j.(1) FROM (VALUES 1) AS t (j);
-- error 42601: syntax error: unexpected "(" at line 1, column 12 near ".j.(1"

-- # A key can be a character string literal. It needs Feature T863, and also
-- # T861 if it has a "\" or a quote (Conformance Rules, 5 and 6).
/* flags */
VALUES JSON('{"a b": 1}').'a b';
-- #flags F641, F661, T801, T860, T863, T864
-- COL1: 1

/* flags */
VALUES JSON('{"aA": 1}').'a\u0041';
-- #flags F641, F661, T801, T860, T861, T863, T864
-- COL1: 1

/* flags */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"a b": [1, 2]}'));
SELECT t.j.'a b'[1] FROM t;
-- #flags T801
-- msg: CREATE TABLE 1
-- #flags T801
-- msg: INSERT 1
-- #flags T860, T863
-- COL1: 2

VALUES JSON('{}').'it''s';
-- error 42601: syntax error: unexpected "s" at position 11 of SQL/JSON path
