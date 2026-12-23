-- # JSON_TABLE has a row for each item that the path finds. The value of each
-- # column is found with its own path, from the item of the row (General
-- # Rules, 1.e.ii).
SELECT * FROM JSON_TABLE(JSON('[{"a": 1, "b": "x"}, {"a": 2, "b": "y"}]'), 'lax $[*]' COLUMNS (a INT PATH 'lax $.a', b VARCHAR(10) PATH 'lax $.b')) AS t;
-- A: 1 B: x
-- A: 2 B: y

-- # JSON_TABLE needs Feature T821 (Conformance Rules, 2).
/* flags */
SELECT * FROM JSON_TABLE(JSON('[1]'), 'lax $[*]' COLUMNS (x INT PATH 'lax $')) AS t;
-- #flags T801, T821
-- X: 1

-- # The type of each column is its data type. A FOR ORDINALITY column is the
-- # position of the item, starting at 1. Its type is INTEGER, which is
-- # implementation-defined (Syntax Rules, 2.b.i; General Rules, 1.e.ii.1).
/* types */
SELECT * FROM JSON_TABLE(JSON('["a", "b", "c"]'), 'lax $[*]' COLUMNS (n FOR ORDINALITY, s CHAR(3) PATH 'lax $')) AS t;
-- N: 1 (INTEGER) S: a   (CHARACTER(3))
-- N: 2 (INTEGER) S: b   (CHARACTER(3))
-- N: 3 (INTEGER) S: c   (CHARACTER(3))

-- # Without PATH, the path of a column is a member accessor with its name in
-- # lax mode (Syntax Rules, 1.e.v.2). The name has the characters of the
-- # column name as it's written, so a regular identifier isn't in upper case.
SELECT * FROM JSON_TABLE(JSON('{"price": 1.5, "Name": "Bob", "a\"b": true}'), 'lax $' COLUMNS (price NUMERIC(5, 2), "Name" VARCHAR(10), "a""b" BOOLEAN, other INT)) AS t;
-- PRICE: 1.50 Name: Bob a"b: TRUE OTHER: NULL

-- # The context item can be JSON text, and the path can have PASSING
-- # variables. A column path can't have a variable, because it has no PASSING
-- # clause (Syntax Rules, 1.e.vi).
SELECT * FROM JSON_TABLE('[[1, 2], [3]]', 'lax $[$I][*]' PASSING 0 AS i COLUMNS (x INT PATH 'lax $')) AS t;
-- X: 1
-- X: 2

SELECT * FROM JSON_TABLE('[1]', 'lax $[*]' PASSING 1 AS v COLUMNS (x INT PATH 'lax $V')) AS t;
-- error 42601: syntax error: unknown variable $V at position 5 of SQL/JSON path

-- # A NULL context item is an empty table (General Rules, 1.a).
SELECT * FROM JSON_TABLE(CAST(NULL AS JSON), 'lax $' COLUMNS (x INT PATH 'lax $')) AS t;

-- # JSON_TABLE is lateral, so it can refer to the tables before it in FROM
-- # (7.6, Syntax Rules, 20.a). It is read again for each row.
CREATE TABLE orders (id INT, doc JSON);
INSERT INTO orders VALUES (1, JSON('{"items": [{"sku": "a", "qty": 2}, {"sku": "b", "qty": 1}]}')), (2, JSON('{"items": []}')), (3, NULL), (4, JSON('{"items": [{"sku": "c"}]}'));
SELECT o.id, i.* FROM orders o, JSON_TABLE(o.doc, 'lax $.items[*]' COLUMNS (n FOR ORDINALITY, sku VARCHAR(5), qty INT)) AS i;
SELECT o.id, i.sku FROM orders o JOIN JSON_TABLE(o.doc, 'lax $.items[*]' COLUMNS (sku VARCHAR(5))) AS i ON i.sku <> 'a';
SELECT o.id, i.sku FROM orders o LEFT JOIN JSON_TABLE(o.doc, 'lax $.items[*]' COLUMNS (sku VARCHAR(5))) AS i ON TRUE;
SELECT o.id, i.sku FROM orders o CROSS JOIN JSON_TABLE(o.doc, 'lax $.items[*]' COLUMNS (sku VARCHAR(5))) AS i WHERE i.sku = 'c';
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- ID: 1 N: 1 SKU: a QTY: 2
-- ID: 1 N: 2 SKU: b QTY: 1
-- ID: 4 N: 1 SKU: c QTY: NULL
-- ID: 1 SKU: b
-- ID: 4 SKU: c
-- ID: 1 SKU: a
-- ID: 1 SKU: b
-- ID: 2 SKU: NULL
-- ID: 3 SKU: NULL
-- ID: 4 SKU: c
-- ID: 4 SKU: c

