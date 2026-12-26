-- # CREATE OR REPLACE FUNCTION is a vsql extension (V122-01). It creates the
-- # function when there is none with the name, and replaces it when there is.
/* extensions V122-01 */
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x + 1;
VALUES f(1);
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x + 2;
VALUES f(1);
-- msg: CREATE FUNCTION 1
-- COL1: 2
-- msg: CREATE FUNCTION 1
-- COL1: 3

/* extensions V122-01 */
/* flags */
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
-- #flags V122-01
-- msg: CREATE FUNCTION 1

-- # The words can be in any case.
/* extensions V122-01 */
create or replace function f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
VALUES f(5);
-- msg: CREATE FUNCTION 1
-- COL1: 5

-- # Without OR REPLACE, a function that exists is still an error.
/* extensions V122-01 */
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
-- msg: CREATE FUNCTION 1
-- error 42723: duplicate function: ":memory:".PUBLIC.F

-- # When nothing calls the function, everything can change: the parameters,
-- # the type of the result and the characteristics.
/* extensions V122-01 */
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE OR REPLACE FUNCTION f(a VARCHAR(10), b VARCHAR(10)) RETURNS VARCHAR(20) CONTAINS SQL RETURNS NULL ON NULL INPUT RETURN a || b;
VALUES ROW(f('a', 'b'), f('a', CAST(NULL AS VARCHAR(10))));
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: ab COL2: NULL

-- # A view or function that calls the function calls the new one. Then the
-- # parameter types and the type of the result must stay the same, because
-- # they are not dropped (2BP01). The names of the parameters can change.
/* extensions V122-01 */
CREATE TABLE t (a VARCHAR(10));
INSERT INTO t VALUES ('z');
CREATE FUNCTION f(x VARCHAR(10)) RETURNS VARCHAR(20) CONTAINS SQL RETURN x || '!';
CREATE FUNCTION g(x VARCHAR(10)) RETURNS VARCHAR(20) CONTAINS SQL RETURN f(x);
CREATE VIEW v AS SELECT g(a) AS b FROM t;
CREATE OR REPLACE FUNCTION f(y VARCHAR(10)) RETURNS VARCHAR(20) CONTAINS SQL RETURN UPPER(y);
SELECT * FROM v;
CREATE OR REPLACE FUNCTION f(y INTEGER) RETURNS VARCHAR(20) CONTAINS SQL RETURN 'x';
CREATE OR REPLACE FUNCTION f(y VARCHAR(10)) RETURNS VARCHAR(30) CONTAINS SQL RETURN 'x';
SELECT * FROM v;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE VIEW 1
-- msg: CREATE FUNCTION 1
-- B: Z
-- error 2BP01: dependent objects still exist on PUBLIC.F
-- error 2BP01: dependent objects still exist on PUBLIC.F
-- B: Z

-- # The new body cannot call the function itself, or a function that calls it,
-- # because the function would call itself.
/* extensions V122-01 */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION g(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f(x);
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f(x) + 1;
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN g(x) + 1;
VALUES g(1);
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- error 0A000: function PUBLIC.F cannot call itself
-- error 0A000: function PUBLIC.F cannot call itself
-- COL1: 1

-- # A function that does not exist yet cannot call itself either.
/* extensions V122-01 */
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f(x);
-- error 42883: function does not exist: F(INTEGER)

-- # The new body is checked like the body of CREATE FUNCTION. After an error,
-- # the function is not changed.
/* extensions V122-01 */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN y;
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS DATE CONTAINS SQL RETURN x;
VALUES f(7);
-- msg: CREATE FUNCTION 1
-- error 42703: no such column: ":memory:".PUBLIC.Y
-- error 42804: data type mismatch in RETURN of ":memory:".PUBLIC.F: expected DATE but got INTEGER
-- COL1: 7

-- # A ROLLBACK keeps the old function.
/* extensions V122-01 */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
START TRANSACTION;
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 10;
VALUES f(2);
ROLLBACK;
VALUES f(2);
-- msg: CREATE FUNCTION 1
-- msg: START TRANSACTION
-- msg: CREATE FUNCTION 1
-- COL1: 20
-- msg: ROLLBACK
-- COL1: 2

-- # The file has the new function, so a different connection uses it.
/* connection 1 */
/* extensions V122-01 */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE OR REPLACE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 3;
/* connection 2 */
VALUES f(2);
-- 1: msg: CREATE FUNCTION 1
-- 1: msg: CREATE FUNCTION 1
-- 2: COL1: 6

-- # Only a function with RETURN can be replaced. A C function is registered
-- # with the V API (see create_function), not created by a statement.
/* extensions V122-01 */
CREATE OR REPLACE FUNCTION e(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL;
-- error 0A000: CREATE OR REPLACE FUNCTION is only supported for a function with RETURN

-- # OR REPLACE is only for a function.
CREATE OR REPLACE VIEW w AS SELECT 1 FROM t;
-- error 42601: syntax error: unexpected VIEW at line 1, column 19 near "CREATE OR REPLACE VIEW w", expecting TEMPORARY or FUNCTION

CREATE OR TABLE t (x INT);
-- error 42601: syntax error: unexpected OR at line 1, column 8 near "CREATE OR TABLE"
