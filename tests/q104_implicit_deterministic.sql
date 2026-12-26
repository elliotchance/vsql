-- # Q104-02: An SQL function without DETERMINISTIC or NOT DETERMINISTIC is
-- # optimized as DETERMINISTIC when its body is deterministic (see
-- # docs/query-optimizations.rst).
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT);
INSERT INTO t (id, x) VALUES (1, 10), (2, 20), (3, 10);
CREATE FUNCTION twice(n INT) RETURNS INT CONTAINS SQL RETURN n * 2;

-- # The body of TWICE is deterministic, so vsql keeps its results (Q104-01)
-- # and calculates a call with constant arguments one time (Q101-08). Without
-- # Q104-02, it is calculated for each row.
/* extensions V017-01 */
SELECT id FROM t WHERE twice(x) = 20;
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT id FROM t WHERE x = twice(5);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q104-02';
SELECT id FROM t WHERE twice(x) = 20;
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT id FROM t WHERE x = twice(5);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where TWICE(X) = 20 OPTIMIZATIONS: Q104-01, Q104-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 OPTIMIZATIONS: Q101-08
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where TWICE(X) = 20 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = TWICE(5) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # An explicit NOT DETERMINISTIC stops it, and so does a body that isn't
-- # deterministic.
CREATE FUNCTION explicit(n INT) RETURNS INT CONTAINS SQL NOT DETERMINISTIC RETURN n * 2;
CREATE FUNCTION dice(n INT) RETURNS INT CONTAINS SQL RETURN n + CAST(RANDOM() AS INT) * 0;
SELECT id FROM t WHERE explicit(x) = 20;
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT id FROM t WHERE dice(x) = 10;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXPLICIT(X) = 20 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where DICE(X) = 10 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # The body can call a function that vsql treats in the same way, but not a
-- # function that isn't deterministic.
CREATE FUNCTION explicit(n INT) RETURNS INT CONTAINS SQL NOT DETERMINISTIC RETURN n * 2;
CREATE FUNCTION four_times(n INT) RETURNS INT CONTAINS SQL RETURN twice(twice(n));
CREATE FUNCTION calls_explicit(n INT) RETURNS INT CONTAINS SQL RETURN explicit(n) + twice(n);
SELECT id FROM t WHERE four_times(x) = 40;
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT id FROM t WHERE calls_explicit(x) = 40;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where FOUR_TIMES(X) = 40 OPTIMIZATIONS: Q104-01, Q104-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where CALLS_EXPLICIT(X) = 40 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Two calls with the same arguments are the same expression.
SELECT DISTINCT twice(x) AS a FROM t ORDER BY twice(t.x);
-- A: 20
-- A: 40

-- # The function is still NOT DETERMINISTIC. Thus, a CHECK constraint, a
-- # generated column and a DETERMINISTIC function can't call it.
CREATE TABLE c (x INT CHECK (twice(x) > 0));
CREATE TABLE g (x INT, y INT GENERATED ALWAYS AS (twice(x)));
CREATE FUNCTION d(n INT) RETURNS INT CONTAINS SQL DETERMINISTIC RETURN twice(n);
SELECT routine_name, is_deterministic FROM information_schema.routines WHERE routine_name = 'TWICE';
-- error 42601: syntax error: non-deterministic function TWICE cannot be used in a CHECK constraint
-- error 42601: syntax error: non-deterministic function TWICE cannot be used in a generation expression
-- error 42601: syntax error: non-deterministic function TWICE cannot be used in a DETERMINISTIC function
-- ROUTINE_NAME: TWICE IS_DETERMINISTIC: NO

-- # vsql out keeps an explicit NOT DETERMINISTIC.
CREATE FUNCTION explicit(n INT) RETURNS INT CONTAINS SQL NOT DETERMINISTIC RETURN n * 2;
/* out */
-- msg: CREATE FUNCTION 1
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "ID" INTEGER NOT NULL,
-- #out   "X" INTEGER,
-- #out   PRIMARY KEY ("ID")
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("ID", "X") VALUES (1, 10);
-- #out INSERT INTO "PUBLIC"."T" ("ID", "X") VALUES (2, 20);
-- #out INSERT INTO "PUBLIC"."T" ("ID", "X") VALUES (3, 10);
-- #out CREATE FUNCTION "PUBLIC"."EXPLICIT"("N" INTEGER) RETURNS INTEGER CONTAINS SQL NOT DETERMINISTIC RETURN n * 2;
-- #out CREATE FUNCTION "PUBLIC"."TWICE"("N" INTEGER) RETURNS INTEGER CONTAINS SQL RETURN n * 2;
