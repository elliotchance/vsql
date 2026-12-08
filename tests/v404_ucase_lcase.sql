-- # UCASE and LCASE are vsql extensions (V404-22 and V404-23), other names for
-- # UPPER and LOWER, from MySQL. They have the same types and rules.

/* setup */
CREATE TABLE t (id INT, s VARCHAR(10), c CHARACTER(5), l CLOB);
INSERT INTO t (id, s, c, l) VALUES (1, 'Hello', 'Ab', 'MySQL'), (2, NULL, NULL, NULL);

/* types */
VALUES ROW(UCASE('Hello'), LCASE('Hello'));
-- COL1: HELLO (CHARACTER(5)) COL2: hello (CHARACTER(5))

-- # The result has the type of the argument, so a CHARACTER is still padded,
-- # and a CLOB is still a CLOB.
/* types */
SELECT id, UCASE(s), LCASE(s), UCASE(c), LCASE(c), UCASE(l), LCASE(l) FROM t ORDER BY id;
-- ID: 1 (INTEGER) COL2: HELLO (CHARACTER VARYING(10)) COL3: hello (CHARACTER VARYING(10)) COL4: AB    (CHARACTER(5)) COL5: ab    (CHARACTER(5)) COL6: MYSQL (CHARACTER LARGE OBJECT) COL7: mysql (CHARACTER LARGE OBJECT)
-- ID: 2 (INTEGER) COL2: NULL (CHARACTER VARYING(10)) COL3: NULL (CHARACTER VARYING(10)) COL4: NULL (CHARACTER(5)) COL5: NULL (CHARACTER(5)) COL6: NULL (CHARACTER LARGE OBJECT) COL7: NULL (CHARACTER LARGE OBJECT)

-- # The full Unicode case mappings are used, and a result that's longer than
-- # its type is truncated, like UPPER.
VALUES ROW(UCASE(CAST('straße' AS VARCHAR(10))), LCASE('ÀÉ'));
-- COL1: STRASSE COL2: àé

VALUES UCASE('straße');
-- warning 01004: string data, right truncation
-- COL1: STRASS

-- # They're routines of the VSQL schema.
VALUES ROW(VSQL.UCASE('abc'), VSQL.LCASE('ABC'));
-- COL1: ABC COL2: abc

-- # A dynamic parameter is a CHARACTER VARYING, like the argument of UPPER.
/* types */
/* params 'abc' 'DEF' */
VALUES ROW(UCASE(?), LCASE(?));
-- #params VALUES ROW(UCASE('abc'), LCASE('DEF'))
-- COL1: ABC (CHARACTER VARYING(10485760)) COL2: def (CHARACTER VARYING(10485760))

-- # A number isn't a string.
VALUES UCASE(123);
-- error 42883: function does not exist: UCASE(INTEGER)

VALUES LCASE(123);
-- error 42883: function does not exist: LCASE(INTEGER)

-- # The flagger.
/* flags */
SELECT UCASE(s), LCASE(s) FROM t WHERE id = 1;
-- #flags V404-22, V404-23
-- COL1: HELLO COL2: hello
