-- # JSON_VALUE is the SQL value of the scalar that a path finds. Without a
-- # RETURNING, it's a character string (Syntax Rules, 1). It's
-- # implementation-defined which one, and vsql uses VARCHAR(10485760).
/* types */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"name": "Bob", "age": 42, "price": 9.99, "ok": true}'));
SELECT JSON_VALUE(j, 'lax $.name'), JSON_VALUE(j, 'lax $.age'), JSON_VALUE(j, 'lax $.price'), JSON_VALUE(j, 'lax $.ok') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: Bob (CHARACTER VARYING(10485760)) COL2: 42 (CHARACTER VARYING(10485760)) COL3: 9.99 (CHARACTER VARYING(10485760)) COL4: TRUE (CHARACTER VARYING(10485760))

-- # RETURNING is the type of the result, which must be a character string, a
-- # number, a BOOLEAN or a datetime (Syntax Rules, 2 and 3). The scalar is cast
-- # to it (9.48, General Rules, 4.a.ii.3.B).
/* types */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"name": "Bob", "age": 42, "price": 9.99, "ok": true, "born": "1980-05-17"}'));
SELECT JSON_VALUE(j, 'lax $.name' RETURNING CHAR(5)), JSON_VALUE(j, 'lax $.age' RETURNING SMALLINT), JSON_VALUE(j, 'lax $.price' RETURNING NUMERIC(10, 3)), JSON_VALUE(j, 'lax $.ok' RETURNING BOOLEAN), JSON_VALUE(j, 'lax $.born' RETURNING DATE), JSON_VALUE(j, 'lax $.age' RETURNING DOUBLE PRECISION) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: Bob   (CHARACTER(5)) COL2: 42 (SMALLINT) COL3: 9.990 (NUMERIC(10, 3)) COL4: TRUE (BOOLEAN) COL5: 1980-05-17 (DATE) COL6: 42e0 (DOUBLE PRECISION)

VALUES JSON_VALUE(JSON('1'), 'lax $' RETURNING VARBINARY(10));
-- error 42804: data type mismatch in RETURNING: expected character string, number, BOOLEAN or datetime but got BINARY VARYING(10)

VALUES JSON_VALUE(JSON('1'), 'lax $' RETURNING JSON);
-- error 42804: data type mismatch in RETURNING: expected character string, number, BOOLEAN or datetime but got JSON

VALUES JSON_VALUE(JSON('1'), 'lax $' RETURNING INTERVAL DAY);
-- error 42804: data type mismatch in RETURNING: expected character string, number, BOOLEAN or datetime but got INTERVAL DAY(2)

-- # A NULL is NULL (General Rules, 2). The SQL/JSON null is also NULL (9.48,
-- # General Rules, 4.a.ii.2).
/* types */
VALUES (JSON_VALUE(CAST(NULL AS JSON), 'lax $' RETURNING INT), JSON_VALUE(JSON('null'), 'lax $' RETURNING INT));
-- COL1: NULL (INTEGER) COL2: NULL (INTEGER)

-- # The context item can also be JSON text (10.12).
VALUES JSON_VALUE('{"a": 1}', 'lax $.a');
-- COL1: 1

VALUES JSON_VALUE(1, 'lax $');
-- error 42804: data type mismatch in JSON_VALUE: expected JSON, character string or binary string but got INTEGER

-- # The path must be a character string literal.
VALUES JSON_VALUE(JSON('1'), CAST('lax $' AS VARCHAR(10)));
-- error 42601: syntax error: unexpected CAST at line 1, column 30 near "'1'), CAST("

-- # A dynamic parameter is a JSON.
/* params NULL JSON */
/* types */
VALUES JSON_VALUE(?, 'lax $');
-- #params VALUES JSON_VALUE(CAST(NULL AS JSON), 'lax $')
-- COL1: NULL (CHARACTER VARYING(10485760))

