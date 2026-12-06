-- # JSON_SCALAR is a JSON that is the SQL/JSON scalar of a value (General
-- # Rules, 2.b). A character string is a string, which is not parsed as JSON
-- # text.
/* types */
VALUES (JSON_SCALAR('a"b'), JSON_SCALAR(''), JSON_SCALAR('[1]'));
-- COL1: "a\"b" (JSON) COL2: "" (JSON) COL3: "[1]" (JSON)

-- # A number keeps its digits and its scale. A REAL, a DOUBLE PRECISION and a
-- # number with an exponent are approximate.
VALUES (JSON_SCALAR(0), JSON_SCALAR(-12), JSON_SCALAR(1.50), JSON_SCALAR(CAST(1.5 AS DOUBLE PRECISION)), JSON_SCALAR(1e2), JSON_SCALAR(CAST(12345678901234 AS BIGINT)));
-- COL1: 0 COL2: -12 COL3: 1.50 COL4: 1.5e0 COL5: 100.0e0 COL6: 12345678901234

VALUES (JSON_SCALAR(TRUE), JSON_SCALAR(FALSE));
-- COL1: true COL2: false

-- # A datetime is an SQL/JSON datetime (General Rules, 2.b). It's shown as a
-- # string, but it's still a datetime in a path. In JSON_OBJECT and
-- # JSON_ARRAY a datetime is a string.
VALUES (JSON_SCALAR(DATE '2024-02-29'), JSON_SCALAR(TIMESTAMP '2024-02-29 10:20:30'), JSON_SCALAR(TIME '12:00:00+01:00'));
-- COL1: "2024-02-29" COL2: "2024-02-29T10:20:30" COL3: "12:00:00+0100"

VALUES (JSON_VALUE(JSON_SCALAR(DATE '2024-02-29'), 'lax $.type()'), JSON_VALUE(JSON_SCALAR(TIME '12:00:00'), 'lax $.type()'), JSON_VALUE(JSON_SCALAR(TIME '12:00:00+01:00'), 'lax $.type()'), JSON_VALUE(JSON_SCALAR(TIMESTAMP '2024-02-29 10:20:30.5'), 'lax $.type()'), JSON_VALUE(JSON_SCALAR(TIMESTAMP '2024-02-29 10:20:30+01:00'), 'lax $.type()'));
-- COL1: date COL2: time without time zone COL3: time with time zone COL4: timestamp without time zone COL5: timestamp with time zone

VALUES (JSON_VALUE(JSON_SCALAR(DATE '2024-02-29'), 'lax $' RETURNING DATE), JSON_EXISTS(JSON_SCALAR(DATE '2024-02-29'), 'lax $ ? (@ > $D)' PASSING DATE '2024-02-28' AS d), JSON_VALUE(JSON_ARRAY(DATE '2024-02-29'), 'lax $[0].type()'));
-- COL1: 2024-02-29 COL2: TRUE COL3: string

-- # A datetime can't be serialized as JSON text, so JSON_SERIALIZE is a 22032
-- # error.
VALUES JSON_SERIALIZE(JSON_SCALAR(DATE '2024-02-29'));
-- error 22032: invalid JSON text: an SQL/JSON datetime cannot be in JSON text

-- # A NULL is NULL, which isn't the SQL/JSON null (General Rules, 2.a).
/* types */
VALUES (JSON_SCALAR(CAST(NULL AS INT)), JSON_SCALAR(CAST(NULL AS VARCHAR(10))) IS NULL);
-- COL1: NULL (JSON) COL2: TRUE (BOOLEAN)

-- # The value must be a character string, a number, a BOOLEAN or a datetime
-- # (Syntax Rules, 2).
VALUES JSON_SCALAR(X'01');
-- error 42804: data type mismatch in JSON_SCALAR: expected character string, number, BOOLEAN or datetime but got BINARY(1)

VALUES JSON_SCALAR(INTERVAL '3' DAY);
-- error 42804: data type mismatch in JSON_SCALAR: expected character string, number, BOOLEAN or datetime but got INTERVAL DAY(2)

VALUES JSON_SCALAR(JSON('1'));
-- error 42804: data type mismatch in JSON_SCALAR: expected character string, number, BOOLEAN or datetime but got JSON

-- # A dynamic parameter is a character string.
/* params '[1]' */
VALUES JSON_SCALAR(?);
-- #params VALUES JSON_SCALAR('[1]')
-- COL1: "[1]"

-- # The result is a JSON (Syntax Rules, 1), so it can be in a column, in the
-- # other JSON functions and in JSON_SERIALIZE (6.39, Syntax Rules, 1).
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON_SCALAR(42));
SELECT j, JSON_VALUE(j, 'lax $' RETURNING INT) + 1, JSON_SERIALIZE(JSON_SCALAR('x')), JSON_ARRAY(JSON_SCALAR('x'), 'x') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- J: 42 COL2: 43 COL3: "x" COL4: ["x","x"]

-- # JSON_SCALAR is deterministic, so it can be in a CHECK constraint.
CREATE TABLE c (x INT CHECK (JSON_SCALAR(x) IS JSON SCALAR));
INSERT INTO c VALUES (1);
-- msg: CREATE TABLE 1
-- msg: INSERT 1

-- # JSON_SCALAR needs Feature T801 (Conformance Rules, 1).
/* flags */
VALUES JSON_SCALAR(1);
-- #flags F641, F661, T801
-- COL1: 1
