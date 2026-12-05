-- # JSON_EXISTS is TRUE if the path finds at least one item, and FALSE if it
-- # finds none (General Rules, 4.a).
CREATE TABLE t (id INT, j JSON);
INSERT INTO t VALUES (1, JSON('{"tags": ["a", "b"]}')), (2, JSON('{"tags": []}')), (3, JSON('{}')), (4, NULL);
SELECT id, JSON_EXISTS(j, 'lax $.tags[0]') FROM t;
SELECT id FROM t WHERE JSON_EXISTS(j, 'lax $.tags');
SELECT id FROM t WHERE NOT JSON_EXISTS(j, 'lax $.tags');
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- ID: 1 COL2: TRUE
-- ID: 2 COL2: FALSE
-- ID: 3 COL2: FALSE
-- ID: 4 COL2: UNKNOWN
-- ID: 1
-- ID: 2
-- ID: 3

-- # JSON_EXISTS needs Feature T821.
/* flags */
SELECT * FROM (VALUES 1) AS t (x) WHERE JSON_EXISTS(JSON('1'), 'lax $');
-- #flags F591, F641, F661, T801, T821
-- X: 1

-- # A NULL is UNKNOWN (General Rules, 1).
/* types */
VALUES (JSON_EXISTS(CAST(NULL AS JSON), 'lax $'), JSON_EXISTS(JSON('null'), 'lax $'));
-- COL1: UNKNOWN (BOOLEAN) COL2: TRUE (BOOLEAN)

-- # It can be an operand of AND, OR and IS.
VALUES (JSON_EXISTS(JSON('1'), 'lax $') AND TRUE, JSON_EXISTS(JSON('1'), 'lax $.a') IS FALSE);
-- COL1: TRUE COL2: TRUE

-- # The context item must be a JSON or JSON text (10.12).
VALUES JSON_EXISTS(1, 'lax $');
-- error 42804: data type mismatch in JSON_EXISTS: expected JSON, character string or binary string but got INTEGER

-- # JSON text that is not valid is an error, which is FALSE by default.
VALUES (JSON_EXISTS('[1]', 'lax $[0]'), JSON_EXISTS('[1', 'lax $[0]'));
-- COL1: TRUE COL2: FALSE

VALUES JSON_EXISTS('[1', 'lax $[0]' ERROR ON ERROR);
-- error 22032: invalid JSON text: expected , or ] at position 3

-- # ON ERROR is the result of an error, which is FALSE by default (Syntax
-- # Rules, 1). It can be TRUE, FALSE, UNKNOWN or ERROR (General Rules, 4.b),
-- # which needs Feature T825.
VALUES (JSON_EXISTS(JSON('"a"'), 'lax $ * 2'), JSON_EXISTS(JSON('"a"'), 'lax $ * 2' TRUE ON ERROR), JSON_EXISTS(JSON('"a"'), 'lax $ * 2' FALSE ON ERROR), JSON_EXISTS(JSON('"a"'), 'lax $ * 2' UNKNOWN ON ERROR), JSON_EXISTS(JSON('"a"'), 'lax $' ERROR ON ERROR));
-- COL1: FALSE COL2: TRUE COL3: FALSE COL4: UNKNOWN COL5: TRUE

/* flags */
SELECT * FROM (VALUES 1) AS t (x) WHERE JSON_EXISTS(JSON('"a"'), 'lax $' ERROR ON ERROR);
-- #flags F591, F641, F661, T801, T821, T825
-- X: 1

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ * 2' ERROR ON ERROR);
-- error 22038: singleton SQL/JSON item required

VALUES JSON_EXISTS(JSON('"a"'), 'lax $' ERROR ON EMPTY);
-- error 42601: syntax error: unexpected EMPTY at line 1, column 50 near "'lax $' ERROR ON EMPTY)", expecting ERROR

-- # A dynamic parameter is a JSON.
/* params NULL JSON */
VALUES JSON_EXISTS(?, 'lax $.a');
-- #params VALUES JSON_EXISTS(CAST(NULL AS JSON), 'lax $.a')
-- COL1: UNKNOWN

-- # vsql can't know which member of an object it finds when more than one
-- # member has the key, so JSON_EXISTS is possibly non-deterministic (9.16,
-- # Syntax Rules, 1.al). It can't be in a CHECK constraint.
CREATE TABLE c (j JSON CHECK (JSON_EXISTS(j, 'lax $.a')));
-- error 42601: syntax error: JSON_EXISTS cannot be used in a CHECK constraint

-- # JSON_EXISTS is shown with its ON ERROR, if it has one.
/* extensions V001-01 */
CREATE TABLE t (j JSON);
EXPLAIN SELECT * FROM t WHERE JSON_EXISTS(j, 'lax $') OR JSON_EXISTS(j, 'lax $' TRUE ON ERROR) OR JSON_EXISTS(j, 'lax $' FALSE ON ERROR) OR JSON_EXISTS(j, 'lax $' UNKNOWN ON ERROR) OR JSON_EXISTS(j, 'lax $' ERROR ON ERROR);
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where JSON_EXISTS(J, 'lax $') OR JSON_EXISTS(J, 'lax $' TRUE ON ERROR) OR JSON_EXISTS(J, 'lax $' FALSE ON ERROR) OR JSON_EXISTS(J, 'lax $' UNKNOWN ON ERROR) OR JSON_EXISTS(J, 'lax $' ERROR ON ERROR)
-- STEP: 3 DESCRIPTION: Calculate J from step 2