-- # A JSON_TABLE can refer to a JSON_TABLE before it, and to the tables before
-- # a join that contains it.
CREATE TABLE t (id INT, j JSON);
INSERT INTO t VALUES (1, JSON('{"a": [[1, 2], [3]]}'));
SELECT t.id, a.n, b.x FROM t, JSON_TABLE(t.j, 'lax $.a[*]' COLUMNS (n FOR ORDINALITY, arr JSON PATH 'lax $')) AS a, JSON_TABLE(a.arr, 'lax $[*]' COLUMNS (x INT PATH 'lax $')) AS b;
SELECT t.id, u.n FROM t CROSS JOIN ((VALUES 10) AS v (y) CROSS JOIN JSON_TABLE(t.j, 'lax $.a[*]' COLUMNS (n FOR ORDINALITY)) AS u);
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- ID: 1 N: 1 X: 1
-- ID: 1 N: 1 X: 2
-- ID: 1 N: 2 X: 3
-- ID: 1 N: 1
-- ID: 1 N: 2

-- # The left side of a RIGHT or FULL join isn't in scope (7.10, Syntax Rules,
-- # 4), and neither are the tables after it.
CREATE TABLE t (j JSON);
SELECT * FROM t RIGHT JOIN JSON_TABLE(t.j, 'lax $' COLUMNS (x INT PATH 'lax $')) AS u ON TRUE;
-- msg: CREATE TABLE 1
-- error 42703: no such column: ":memory:".PUBLIC.T.J

CREATE TABLE t (j JSON);
SELECT * FROM t FULL JOIN JSON_TABLE(JSON('[1]'), 'lax $[*]' COLUMNS (x INT PATH 'lax $')) AS u ON TRUE;
-- msg: CREATE TABLE 1
-- J: NULL X: 1

SELECT * FROM JSON_TABLE(JSON('[1]'), 'lax $[*]' COLUMNS (x INT PATH 'lax $')) AS u RIGHT JOIN (VALUES 2) AS v (y) ON TRUE;
-- X: 1 Y: 2

SELECT * FROM JSON_TABLE(t.j, 'lax $' COLUMNS (x INT PATH 'lax $')) AS u, (VALUES JSON('1')) AS t (j);
-- error 42703: no such column: ":memory:".PUBLIC.T.J

-- # It can refer to the columns of an outer query.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('[1, 2]')), (JSON('[3]'));
SELECT (SELECT SUM(x) FROM JSON_TABLE(t.j, 'lax $[*]' COLUMNS (x INT PATH 'lax $')) AS u) AS total FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- TOTAL: 3
-- TOTAL: 3

-- # A JSON_TABLE must have a correlation name (7.6, Format). It can have a
-- # derived column list.
SELECT * FROM JSON_TABLE(JSON('[1]'), 'lax $[*]' COLUMNS (x INT PATH 'lax $'));
-- error 42601: syntax error: JSON_TABLE needs a correlation name

SELECT * FROM JSON_TABLE(JSON('[1]'), 'lax $[*]' COLUMNS (x INT PATH 'lax $', n FOR ORDINALITY)) t (a, b);
-- A: 1 B: 1

-- # An aggregate function can't be an argument.
SELECT * FROM (VALUES '[1]') AS v (j), JSON_TABLE(MAX(v.j), 'lax $' COLUMNS (x INT PATH 'lax $')) AS t;
-- error 42601: syntax error: an aggregate function cannot be used in JSON_TABLE

-- # A regular column is found like JSON_VALUE. Its type must be a character
-- # string, a number, a BOOLEAN or a datetime (Syntax Rules, 1.e.ii).
SELECT * FROM JSON_TABLE(JSON('{"d": "2024-01-02", "b": true, "n": 1e1}'), 'lax $' COLUMNS (d DATE, b BOOLEAN, n DOUBLE PRECISION)) AS t;
-- D: 2024-01-02 B: TRUE N: 10e0

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (x BINARY(3))) AS t;
-- error 42804: data type mismatch in JSON_TABLE column X: expected character string, number, BOOLEAN or datetime but got BINARY(3)

-- # A regular column is NULL ON EMPTY and NULL ON ERROR by default (Syntax
-- # Rules, 1.e.iii and 1.e.iv.2). Each can be NULL, ERROR or DEFAULT, which
-- # needs Feature T825 (Conformance Rules, 6 and 7).
SELECT * FROM JSON_TABLE(JSON('[{"a": 1}, {"a": "x"}, {}, {"a": [1]}]'), 'lax $[*]' COLUMNS (a INT, b INT PATH 'lax $.a' DEFAULT -1 ON EMPTY DEFAULT -2 ON ERROR, c INT PATH 'lax $.a' NULL ON EMPTY NULL ON ERROR)) AS t;
-- A: 1 B: 1 C: 1
-- A: NULL B: -2 C: NULL
-- A: NULL B: -1 C: NULL
-- A: NULL B: -2 C: NULL