-- # By default, an empty result and an error are NULL (NULL ON EMPTY and NULL
-- # ON ERROR, Syntax Rules, 4 and 5).
VALUES (JSON_VALUE(JSON('{}'), 'lax $.a'), JSON_VALUE(JSON('[1, 2]'), 'lax $[*]'), JSON_VALUE(JSON('"a"'), 'lax $ * 2'));
-- COL1: NULL COL2: NULL COL3: NULL

-- # ON EMPTY is the result when the path finds no item, which is NULL, an
-- # error, or a DEFAULT (9.48, General Rules, 4.b). The error is 22035 (no
-- # SQL/JSON item). ON ERROR is the result of any error, which is also NULL,
-- # the error, or a DEFAULT (9.48, General Rules, 5). They need Feature T825.
VALUES (JSON_VALUE(JSON('{}'), 'lax $.a' DEFAULT 'x' ON EMPTY), JSON_VALUE(JSON('{}'), 'lax $.a' NULL ON EMPTY), JSON_VALUE(JSON('{}'), 'lax $.a' NULL ON ERROR), JSON_VALUE(JSON('[1, 2]'), 'lax $[*]' DEFAULT -1 ON ERROR));
-- COL1: x COL2: NULL COL3: NULL COL4: -1

/* flags */
VALUES JSON_VALUE(JSON('{}'), 'lax $.a' NULL ON EMPTY);
-- #flags F641, F661, T801, T821, T825
-- COL1: NULL

VALUES JSON_VALUE(JSON('{}'), 'lax $.a' ERROR ON EMPTY ERROR ON ERROR);
-- error 22035: no SQL/JSON item

-- # The item must be one scalar or the SQL/JSON null (9.48, General Rules,
-- # 4.a.i and 4.a.ii.1), and its type must be one that can be cast to the
-- # type of the result (9.48, General Rules, 4.a.ii.3.A).
VALUES (JSON_VALUE(JSON('{"a": [1]}'), 'lax $.a'), JSON_VALUE(JSON('{"a": {}}'), 'lax $.a'), JSON_VALUE(JSON('1'), 'lax $' RETURNING DATE));
-- COL1: NULL COL2: NULL COL3: NULL

VALUES JSON_VALUE(JSON('[1, 2]'), 'lax $[*]' ERROR ON ERROR);
-- error 22034: more than one SQL/JSON item

VALUES JSON_VALUE(JSON('{"a": [1]}'), 'lax $.a' ERROR ON ERROR);
-- error 2203F: SQL/JSON scalar required

VALUES JSON_VALUE(JSON('1'), 'lax $' RETURNING DATE ERROR ON ERROR);
-- error 2203G: SQL/JSON item cannot be cast to target type

VALUES (JSON_VALUE(JSON('{}'), 'lax $.a' ERROR ON EMPTY), JSON_VALUE(JSON('{}'), 'lax $.a' ERROR ON EMPTY DEFAULT 'e' ON ERROR));
-- COL1: NULL COL2: e

-- # The DEFAULT is cast to the type of the result (9.48, General Rules, 4.b.iii
-- # and 5.d). An error of the cast of the DEFAULT ON EMPTY is handled by ON
-- # ERROR, and an error of the cast of the DEFAULT ON ERROR is raised.
/* types */
VALUES (JSON_VALUE(JSON('{}'), 'lax $.a' RETURNING INT DEFAULT '12' ON EMPTY), JSON_VALUE(JSON('{}'), 'lax $.a' RETURNING NUMERIC(4, 1) DEFAULT +3 ON EMPTY), JSON_VALUE(JSON('"x"'), 'lax $' RETURNING BOOLEAN DEFAULT TRUE ON ERROR));
-- COL1: 12 (INTEGER) COL2: 3.0 (NUMERIC(4, 1)) COL3: TRUE (BOOLEAN)

