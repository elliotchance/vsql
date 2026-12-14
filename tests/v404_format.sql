-- # FORMAT is a vsql extension (V404-28) that builds a string from a template
-- # and arguments of any type, like format() of PostgreSQL.

/* setup */
CREATE TABLE t (id INT, name VARCHAR(20), n INT);
INSERT INTO t VALUES (1, 'Bob', 3), (2, NULL, NULL);

-- # %s is the value as text. The result is a CHARACTER VARYING.
/* types */
VALUES FORMAT('Hello %s, you have %s messages', 'Bob', 3);
-- COL1: Hello Bob, you have 3 messages (CHARACTER VARYING)

SELECT FORMAT('%s has %s', name, n) FROM t WHERE id = 1;
-- COL1: Bob has 3

-- # A template without specifiers, and arguments that aren't used.
VALUES ROW(FORMAT('plain'), FORMAT(''), FORMAT('a', 1, 2));
-- COL1: plain COL2:  COL3: a

-- # Each value is the text that vsql shows for it, like PostgreSQL: a datetime
-- # or interval has no keyword, a binary string is its hexadecimal digits, and
-- # a JSON is JSON text. A CHARACTER keeps its padding.
VALUES FORMAT('%s|%s|%s|%s|%s|%s', CAST('ab' AS CHARACTER(4)), 1.50, 2.5e0, TRUE, DATE '2026-12-14', INTERVAL '3' DAY);
-- COL1: ab  |1.50|2.5e0|TRUE|2026-12-14|3

VALUES FORMAT('%s|%s|%s', X'DEADBEEF', JSON('{"a": [1, 2]}'), CAST('big' AS CLOB));
-- COL1: DEADBEEF|{"a":[1,2]}|big

-- # A NULL template is NULL.
/* types */
VALUES FORMAT(CAST(NULL AS VARCHAR(10)), 'a');
-- COL1: NULL (CHARACTER VARYING)

-- # A NULL argument is an empty string for %s, and NULL for %L.
SELECT FORMAT('[%s] [%L]', name, name) FROM t WHERE id = 2;
-- COL1: [] [NULL]

-- # %% is one %.
VALUES FORMAT('100%% of %s%%', 'x');
-- COL1: 100% of x%

-- # %I is a delimited identifier, like QUOTE_IDENT, and %L is a literal, like
-- # QUOTE.
VALUES FORMAT('SELECT * FROM %I WHERE x = %L', 'my "table"', 'it''s');
-- COL1: SELECT * FROM "my ""table""" WHERE x = 'it''s'

VALUES FORMAT('%I %L %L %L', 42, 42, 1.5e0, DATE '2026-12-14');
-- COL1: "42" 42 1.5e0 DATE '2026-12-14'

-- # A NULL or empty identifier is an error.
SELECT FORMAT('%I', name) FROM t WHERE id = 2;
-- error 22004: null value not allowed: FORMAT: an identifier cannot be NULL

VALUES FORMAT('%I', '');
-- error 22023: invalid parameter value: FORMAT: an identifier can't be empty

-- # A position (from 1) picks the argument. A specifier without one takes the
-- # argument after the last one used.
VALUES FORMAT('%2$s %1$s', 'a', 'b');
-- COL1: b a

VALUES FORMAT('%1$s %s %3$s %1$s %s', 'a', 'b', 'c');
-- COL1: a b c a b

-- # A width pads with spaces on the left, or on the right with -. It counts
-- # characters, and never cuts the value.
VALUES FORMAT('[%5s] [%-5s] [%2s] [%3s] [%--4s]', 'ab', 'ab', 'abc', '😊', 'x');
-- COL1: [   ab] [ab   ] [abc] [  😊] [x   ]

-- # * takes the width from the next argument, or from a position. A negative
-- # width is on the right, and a NULL width is 0.
VALUES FORMAT('[%*s] [%-*s] [%*s] [%*s]', 4, 'a', 4, 'b', -4, 'c', CAST(NULL AS INT), 'd');
-- COL1: [   a] [b   ] [c   ] [d]

VALUES FORMAT('[%1$*2$s] [%2$s] [%3$*2$s]', 'ab', 5, 3);
-- COL1: [   ab] [5] [    3]

-- # The width argument counts as used, so the next value is after it.
VALUES FORMAT('[%*3$s]', 'ab', 5, 3, 'cd');
-- COL1: [ cd]