/* flags */
SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a INT DEFAULT 1 ON EMPTY)) AS t;
-- #flags T801, T821, T825
-- A: 1

/* flags */
SELECT * FROM JSON_TABLE(JSON('{"a": "x"}'), 'lax $' COLUMNS (a INT DEFAULT 1 + 1 ON ERROR)) AS t;
-- #flags T801, T821, T825, T826
-- A: 2

-- # An error of a column with ERROR ON ERROR is raised (General Rules,
-- # 1.e.ii.2.D), even when the JSON_TABLE has EMPTY ON ERROR.
SELECT * FROM JSON_TABLE(JSON('{"a": "x"}'), 'lax $' COLUMNS (a INT ERROR ON ERROR) EMPTY ON ERROR) AS t;
-- error 22018: invalid character value for cast

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a INT ERROR ON EMPTY ERROR ON ERROR)) AS t;
-- error 22035: no SQL/JSON item

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a INT ERROR ON EMPTY)) AS t;
-- A: NULL

-- # The default ON ERROR of a column is ERROR when the JSON_TABLE has ERROR ON
-- # ERROR (Syntax Rules, 1.e.iv.1 and 1.f.xi.1).
SELECT * FROM JSON_TABLE(JSON('{"a": "x"}'), 'lax $' COLUMNS (a INT) ERROR ON ERROR) AS t;
-- error 22018: invalid character value for cast

SELECT * FROM JSON_TABLE(JSON('{"a": [1, 2]}'), 'lax $' COLUMNS (a JSON PATH 'lax $.a[*]') ERROR ON ERROR) AS t;
-- error 22034: more than one SQL/JSON item

SELECT * FROM JSON_TABLE(JSON('{"a": [1, 2]}'), 'lax $' COLUMNS (a JSON PATH 'lax $.a[*]' NULL ON ERROR) ERROR ON ERROR) AS t;
-- A: NULL

-- # The DEFAULT can refer to the tables before the JSON_TABLE.
CREATE TABLE t (j JSON, d INT);
INSERT INTO t VALUES (JSON('{}'), 7);
SELECT u.* FROM t, JSON_TABLE(t.j, 'lax $' COLUMNS (a INT DEFAULT t.d ON EMPTY)) AS u;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: 7

-- # A DEFAULT must be castable to the type of the column.
SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a INT DEFAULT TRUE ON EMPTY)) AS t;
-- error 42846: cannot coerce BOOLEAN to INTEGER

-- # A JSON column, or one with FORMAT JSON, a wrapper, QUOTES, or an EMPTY
-- # ARRAY or EMPTY OBJECT behavior, is a formatted column. It's found like
-- # JSON_QUERY (General Rules, 1.e.ii.3).
/* types */
SELECT * FROM JSON_TABLE(JSON('{"a": [1, "x"], "s": "abc"}'), 'lax $' COLUMNS (a JSON, t VARCHAR(20) FORMAT JSON PATH 'lax $.a', w JSON PATH 'lax $.a[*]' WITH WRAPPER, s VARCHAR(5) FORMAT JSON OMIT QUOTES, k VARCHAR(5) FORMAT JSON PATH 'lax $.s' KEEP QUOTES ON SCALAR STRING)) AS t;
-- A: [1,"x"] (JSON) T: [1,"x"] (CHARACTER VARYING(20)) W: [1,"x"] (JSON) S: abc (CHARACTER VARYING(5)) K: "abc" (CHARACTER VARYING(5))

-- # FORMAT JSON of a JSON column needs Feature T851 (Conformance Rules, 10).
-- # A JSON column without FORMAT JSON, or a character string column with
-- # FORMAT JSON, isn't flagged with T851.
/* flags */
SELECT * FROM JSON_TABLE(JSON('{"a": 1}'), 'lax $' COLUMNS (a JSON FORMAT JSON)) AS t;
SELECT * FROM JSON_TABLE(JSON('{"a": 1}'), 'lax $' COLUMNS (NESTED PATH 'lax $' COLUMNS (a JSON FORMAT JSON))) AS t;
SELECT * FROM JSON_TABLE(JSON('{"a": 1}'), 'lax $' COLUMNS (a JSON, b VARCHAR(5) FORMAT JSON PATH 'lax $.a')) AS t;
-- #flags T801, T821, T851
-- A: 1
-- #flags T801, T821, T851
-- A: 1
-- #flags T801, T821
-- A: 1 B: 1

