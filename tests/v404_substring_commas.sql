-- # SUBSTRING(s, start [, count]) (V404-20) is a vsql extension. It is the same
-- # as SUBSTRING(s FROM start [FOR count]), for character strings, binary
-- # strings and large objects.

/* setup */
CREATE TABLE t (id INT, s VARCHAR(10), c CHARACTER(5), l CLOB, b VARBINARY(10), f BLOB);
INSERT INTO t (id, s, c, l, b, f) VALUES (1, 'hello', 'ab', 'large', X'0102', X'010203'), (2, NULL, NULL, NULL, NULL, NULL);

-- # With and without the count.
/* extensions V404-20 */
/* types */
VALUES ROW(SUBSTRING('hello world', 3, 5), SUBSTRING('hello', 2));
-- COL1: llo w (CHARACTER VARYING(11)) COL2: ello (CHARACTER VARYING(5))

-- # The same rules as SUBSTRING with FROM and FOR: a start before 1 still
-- # counts towards the count, and characters are not bytes.
/* extensions V404-20 */
VALUES ROW(SUBSTRING('hello', 0, 3), SUBSTRING('hello', -5, 3), SUBSTRING('hello', 20), SUBSTRING('😊£x', 2, 1));
-- COL1: he COL2:  COL3:  COL4: £

/* extensions V404-20 */
VALUES SUBSTRING('hello', 2, -1);
-- error 22011: substring error

/* extensions V404-20 */
VALUES SUBSTRING('hello', 2.5);
-- error 42601: syntax error: SUBSTRING start position must be an exact numeric with scale 0, got NUMERIC(2, 1)

-- # Columns: the result is a varying string, a binary string or a large
-- # object, and NULL is NULL.
/* extensions V404-20 */
/* types */
SELECT id, SUBSTRING(s, 2, 2), SUBSTRING(c, 2), SUBSTRING(l, 2, 3), SUBSTRING(b, 2), SUBSTRING(f, 2, 1) FROM t ORDER BY id;
-- ID: 1 (INTEGER) COL2: el (CHARACTER VARYING(10)) COL3: b    (CHARACTER VARYING(5)) COL4: arg (CHARACTER LARGE OBJECT) COL5: 02 (BINARY VARYING(10)) COL6: 02 (BINARY LARGE OBJECT)
-- ID: 2 (INTEGER) COL2: NULL (CHARACTER VARYING(10)) COL3: NULL (CHARACTER VARYING(5)) COL4: NULL (CHARACTER LARGE OBJECT) COL5: NULL (BINARY VARYING(10)) COL6: NULL (BINARY LARGE OBJECT)

/* extensions V404-20 */
VALUES ROW(SUBSTRING(X'0102030405', 2, 3), SUBSTRING(X'0102030405', 4));
-- COL1: 020304 COL2: 0405

-- # It can be in any expression, such as a concatenation, an argument or a
-- # condition.
/* extensions V404-20 */
VALUES ROW(substring('hello', 1, 2) || SUBSTRING('hello', 4), CHAR_LENGTH(SUBSTRING('hello', 2)), SUBSTRING(SUBSTRING('hello', 2), 2, 2));
-- COL1: helo COL2: 4 COL3: ll

/* extensions V404-20 */
SELECT id FROM t WHERE SUBSTRING(s, 1, 1) = 'h' AND SUBSTRING(s, 2) LIKE 'el%';
-- ID: 1

-- # A dynamic parameter in the start or count is a whole number, like for
-- # SUBSTRING with FROM and FOR.
/* extensions V404-20 */
/* types */
/* params 2 3 */
VALUES SUBSTRING('hello', ?, ?);
-- #params VALUES SUBSTRING('hello', 2.0e0, 3.0e0)
-- COL1: ell (CHARACTER VARYING(5))

-- # SUBSTR is not a function in vsql.
VALUES SUBSTR('hello', 2);
-- error 42883: function does not exist: SUBSTR(CHARACTER(5), INTEGER)

-- # Syntax errors.
VALUES SUBSTRING('hello', 1 FOR 2);
-- error 42601: syntax error: unexpected FOR at line 1, column 29 near "'hello', 1 FOR 2"

VALUES SUBSTRING('hello', 1, 2, 3);
-- error 42601: syntax error: unexpected "," at line 1, column 31 near "1, 2, 3"

-- # The flagger. SUBSTRING with FROM is standard.
/* extensions V404-20 */
/* flags */
SELECT SUBSTRING(s, 2, 1), SUBSTRING(s FROM 2) FROM t WHERE id = 1;
-- #flags V404-20
-- COL1: e COL2: ello
