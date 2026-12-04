-- # ERROR(message) is a vsql extension (V414-01) that fails the statement with
-- # the message, as SQLSTATE 45000 (unhandled user-defined exception).

/* setup */
CREATE TABLE items (id INTEGER, qty INTEGER);
INSERT INTO items (id, qty) VALUES (1, 3), (2, -1);

VALUES ERROR('something went wrong');
-- error 45000: something went wrong

-- # It's only raised when it's evaluated, so it can stop a query when a row
-- # isn't what's expected.
SELECT id, CASE WHEN qty >= 0 THEN qty ELSE ERROR('negative qty for ' || CAST(id AS VARCHAR(10))) END AS qty FROM items WHERE id = 1;
SELECT id, CASE WHEN qty >= 0 THEN qty ELSE ERROR('negative qty for ' || CAST(id AS VARCHAR(10))) END AS qty FROM items;
-- ID: 1 QTY: 3
-- error 45000: negative qty for 2

VALUES CASE WHEN FALSE THEN ERROR('never') END;
SELECT ERROR('no rows') FROM items WHERE id = 3;
-- COL1: NULL

-- # It's never evaluated early, even if its message is constant, such as for
-- # the places of ROUND.
SELECT ROUND(qty, CASE WHEN qty > 0 THEN 0 ELSE ERROR('no places') END) FROM items WHERE id = 1;
-- COL1: 3

-- # Like NULL, it has the type of the other results of a CASE, IF or
-- # COALESCE. When there's no other result, it's a CHARACTER VARYING.
/* types */
/* extensions V401-01 */
SELECT CASE WHEN qty > 0 THEN qty ELSE ERROR('x') END, CASE WHEN qty < 0 THEN ERROR('x') ELSE 1.5 END, COALESCE(qty, ERROR('x')), COALESCE(qty, ERROR('x'), 2.5) FROM items WHERE id = 1;
VALUES IF(TRUE, ERROR('a'), ERROR('b'));
-- COL1: 3 (INTEGER) COL2: 1.5 (NUMERIC(2, 1)) COL3: 3 (INTEGER) COL4: 3.0 (NUMERIC(11, 1))
-- error 45000: a

/* types */
VALUES ROW(COALESCE(ERROR('a'), ERROR('b')));
-- error 45000: a

/* types */
SELECT CASE WHEN qty > 0 THEN NULL ELSE ERROR('x') END FROM items WHERE id = 1;
-- COL1: NULL (CHARACTER VARYING)

-- # The other results still need compatible types.
VALUES COALESCE(ERROR('x'), 1, 'a');
-- error 42804: data type mismatch in argument 3 of COALESCE: expected INTEGER but got CHARACTER(1)

-- # As the value of a column, it has the type of the column.
/* types */
INSERT INTO items (id, qty) VALUES (3, ERROR('no qty'));
UPDATE items SET qty = ERROR('no update') WHERE id = 1;
UPDATE items SET qty = ERROR('none') WHERE id = 4;
SELECT * FROM items;
-- error 45000: no qty
-- error 45000: no update
-- warning 02000: no data
-- msg: UPDATE 0
-- ID: 1 (INTEGER) QTY: 3 (INTEGER)
-- ID: 2 (INTEGER) QTY: -1 (INTEGER)

-- # It can be used in a CHECK constraint to explain what's wrong. The right
-- # side of an OR isn't evaluated when the left side is TRUE, and the right
-- # side of an AND isn't evaluated when the left side is FALSE.
CREATE TABLE t (x INT CHECK (x > 0 OR ERROR('x must be positive') IS NULL));
INSERT INTO t VALUES (1);
INSERT INTO t VALUES (-1);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 45000: x must be positive
-- X: 1

VALUES ROW(TRUE OR ERROR('a') IS NULL, FALSE AND ERROR('b') IS NULL, CAST(NULL AS BOOLEAN) OR TRUE, CAST(NULL AS BOOLEAN) AND FALSE);
VALUES FALSE OR ERROR('c') IS NULL;
VALUES TRUE AND ERROR('d') IS NULL;
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: FALSE
-- error 45000: c
-- error 45000: d

-- # ERROR(NULL) still fails, with the name of the condition as its message.
VALUES ERROR(CAST(NULL AS VARCHAR(10)));
-- error 45000: unhandled user-defined exception

-- # A dynamic parameter is a CHARACTER VARYING.
/* params 'bad value' */
VALUES ERROR(?);
-- #params VALUES ERROR('bad value')
-- error 45000: bad value

-- # The message must be a character string.
VALUES ERROR(123);
-- error 42883: function does not exist: ERROR(INTEGER)

-- # It has exactly one argument, and isn't an aggregate function.
VALUES ERROR();
VALUES ERROR('a', 'b');
SELECT ERROR(DISTINCT 'a') FROM items;
-- error 42883: ERROR has 0 arguments but needs 1 argument
-- error 42883: ERROR has 2 arguments but needs 1 argument
-- error 42601: syntax error: ERROR is not an aggregate function

-- # It's a routine of the VSQL schema.
VALUES VSQL.ERROR('qualified');
-- error 45000: qualified

-- # The flagger.
/* flags */
SELECT CASE WHEN qty > 0 THEN qty ELSE ERROR('x') END FROM items WHERE id = 1;
-- #flags V414-01
-- COL1: 3