-- # A formatted column is NULL ON EMPTY and NULL ON ERROR by default (Syntax
-- # Rules, 1.f.x and 1.f.xi.2). Each can be NULL, ERROR, EMPTY ARRAY or EMPTY
-- # OBJECT.
SELECT * FROM JSON_TABLE(JSON('[{"a": [1, 2]}, {}]'), 'lax $[*]' COLUMNS (a JSON PATH 'lax $.a[*]', b JSON PATH 'lax $.a[*]' EMPTY ARRAY ON EMPTY EMPTY OBJECT ON ERROR, c VARCHAR(5) FORMAT JSON PATH 'lax $.a[*]' EMPTY OBJECT ON EMPTY EMPTY ARRAY ON ERROR)) AS t;
-- A: NULL B: {} C: []
-- A: NULL B: [] C: {}

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a JSON ERROR ON EMPTY NULL ON ERROR, b JSON NULL ON EMPTY)) AS t;
-- A: NULL B: NULL

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a JSON ERROR ON EMPTY ERROR ON ERROR)) AS t;
-- error 22035: no SQL/JSON item

SELECT * FROM JSON_TABLE(JSON('{"a": [1, 2]}'), 'lax $' COLUMNS (a VARCHAR(5) FORMAT JSON PATH 'lax $.a[*]' ERROR ON ERROR)) AS t;
-- error 22034: more than one SQL/JSON item

-- # A formatted column that isn't a JSON needs FORMAT JSON (Syntax Rules,
-- # 1.f.ii.1). Its type must be a JSON or a character string (Syntax Rules,
-- # 1.f.iv). A JSON can't have OMIT QUOTES (Syntax Rules, 1.f.ix), and a
-- # WITH wrapper can't have QUOTES (Syntax Rules, 1.f.vii). A formatted column
-- # can't have a DEFAULT.
SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a VARCHAR(5) WITH WRAPPER)) AS t;
-- error 42601: syntax error: the formatted column A needs FORMAT JSON

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a INT FORMAT JSON)) AS t;
-- error 42804: data type mismatch in JSON_TABLE column A: expected JSON or character string but got INTEGER

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a JSON OMIT QUOTES)) AS t;
-- error 42601: syntax error: OMIT QUOTES cannot be used for the JSON column A

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a JSON WITH WRAPPER KEEP QUOTES)) AS t;
-- error 42601: syntax error: QUOTES cannot be used with WITH UNCONDITIONAL ARRAY WRAPPER

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a JSON DEFAULT JSON('1') ON EMPTY)) AS t;
-- error 42601: syntax error: DEFAULT cannot be used for the formatted column A

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a JSON EMPTY ARRAY ON EMPTY DEFAULT JSON('1') ON ERROR)) AS t;
-- error 42601: syntax error: DEFAULT cannot be used for the formatted column A

SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (a JSON EMPTY ON EMPTY)) AS t;
-- error 42601: syntax error: unexpected ON at line 1, column 68 near "a JSON EMPTY ON EMPTY", expecting OBJECT or ARRAY

-- # NESTED PATH has a row for each item that its path finds in the item of its
-- # parent. A row of the parent without rows of the NESTED PATH has NULLs for
-- # its columns, because the implicit plan is OUTER (Syntax Rules, 1.i).
SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "tags": ["a", "b"]}, {"id": 2, "tags": []}, {"id": 3, "tags": [{"x": ["p", "q"]}]}]'), 'lax $[*]' COLUMNS (id INT, NESTED PATH 'lax $.tags[*]' COLUMNS (n FOR ORDINALITY, tag VARCHAR(5) PATH 'lax $', NESTED 'lax $.x[*]' AS deep COLUMNS (m FOR ORDINALITY, y VARCHAR(5) PATH 'lax $')), last INT PATH 'lax $.id')) AS t;
-- ID: 1 N: 1 TAG: a M: NULL Y: NULL LAST: 1
-- ID: 1 N: 2 TAG: b M: NULL Y: NULL LAST: 1
-- ID: 2 N: NULL TAG: NULL M: NULL Y: NULL LAST: 2
-- ID: 3 N: 1 TAG: NULL M: 1 Y: p LAST: 3
-- ID: 3 N: 1 TAG: NULL M: 2 Y: q LAST: 3

-- # The JSON_TABLE and each NESTED PATH can have a path name. The path names
-- # and the column names must all be different (Syntax Rules, 1.h).
SELECT * FROM JSON_TABLE(JSON('[[1]]'), 'lax $[*]' AS p COLUMNS (NESTED PATH 'lax $[*]' AS q COLUMNS (x INT PATH 'lax $'))) AS t;
-- X: 1