VALUES (JSON_VALUE(JSON('{}'), 'lax $.a' RETURNING INT DEFAULT 'x' ON EMPTY), JSON_VALUE(JSON('{}'), 'lax $.a' RETURNING INT DEFAULT 'x' ON EMPTY DEFAULT 5 ON ERROR));
-- COL1: NULL COL2: 5

VALUES JSON_VALUE(JSON('{}'), 'lax $.a' RETURNING INT DEFAULT 'x' ON EMPTY ERROR ON ERROR);
-- error 22018: invalid character value for cast

VALUES JSON_VALUE(JSON('"x"'), 'lax $' RETURNING INT DEFAULT 'y' ON ERROR);
-- error 22018: invalid character value for cast

VALUES JSON_VALUE(JSON('{}'), 'lax $.a' RETURNING DATE DEFAULT 1 ON EMPTY);
-- error 42846: cannot coerce INTEGER to DATE

-- # A DEFAULT can be any value expression with Feature T826. Without it, a
-- # DEFAULT must be a literal.
/* flags */
CREATE TABLE t (j JSON, d INT);
INSERT INTO t VALUES (JSON('{}'), 7);
SELECT JSON_VALUE(j, 'lax $.a' DEFAULT d * 2 ON EMPTY) FROM t;
-- #flags T801
-- msg: CREATE TABLE 1
-- #flags T801
-- msg: INSERT 1
-- #flags T821, T825, T826
-- COL1: 14

/* params 5 */
VALUES JSON_VALUE(JSON('{}'), 'lax $.a' RETURNING INT DEFAULT ? ON EMPTY ERROR ON ERROR);
-- #params VALUES JSON_VALUE(JSON('{}'), 'lax $.a' RETURNING INT DEFAULT 5.0e0 ON EMPTY ERROR ON ERROR)
-- COL1: 5

/* params NULL INTEGER */
VALUES JSON_VALUE(JSON('[]'), 'lax $.a' NULL ON EMPTY DEFAULT ? ON ERROR);
-- #params VALUES JSON_VALUE(JSON('[]'), 'lax $.a' NULL ON EMPTY DEFAULT CAST(NULL AS INTEGER) ON ERROR)
-- COL1: NULL

-- # ON EMPTY must be before ON ERROR.
VALUES JSON_VALUE(JSON('{}'), 'lax $.a' NULL ON ERROR NULL ON EMPTY);
-- error 42601: syntax error: unexpected NULL at line 1, column 55 near "NULL ON ERROR NULL ON", expecting ")"

-- # vsql can't know which member of an object it finds when more than one
-- # member has the key, so JSON_VALUE is possibly non-deterministic (9.16,
-- # Syntax Rules, 1.g). It can't be in a CHECK constraint.
CREATE TABLE c (j JSON CHECK (JSON_VALUE(j, 'lax $.a') IS NOT NULL));
-- error 42601: syntax error: JSON_VALUE cannot be used in a CHECK constraint

-- # JSON_VALUE is shown with what it has.
/* extensions V001-01 */
CREATE TABLE t (j JSON, x INT);
EXPLAIN SELECT * FROM t WHERE x = JSON_VALUE(j, 'lax ''$''' RETURNING INT) OR x = JSON_VALUE(j, 'lax $' RETURNING INT DEFAULT 1 ON EMPTY ERROR ON ERROR) OR x = JSON_VALUE(j, 'lax $' RETURNING INT NULL ON ERROR);
-- msg: CREATE TABLE 1
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (J JSON, X INTEGER)
-- EXPLAIN: WHERE X = JSON_VALUE(J, 'lax ''$''' RETURNING INTEGER) OR X = JSON_VALUE(J, 'lax $' RETURNING INTEGER DEFAULT 1 ON EMPTY ERROR ON ERROR) OR X = JSON_VALUE(J, 'lax $' RETURNING INTEGER NULL ON ERROR)
-- EXPLAIN: EXPR (":memory:".PUBLIC.T.J JSON, ":memory:".PUBLIC.T.X INTEGER)