VALUES FORMAT('[%1$*2$s] [%-*s]', 'ab', 5, 3);
-- COL1: [   ab] [3    ]

-- # A width argument can also be a character string, that is cast to an
-- # integer.
VALUES FORMAT('[%*s] [%*s]', CAST(3 AS SMALLINT), 'a', '3', 'b');
-- COL1: [  a] [  b]

VALUES FORMAT('%*s', 'x', 'a');
-- error 22018: invalid character value for cast

VALUES FORMAT('%*s', 1.5, 'a');
-- error 22023: invalid parameter value: FORMAT: a width must be an integer, not NUMERIC(2, 1)

-- # The errors of a template.
VALUES FORMAT('50%');
-- error 22023: invalid parameter value: FORMAT: unterminated type specifier, use %% for a single %

VALUES FORMAT('%5');
-- error 22023: invalid parameter value: FORMAT: unterminated type specifier, use %% for a single %

VALUES FORMAT('%1$', 'a');
-- error 22023: invalid parameter value: FORMAT: unterminated type specifier, use %% for a single %

VALUES FORMAT('%-', 'a');
-- error 22023: invalid parameter value: FORMAT: unterminated type specifier, use %% for a single %

VALUES FORMAT('%*', 'a');
-- error 22023: invalid parameter value: FORMAT: unterminated type specifier, use %% for a single %

VALUES FORMAT('%d', 1);
-- error 22023: invalid parameter value: FORMAT: unrecognized type specifier "d", use %% for a single %

VALUES FORMAT('%5-s', 'a');
-- error 22023: invalid parameter value: FORMAT: unrecognized type specifier "-", use %% for a single %

VALUES FORMAT('%0$s', 'a');
-- error 22023: invalid parameter value: FORMAT: the arguments are numbered from 1, not 0

VALUES FORMAT('%*0$s', 1, 'a');
-- error 22023: invalid parameter value: FORMAT: the arguments are numbered from 1, not 0

VALUES FORMAT('%*2s', 1, 'a');
-- error 22023: invalid parameter value: FORMAT: the position of a width argument must end with "$"

VALUES FORMAT('%s %s', 'a');
-- error 22023: invalid parameter value: FORMAT: too few arguments

VALUES FORMAT('%3$s', 'a');
-- error 22023: invalid parameter value: FORMAT: too few arguments

VALUES FORMAT('%*s');
-- error 22023: invalid parameter value: FORMAT: too few arguments

-- # A number in a specifier must fit in an INTEGER, and a width can't be more
-- # than the longest CHARACTER VARYING.
VALUES FORMAT('%2147483648s', 'a');
-- error 22003: numeric value out of range

VALUES FORMAT('%10485761s', 'a');
-- error 22001: string data right truncation for CHARACTER VARYING(10485760)

VALUES FORMAT('%*s', -10485761, 'a');
-- error 22001: string data right truncation for CHARACTER VARYING(10485760)

VALUES CHAR_LENGTH(FORMAT('%10485760s', 'a'));
-- COL1: 10485760

VALUES FORMAT('%s%s', REPEAT('a', 10485760), 'b');
-- error 22001: string data right truncation for CHARACTER VARYING(10485760)

-- # The template must be a character string, and there must be one.
VALUES FORMAT(1, 2);
-- error 42883: function does not exist: FORMAT(INTEGER, INTEGER)

VALUES FORMAT();
-- error 42883: FORMAT has 0 arguments but needs at least 1 argument

SELECT FORMAT(DISTINCT name) FROM t;
-- error 42601: syntax error: FORMAT is not an aggregate function

-- # A dynamic parameter is a CHARACTER VARYING.
/* params 'x=%s' 'y' */
/* types */
VALUES FORMAT(?, ?);
-- #params VALUES FORMAT('x=%s', 'y')
-- COL1: x=y (CHARACTER VARYING)

-- # It's a routine of the VSQL schema, and FORMAT isn't reserved.
VALUES VSQL.FORMAT('%s!', 'hi');
-- COL1: hi!

CREATE TABLE format (format INT);
INSERT INTO format (format) VALUES (1);
SELECT format FROM format;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- FORMAT: 1

-- # The flagger.
/* flags */
SELECT FORMAT('%s', name) FROM t WHERE id = 1;
-- #flags V404-28
-- COL1: Bob