-- # The path of the JSON_TABLE, of a NESTED PATH and of a column can use the
-- # item methods (such as double()).
SELECT * FROM JSON_TABLE(JSON('["1.5", ["2"]]'), 'lax $[0].double()' COLUMNS (a DOUBLE PRECISION PATH 'lax $')) AS t;
SELECT * FROM JSON_TABLE(JSON('[["2", "3"]]'), 'lax $[*]' COLUMNS (NESTED PATH 'lax $[*].double()' COLUMNS (b DOUBLE PRECISION PATH 'lax $'))) AS t;
SELECT * FROM JSON_TABLE(JSON('[{"c": "4.5"}]'), 'lax $[*]' COLUMNS (c DOUBLE PRECISION PATH 'lax $.c.double()', d VARCHAR(10) FORMAT JSON PATH 'lax $.c.double()', e JSON FORMAT JSON PATH 'lax $.c.double()')) AS t;
-- A: 1.5e0
-- B: 2e0
-- B: 3e0
-- C: 4.5e0 D: 4.5e0 E: 4.5e0

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' AS x COLUMNS (x INT)) AS t;
-- error 42601: syntax error: X is specified more than once in JSON_TABLE

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' COLUMNS (NESTED PATH 'lax $' AS q COLUMNS (x INT), q INT)) AS t;
-- error 42601: syntax error: Q is specified more than once in JSON_TABLE

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' COLUMNS (x INT, NESTED PATH 'lax $' COLUMNS (x FOR ORDINALITY))) AS t;
-- error 42601: syntax error: X is specified more than once in JSON_TABLE

-- # A path name can only be in JSON_TABLE (10.14, Syntax Rules, 2.a).
VALUES JSON_VALUE(JSON('1'), 'lax $' AS p);
-- error 42601: syntax error: unexpected AS at line 1, column 38 near "), 'lax $' AS p"

-- # A COLUMNS can have more than one NESTED COLUMNS (siblings). Their rows are
-- # joined with UNION: the rows of each one, after the rows of the one before
-- # it, with NULLs for the columns of the others (Syntax Rules, 1.i.viii.3 and
-- # 1.k.iii.4). The siblings are joined with OUTER to their parent, so a row
-- # without rows of the siblings has NULLs (Syntax Rules, 1.k.iii.2).
SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2], "b": ["x"]}, {"id": 2, "a": [], "b": []}]'), 'lax $[*]' COLUMNS (id INT, NESTED PATH 'lax $.a[*]' COLUMNS (a INT PATH 'lax $'), NESTED PATH 'lax $.b[*]' COLUMNS (b VARCHAR(10) PATH 'lax $'))) AS t;
-- ID: 1 A: 1 B: NULL
-- ID: 1 A: 2 B: NULL
-- ID: 1 A: NULL B: x
-- ID: 2 A: NULL B: NULL

-- # Siblings need Feature T827 (Conformance Rules, 9), also when they are in a
-- # NESTED COLUMNS.
/* flags */
SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (NESTED PATH 'lax $' COLUMNS (x INT), NESTED PATH 'lax $' COLUMNS (y INT))) AS t;
-- #flags T801, T821, T827
-- X: NULL Y: NULL
-- X: NULL Y: NULL

/* flags */
SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (NESTED PATH 'lax $' COLUMNS (NESTED PATH 'lax $' COLUMNS (x INT), NESTED PATH 'lax $' COLUMNS (y INT)))) AS t;
-- #flags T801, T821, T827
-- X: NULL Y: NULL
-- X: NULL Y: NULL

-- # PLAN joins the NESTED COLUMNS in another way (Feature T824, Conformance
-- # Rules, 3). OUTER is the same as the implicit plan (Syntax Rules,
-- # 1.k.iii.2).
/* flags */
SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2]}, {"id": 2, "a": []}]'), 'lax $[*]' AS r COLUMNS (id INT, NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $')) PLAN (r OUTER pa)) AS t;
-- #flags T801, T821, T824
-- ID: 1 A: 1
-- ID: 1 A: 2
-- ID: 2 A: NULL

-- # INNER doesn't have a row without rows of the NESTED COLUMNS (Syntax Rules,
-- # 1.k.iii.3).
SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2]}, {"id": 2, "a": []}]'), 'lax $[*]' AS r COLUMNS (id INT, NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $')) PLAN (r INNER pa)) AS t;
-- ID: 1 A: 1
-- ID: 1 A: 2

-- # CROSS has each combination of the rows of the siblings (Syntax Rules,
-- # 1.k.iii.5), and UNION has the rows of each one, one after the other
-- # (Syntax Rules, 1.k.iii.4). With CROSS, a sibling without rows has no
-- # combinations.
SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2], "b": ["x", "y"]}, {"id": 2, "a": [3], "b": []}]'), 'lax $[*]' AS r COLUMNS (id INT, NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $'), NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b VARCHAR(10) PATH 'lax $')) PLAN (r OUTER (pa CROSS pb))) AS t;
-- ID: 1 A: 1 B: x
-- ID: 1 A: 1 B: y
-- ID: 1 A: 2 B: x
-- ID: 1 A: 2 B: y
-- ID: 2 A: NULL B: NULL

SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2], "b": ["x", "y"]}, {"id": 2, "a": [3], "b": []}]'), 'lax $[*]' AS r COLUMNS (id INT, NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $'), NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b VARCHAR(10) PATH 'lax $')) PLAN (r INNER (pb UNION pa))) AS t;
-- ID: 1 A: NULL B: x
-- ID: 1 A: NULL B: y
-- ID: 1 A: 1 B: NULL
-- ID: 1 A: 2 B: NULL
-- ID: 2 A: 3 B: NULL

-- # UNION and CROSS can be mixed with parentheses, and a NESTED COLUMNS can
-- # have its own plan.
SELECT * FROM JSON_TABLE(JSON('{"a": [1, 2], "b": ["x"], "c": [{"d": [true]}]}'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $'), NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b VARCHAR(10) PATH 'lax $'), NESTED PATH 'lax $.c[*]' AS pc COLUMNS (NESTED PATH 'lax $.d[*]' AS pd COLUMNS (d BOOLEAN PATH 'lax $'))) PLAN (r OUTER ((pa UNION pb) CROSS (pc INNER pd)))) AS t;
-- A: 1 B: NULL D: TRUE
-- A: 2 B: NULL D: TRUE
-- A: NULL B: x D: TRUE

SELECT * FROM JSON_TABLE(JSON('{"a": [1], "b": ["x"], "c": ["y"]}'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $'), NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b VARCHAR(10) PATH 'lax $'), NESTED PATH 'lax $.c[*]' AS pc COLUMNS (c VARCHAR(10) PATH 'lax $')) PLAN (r OUTER (pa CROSS pb CROSS (pc)))) AS t;
-- A: 1 B: x C: y

-- # The plan of a JSON_TABLE without NESTED COLUMNS is its path name.
SELECT * FROM JSON_TABLE(JSON('[1, 2]'), 'lax $[*]' AS r COLUMNS (x INT PATH 'lax $') PLAN ((r))) AS t;
-- X: 1
-- X: 2

-- # With a PLAN, the JSON_TABLE and each NESTED PATH must have a path name
-- # (Syntax Rules, 1.g.i). Each path name must be in the plan once (Syntax
-- # Rules, 1.j.i), and a path name after OUTER or INNER must be a child of the
-- # path name before it (Syntax Rules, 1.j.ii).
SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' COLUMNS (x INT) PLAN (r)) AS t;
-- error 42601: syntax error: PLAN requires a path name after the path of JSON_TABLE

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $' COLUMNS (x INT)) PLAN (r)) AS t;
-- error 42601: syntax error: PLAN requires a path name after each NESTED PATH

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $' AS pa COLUMNS (x INT)) PLAN (r)) AS t;
-- error 42601: syntax error: PA is not in PLAN

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' AS r COLUMNS (x INT) PLAN (r OUTER x)) AS t;
-- error 42601: syntax error: X is not a path name of JSON_TABLE

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $' AS pa COLUMNS (x INT)) PLAN (r OUTER (pa UNION pa))) AS t;
-- error 42601: syntax error: PA is specified more than once in PLAN

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $' AS pa COLUMNS (x INT)) PLAN (pa OUTER r)) AS t;
-- error 42601: syntax error: PA must be joined to R in PLAN

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $' AS pa COLUMNS (NESTED PATH 'lax $' AS pb COLUMNS (x INT))) PLAN (r OUTER (pa UNION pb))) AS t;
-- error 42601: syntax error: PB must be joined to PA in PLAN

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $' AS pa COLUMNS (x INT)) PLAN (r OUTER (pa OUTER r))) AS t;
-- error 42601: syntax error: R cannot be joined to PA in PLAN

-- # UNION and CROSS can't be mixed without parentheses.
SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $' AS pa COLUMNS (a INT), NESTED PATH 'lax $' AS pb COLUMNS (b INT), NESTED PATH 'lax $' AS pc COLUMNS (c INT)) PLAN (r OUTER (pa UNION pb CROSS pc))) AS t;
-- error 42601: syntax error: unexpected CROSS at line 1, column 216 near "pa UNION pb CROSS pc", expecting UNION or ")"

-- # PLAN DEFAULT changes the implicit plan (Feature T838, Conformance Rules,
-- # 4). INNER or OUTER joins each NESTED COLUMNS to its parent (Syntax Rules,
-- # 1.i.i), and UNION or CROSS joins the siblings (Syntax Rules, 1.i.ii).
/* flags */
SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2], "b": ["x"]}, {"id": 2, "a": [3], "b": []}]'), 'lax $[*]' COLUMNS (id INT, NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $'), NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b VARCHAR(10) PATH 'lax $')) PLAN DEFAULT (INNER)) AS t;
-- #flags T801, T821, T827, T838
-- ID: 1 A: 1 B: NULL
-- ID: 1 A: 2 B: NULL
-- ID: 1 A: NULL B: x
-- ID: 2 A: 3 B: NULL

SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2], "b": ["x"]}, {"id": 2, "a": [3], "b": []}]'), 'lax $[*]' COLUMNS (id INT, NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $'), NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b VARCHAR(10) PATH 'lax $')) PLAN DEFAULT (CROSS)) AS t;
-- ID: 1 A: 1 B: x
-- ID: 1 A: 2 B: x
-- ID: 2 A: NULL B: NULL

SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2], "b": ["x"]}, {"id": 2, "a": [3], "b": []}]'), 'lax $[*]' COLUMNS (id INT, NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $'), NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b VARCHAR(10) PATH 'lax $')) PLAN DEFAULT (CROSS, INNER)) AS t;
-- ID: 1 A: 1 B: x
-- ID: 1 A: 2 B: x

SELECT * FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2], "b": ["x"]}, {"id": 2, "a": [3], "b": []}]'), 'lax $[*]' COLUMNS (id INT, NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $'), NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b VARCHAR(10) PATH 'lax $')) PLAN DEFAULT (OUTER, UNION)) AS t;
-- ID: 1 A: 1 B: NULL
-- ID: 1 A: 2 B: NULL
-- ID: 1 A: NULL B: x
-- ID: 2 A: 3 B: NULL

-- # The default plan applies to each NESTED COLUMNS.
SELECT * FROM JSON_TABLE(JSON('[{"a": [{"id": 1, "b": []}, {"id": 2, "b": [true]}]}]'), 'lax $[*]' COLUMNS (NESTED PATH 'lax $.a[*]' AS pa COLUMNS (id INT, NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b BOOLEAN PATH 'lax $'))) PLAN DEFAULT (UNION, INNER)) AS t;
-- ID: 2 B: TRUE

-- # With PLAN DEFAULT, each NESTED PATH must have a path name (Syntax Rules,
-- # 1.g.i).
SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' COLUMNS (NESTED PATH 'lax $' COLUMNS (x INT)) PLAN DEFAULT (OUTER)) AS t;
-- error 42601: syntax error: PLAN requires a path name after each NESTED PATH

-- # The choices must be different kinds.
SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' COLUMNS (x INT) PLAN DEFAULT (OUTER, INNER)) AS t;
-- error 42601: syntax error: unexpected INNER at line 1, column 83 near "(OUTER, INNER)", expecting UNION or CROSS

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' COLUMNS (x INT) PLAN DEFAULT (CROSS, UNION)) AS t;
-- error 42601: syntax error: unexpected UNION at line 1, column 83 near "(CROSS, UNION)", expecting INNER or OUTER

SELECT * FROM JSON_TABLE(JSON('[]'), 'lax $' COLUMNS (x INT) PLAN DEFAULT ()) AS t;
-- error 42601: syntax error: unexpected ")" at line 1, column 76 near "PLAN DEFAULT ())", expecting INNER or OUTER or UNION or CROSS

-- # An error of a path is EMPTY ON ERROR by default (Syntax Rules, 1.b), so
-- # the table (or the rows of a NESTED PATH) is empty. ERROR ON ERROR raises
-- # it (General Rules, 1.e.i). This needs Feature T825 (Conformance Rules,
-- # 5).
SELECT * FROM JSON_TABLE('[1', 'lax $[*]' COLUMNS (x INT PATH 'lax $')) AS t;
SELECT * FROM JSON_TABLE(JSON('["a"]'), 'lax $[*] * 2' COLUMNS (x INT PATH 'lax $')) AS t;
SELECT * FROM JSON_TABLE(JSON('["a", 1]'), 'lax $[*]' COLUMNS (x JSON PATH 'lax $', NESTED PATH 'lax $ * 2' COLUMNS (y INT PATH 'lax $'))) AS t;
-- X: "a" Y: NULL
-- X: 1 Y: 2

/* flags */
SELECT * FROM JSON_TABLE(JSON('[1]'), 'lax $[*]' COLUMNS (x INT PATH 'lax $') EMPTY ON ERROR) AS t;
-- #flags T801, T821, T825
-- X: 1

SELECT * FROM JSON_TABLE('[1', 'lax $[*]' COLUMNS (x INT PATH 'lax $') ERROR ON ERROR) AS t;
-- error 22032: invalid JSON text: expected , or ] at position 3

SELECT * FROM JSON_TABLE(JSON('["a"]'), 'lax $[*]' COLUMNS (NESTED PATH 'lax $ * 2' COLUMNS (y INT PATH 'lax $')) ERROR ON ERROR) AS t;
-- error 22038: singleton SQL/JSON item required

-- # The context item must be a JSON or a character string.
SELECT * FROM JSON_TABLE(1, 'lax $' COLUMNS (x INT)) AS t;
-- error 42804: data type mismatch in JSON_TABLE: expected JSON, character string or binary string but got INTEGER

-- # JSON_TABLE isn't updatable (7.6, Syntax Rules, 21.a).
CREATE VIEW v AS SELECT * FROM JSON_TABLE(JSON('[1]'), 'lax $[*]' COLUMNS (x INT PATH 'lax $')) AS t;
INSERT INTO v VALUES (1);
-- msg: CREATE VIEW 1
-- error 42601: syntax error: view ":memory:".PUBLIC.V is not updatable

-- # It's shown in EXPLAIN, and in a view.
/* extensions V001-01 */
EXPLAIN SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' AS p PASSING 1 AS v COLUMNS (n FOR ORDINALITY, a INT PATH 'lax $.a' DEFAULT 1 ON EMPTY ERROR ON ERROR, b INT, c JSON FORMAT JSON PATH 'lax $.c' WITH CONDITIONAL ARRAY WRAPPER EMPTY ARRAY ON EMPTY NULL ON ERROR, d VARCHAR(5) FORMAT JSON OMIT QUOTES, NESTED PATH 'lax $.e' AS q COLUMNS (e INT, NESTED 'lax $.f' COLUMNS (f INT))) EMPTY ON ERROR) AS t WHERE a > 0;
-- STEP: 1 DESCRIPTION: JSON TABLE (N INTEGER, A INTEGER, B INTEGER, C JSON, D CHARACTER VARYING(5), E INTEGER, F INTEGER) = JSON_TABLE(JSON('{}'), 'lax $' AS P PASSING 1 AS V COLUMNS (N FOR ORDINALITY, A INTEGER PATH 'lax $.a' DEFAULT 1 ON EMPTY ERROR ON ERROR, B INTEGER, C JSON FORMAT JSON PATH 'lax $.c' WITH CONDITIONAL ARRAY WRAPPER EMPTY ARRAY ON EMPTY NULL ON ERROR, D CHARACTER VARYING(5) FORMAT JSON OMIT QUOTES, NESTED PATH 'lax $.e' AS Q COLUMNS (E INTEGER, NESTED PATH 'lax $.f' COLUMNS (F INTEGER))) EMPTY ON ERROR)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where A > 0
-- STEP: 4 DESCRIPTION: Calculate N, A, B, C, D, E, F from step 3

/* extensions V001-01 */
EXPLAIN SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' AS r COLUMNS (NESTED PATH 'lax $' AS pa COLUMNS (a INT), NESTED PATH 'lax $' AS pb COLUMNS (b INT), NESTED PATH 'lax $' AS pc COLUMNS (NESTED PATH 'lax $' AS pd COLUMNS (d INT))) PLAN (r INNER ((pa UNION pb) CROSS (pc OUTER pd)))) AS t;
-- STEP: 1 DESCRIPTION: JSON TABLE (A INTEGER, B INTEGER, D INTEGER) = JSON_TABLE(JSON('{}'), 'lax $' AS R COLUMNS (NESTED PATH 'lax $' AS PA COLUMNS (A INTEGER), NESTED PATH 'lax $' AS PB COLUMNS (B INTEGER), NESTED PATH 'lax $' AS PC COLUMNS (NESTED PATH 'lax $' AS PD COLUMNS (D INTEGER))) PLAN (R INNER ((PA UNION PB) CROSS (PC OUTER PD))))
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T
-- STEP: 3 DESCRIPTION: Calculate A, B, D from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (x INT) PLAN DEFAULT (inner, cross)) AS t;
-- STEP: 1 DESCRIPTION: JSON TABLE (X INTEGER) = JSON_TABLE(JSON('{}'), 'lax $' COLUMNS (X INTEGER) PLAN DEFAULT (INNER, CROSS))
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T
-- STEP: 3 DESCRIPTION: Calculate X from step 2

-- # A JSON_TABLE after a join can use a column of a table of the join that
-- # nothing else uses.
CREATE TABLE lj1 (id INT PRIMARY KEY);
CREATE TABLE lj2 (id INT PRIMARY KEY, j VARCHAR(50));
INSERT INTO lj1 VALUES (1);
INSERT INTO lj2 VALUES (1, '[1,2]');
SELECT lj1.id, jt.x FROM lj1 JOIN lj2 ON lj2.id = lj1.id CROSS JOIN JSON_TABLE(lj2.j, 'lax $[*]' COLUMNS (x INT PATH 'lax $')) AS jt;
SELECT jt.x FROM (SELECT id, j FROM lj2) AS d CROSS JOIN JSON_TABLE(d.j, 'lax $[*]' COLUMNS (x INT PATH 'lax $')) AS jt;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- ID: 1 X: 1
-- ID: 1 X: 2
-- X: 1
-- X: 2
