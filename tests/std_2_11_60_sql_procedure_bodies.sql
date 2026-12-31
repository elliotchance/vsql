-- # The body of a procedure can be an UPDATE. A parameter can be in the SET and
-- # in the WHERE. A column hides a parameter with the same name.
CREATE TABLE items (id INTEGER, price INTEGER, note VARCHAR(10));
INSERT INTO items (id, price) VALUES (1, 10), (2, 20);
/* flags */
CREATE PROCEDURE set_price(item INTEGER, new_price INTEGER) MODIFIES SQL DATA
  UPDATE items SET price = new_price WHERE id = item;
CREATE PROCEDURE raise(price INTEGER) MODIFIES SQL DATA
  UPDATE items SET price = price + raise.price;
CREATE PROCEDURE renamed(x INTEGER) MODIFIES SQL DATA
  UPDATE items AS i SET note = CAST(i.id + x AS VARCHAR(10)) WHERE i.id < x;
CALL set_price(2, 25);
CALL raise(100);
CALL renamed(2);
CALL set_price(9, 1);
SELECT * FROM items ORDER BY id;
-- #flags
-- msg: CREATE TABLE 1
-- #flags F641
-- msg: INSERT 2
-- #flags T321
-- msg: CREATE PROCEDURE 1
-- #flags T321
-- msg: CREATE PROCEDURE 1
-- #flags T321
-- msg: CREATE PROCEDURE 1
-- #flags T321
-- msg: CALL
-- #flags T321
-- msg: CALL
-- #flags T321
-- msg: CALL
-- #flags T321
-- warning 02000: no data
-- msg: CALL
-- #flags
-- ID: 1 PRICE: 110 NOTE: 3
-- ID: 2 PRICE: 125 NOTE: NULL

-- # The body of a procedure can be a DELETE. The value of the parameter is
-- # different for each call, also in a subquery.
CREATE TABLE items (id INTEGER);
CREATE TABLE archive (id INTEGER);
INSERT INTO items VALUES 1, 2, 3, 4;
INSERT INTO archive VALUES 3, 4;
CREATE PROCEDURE remove(item INTEGER) MODIFIES SQL DATA DELETE FROM items WHERE id = item;
CREATE PROCEDURE remove_old(minimum INTEGER) MODIFIES SQL DATA
  DELETE FROM items WHERE id IN (SELECT id FROM archive WHERE id >= minimum);
CREATE PROCEDURE remove_all() MODIFIES SQL DATA DELETE FROM items;
CALL remove(1);
CALL remove_old(4);
SELECT * FROM items ORDER BY id;
CALL remove(2);
SELECT * FROM items ORDER BY id;
CALL remove_all();
CALL remove_all();
SELECT COUNT(*) FROM items;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- msg: INSERT 2
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: CALL
-- ID: 2
-- ID: 3
-- msg: CALL
-- ID: 3
-- msg: CALL
-- warning 02000: no data
-- msg: CALL
-- COL1: 0

-- # A CALL with dynamic parameters uses their new values each time.
CREATE TABLE items (id INTEGER, price INTEGER);
INSERT INTO items VALUES (1, 10), (2, 20), (3, 30);
CREATE PROCEDURE set_price(item INTEGER, new_price INTEGER) MODIFIES SQL DATA
  UPDATE items SET price = new_price WHERE id = item;
/* params 1 100 */
CALL set_price(?, ?);
/* params 3 300 */
CALL set_price(?, ?);
SELECT * FROM items ORDER BY id;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: CREATE PROCEDURE 1
-- #params CALL set_price(1.0e0, 100.0e0)
-- msg: CALL
-- #params CALL set_price(3.0e0, 300.0e0)
-- msg: CALL
-- ID: 1 PRICE: 100
-- ID: 2 PRICE: 20
-- ID: 3 PRICE: 300

-- # The body of a procedure can be a CALL of a different procedure. The called
-- # procedure has only its own parameters.
CREATE TABLE journal (id INTEGER, amount INTEGER);
CREATE PROCEDURE add_log(id INTEGER, amount INTEGER) MODIFIES SQL DATA
  INSERT INTO journal (id, amount) VALUES (id, amount);
CREATE PROCEDURE add_double(amount INTEGER) MODIFIES SQL DATA CALL add_log(1, amount * 2);
CREATE PROCEDURE add_quad(id INTEGER) MODIFIES SQL DATA CALL add_double(id * 2);
CALL add_double(5);
CALL add_quad(5);
SELECT * FROM journal ORDER BY amount;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: CALL
-- ID: 1 AMOUNT: 10
-- ID: 1 AMOUNT: 20

-- # CREATE PROCEDURE checks a CALL: the procedure must exist, and it must have
-- # parameters for the arguments. Thus, a procedure cannot call itself.
CREATE TABLE journal (id INTEGER);
CREATE PROCEDURE add_log(id INTEGER) MODIFIES SQL DATA INSERT INTO journal (id) VALUES (id);
CREATE PROCEDURE a() MODIFIES SQL DATA CALL a();
CREATE PROCEDURE b() MODIFIES SQL DATA CALL add_log();
CREATE PROCEDURE c() MODIFIES SQL DATA CALL add_log(TRUE);
CREATE PROCEDURE d() MODIFIES SQL DATA CALL add_log(x);
CREATE PROCEDURE e() MODIFIES SQL DATA CALL add_log(?);
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.A
-- error 42883: ":memory:".PUBLIC.ADD_LOG has 0 arguments but needs 1 parameter
-- error 42846: cannot coerce BOOLEAN to INTEGER
-- error 42703: no such column: ":memory:".PUBLIC.X
-- error 42601: syntax error: a procedure can't contain a parameter

-- # CREATE PROCEDURE checks an UPDATE and a DELETE, but does not run them.
CREATE TABLE t (a INTEGER, b INTEGER GENERATED ALWAYS AS (a + 1), c INTEGER GENERATED ALWAYS AS IDENTITY);
INSERT INTO t (a) VALUES 1;
CREATE PROCEDURE p1() MODIFIES SQL DATA UPDATE missing SET a = 1;
CREATE PROCEDURE p2() MODIFIES SQL DATA UPDATE t SET missing = 1;
CREATE PROCEDURE p3() MODIFIES SQL DATA UPDATE t SET a = 1, a = 2;
CREATE PROCEDURE p4() MODIFIES SQL DATA UPDATE t SET a = TRUE;
CREATE PROCEDURE p5() MODIFIES SQL DATA UPDATE t SET b = 1;
CREATE PROCEDURE p6() MODIFIES SQL DATA UPDATE t SET a = 1 WHERE missing = 1;
CREATE PROCEDURE p7() MODIFIES SQL DATA DELETE FROM missing;
CREATE PROCEDURE p8() MODIFIES SQL DATA DELETE FROM t WHERE missing = 1;
CREATE PROCEDURE p9() MODIFIES SQL DATA UPDATE t SET a = 1 / 0;
CREATE PROCEDURE p10() MODIFIES SQL DATA UPDATE t SET a = NULL, b = DEFAULT, c = DEFAULT;
CREATE PROCEDURE p11() CONTAINS SQL UPDATE t SET a = 1;
CREATE PROCEDURE p12() READS SQL DATA DELETE FROM t;
CREATE PROCEDURE p13() READS SQL DATA CALL p10();
CREATE PROCEDURE p14() MODIFIES SQL DATA UPDATE t SET a = SUM(a);
SELECT * FROM t;
CALL p9();
CALL p10();
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 42P01: no such table: ":memory:".PUBLIC.MISSING
-- error 42703: no such column: MISSING
-- error 42601: syntax error: column A is set more than once
-- error 42846: cannot coerce BOOLEAN to INTEGER
-- error 428C9: cannot assign a value other than DEFAULT to column B, which is GENERATED ALWAYS
-- error 42703: no such column: ":memory:".PUBLIC.MISSING
-- error 42P01: no such table: ":memory:".PUBLIC.MISSING
-- error 42703: no such column: ":memory:".PUBLIC.MISSING
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 42601: syntax error: a procedure with an UPDATE must be MODIFIES SQL DATA, not CONTAINS SQL
-- error 42601: syntax error: a procedure with a DELETE must be MODIFIES SQL DATA, not READS SQL DATA
-- error 42601: syntax error: a READS SQL DATA procedure cannot call P10, which is MODIFIES SQL DATA
-- error 42601: syntax error: an aggregate function cannot be used in SET
-- A: 1 B: 2 C: 1
-- error 22012: division by zero
-- msg: CALL
-- A: NULL B: NULL C: 2

-- # A positioned UPDATE or DELETE needs a cursor, which a procedure cannot have.
CREATE TABLE t (a INTEGER);
CREATE PROCEDURE p1() MODIFIES SQL DATA UPDATE t SET a = 1 WHERE CURRENT OF c;
CREATE PROCEDURE p2() MODIFIES SQL DATA DELETE FROM t WHERE CURRENT OF c;
-- msg: CREATE TABLE 1
-- error 0A000: WHERE CURRENT OF is not supported in a procedure
-- error 0A000: WHERE CURRENT OF is not supported in a procedure

-- # The target can be an updatable view.
CREATE TABLE t (a INTEGER, b INTEGER);
INSERT INTO t VALUES (1, 1), (2, 2), (3, 3);
CREATE VIEW v (x) AS SELECT a FROM t WHERE b < 3;
CREATE PROCEDURE up(n INTEGER) MODIFIES SQL DATA UPDATE v SET x = x + n WHERE x = n;
CREATE PROCEDURE del(n INTEGER) MODIFIES SQL DATA DELETE FROM v WHERE x = n;
CREATE PROCEDURE bad() MODIFIES SQL DATA UPDATE v SET missing = 1;
CALL up(1);
SELECT * FROM t ORDER BY b;
CALL del(2);
SELECT * FROM t ORDER BY b;
ALTER TABLE t DROP COLUMN a RESTRICT;
DROP VIEW v RESTRICT;
DROP VIEW v CASCADE;
CALL up(1);
CALL del(1);
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: CREATE VIEW 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 42703: no such column: MISSING
-- msg: CALL
-- A: 2 B: 1
-- A: 2 B: 2
-- A: 3 B: 3
-- msg: CALL
-- A: 3 B: 3
-- error 2BP01: dependent objects still exist on view ":memory:".PUBLIC.V
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.V
-- msg: DROP VIEW 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.UP
-- error 42883: procedure does not exist: ":memory:".PUBLIC.DEL

-- # A procedure depends only on the columns that its UPDATE or DELETE uses.
CREATE TABLE t (a INTEGER, b INTEGER, c INTEGER, d INTEGER);
CREATE PROCEDURE up() MODIFIES SQL DATA UPDATE t SET a = 1 WHERE b = 1;
CREATE PROCEDURE del() MODIFIES SQL DATA DELETE FROM t WHERE b = 1;
ALTER TABLE t DROP COLUMN c RESTRICT;
ALTER TABLE t DROP COLUMN b RESTRICT;
ALTER TABLE t DROP COLUMN a RESTRICT;
ALTER TABLE t DROP COLUMN a CASCADE;
CALL up();
CALL del();
DROP TABLE t RESTRICT;
DROP TABLE t CASCADE;
CALL del();
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: ALTER TABLE 1
-- error 2BP01: dependent objects still exist on procedure ":memory:".PUBLIC.DEL
-- error 2BP01: dependent objects still exist on procedure ":memory:".PUBLIC.UP
-- msg: ALTER TABLE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.UP
-- warning 02000: no data
-- msg: CALL
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.DEL

-- # A procedure depends on the procedures that it calls.
CREATE TABLE t (a INTEGER);
CREATE PROCEDURE inner_p() MODIFIES SQL DATA INSERT INTO t VALUES 1;
CREATE PROCEDURE middle_p() MODIFIES SQL DATA CALL inner_p();
CREATE PROCEDURE outer_p() MODIFIES SQL DATA CALL middle_p();
DROP PROCEDURE inner_p RESTRICT;
DROP PROCEDURE outer_p RESTRICT;
CREATE PROCEDURE outer_p() MODIFIES SQL DATA CALL middle_p();
DROP PROCEDURE inner_p CASCADE;
CALL middle_p();
CALL outer_p();
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.INNER_P
-- msg: DROP PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: DROP PROCEDURE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.MIDDLE_P
-- error 42883: procedure does not exist: ":memory:".PUBLIC.OUTER_P

-- # DROP TABLE and DROP SCHEMA also drop the procedures that call a procedure
-- # that they drop.
CREATE SCHEMA s;
CREATE TABLE t (a INTEGER);
CREATE TABLE u (a INTEGER);
CREATE PROCEDURE s.first_p() MODIFIES SQL DATA INSERT INTO PUBLIC.t VALUES 1;
CREATE PROCEDURE calls_one() MODIFIES SQL DATA CALL s.first_p();
CREATE PROCEDURE two() MODIFIES SQL DATA INSERT INTO u VALUES 1;
CREATE PROCEDURE calls_two() MODIFIES SQL DATA CALL two();
DROP TABLE u CASCADE;
CALL calls_two();
CALL calls_one();
DROP SCHEMA s CASCADE;
CALL calls_one();
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: DROP TABLE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.CALLS_TWO
-- msg: CALL
-- msg: DROP SCHEMA 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.CALLS_ONE

-- # SPECIFIC gives the procedure a specific name, which DROP SPECIFIC PROCEDURE
-- # uses. The name is unique in the schema.
CREATE TABLE t (a INTEGER);
CREATE SCHEMA s;
CREATE FUNCTION f() RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE PROCEDURE p() SPECIFIC p_first MODIFIES SQL DATA INSERT INTO t VALUES 1;
CREATE PROCEDURE q() SPECIFIC public."q first" MODIFIES SQL DATA INSERT INTO t VALUES 1;
CREATE PROCEDURE r() MODIFIES SQL DATA INSERT INTO t VALUES 1;
CREATE PROCEDURE x1() SPECIFIC p_first MODIFIES SQL DATA INSERT INTO t VALUES 1;
CREATE PROCEDURE x2() SPECIFIC s.x MODIFIES SQL DATA INSERT INTO t VALUES 1;
CREATE PROCEDURE x3() SPECIFIC f_1 MODIFIES SQL DATA INSERT INTO t VALUES 1;
CREATE PROCEDURE x4() SPECIFIC a SPECIFIC b MODIFIES SQL DATA INSERT INTO t VALUES 1;
CREATE PROCEDURE x5() SPECIFIC g_1 MODIFIES SQL DATA INSERT INTO t VALUES 1;
CREATE FUNCTION g() RETURNS INTEGER CONTAINS SQL RETURN 1;
SELECT ROUTINE_NAME, SPECIFIC_NAME FROM INFORMATION_SCHEMA.ROUTINES
  WHERE ROUTINE_TYPE = 'PROCEDURE' ORDER BY ROUTINE_NAME;
DROP SPECIFIC PROCEDURE p RESTRICT;
DROP SPECIFIC PROCEDURE p_first RESTRICT;
DROP SPECIFIC PROCEDURE public."q first" CASCADE;
DROP SPECIFIC PROCEDURE r_1 RESTRICT;
DROP SPECIFIC PROCEDURE g_1 (INTEGER) RESTRICT;
DROP SPECIFIC TABLE t RESTRICT;
CALL p();
CALL q();
CALL r();
-- msg: CREATE TABLE 1
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 42723: duplicate routine: specific name P_FIRST
-- error 42601: syntax error: the specific name ":memory:".S.X must be in schema PUBLIC
-- error 42723: duplicate routine: specific name F_1
-- error 42601: syntax error: CREATE PROCEDURE can only have one <specific name>
-- msg: CREATE PROCEDURE 1
-- error 42723: duplicate routine: specific name G_1
-- ROUTINE_NAME: P SPECIFIC_NAME: P_FIRST
-- ROUTINE_NAME: Q SPECIFIC_NAME: q first
-- ROUTINE_NAME: R SPECIFIC_NAME: R_1
-- ROUTINE_NAME: X5 SPECIFIC_NAME: G_1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P
-- msg: DROP PROCEDURE 1
-- msg: DROP PROCEDURE 1
-- msg: DROP PROCEDURE 1
-- error 42601: syntax error: unexpected "(" at line 1, column 29 near "SPECIFIC PROCEDURE g_1 (INTEGER", expecting "." or CASCADE or RESTRICT
-- error 42601: syntax error: unexpected TABLE at line 1, column 15 near "DROP SPECIFIC TABLE t"
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P
-- error 42883: procedure does not exist: ":memory:".PUBLIC.Q
-- error 42883: procedure does not exist: ":memory:".PUBLIC.R

-- # The body of a DETERMINISTIC procedure cannot have a potential source of
-- # non-determinism.
CREATE TABLE t (a INTEGER, seen TIMESTAMP);
CREATE PROCEDURE p1(x INTEGER) DETERMINISTIC MODIFIES SQL DATA UPDATE t SET a = x;
CREATE PROCEDURE p2() NOT DETERMINISTIC MODIFIES SQL DATA UPDATE t SET seen = LOCALTIMESTAMP;
CREATE PROCEDURE p3() DETERMINISTIC MODIFIES SQL DATA UPDATE t SET seen = LOCALTIMESTAMP;
CREATE PROCEDURE p4() DETERMINISTIC MODIFIES SQL DATA DELETE FROM t WHERE seen < LOCALTIMESTAMP;
CREATE PROCEDURE p5() DETERMINISTIC MODIFIES SQL DATA CALL p1(1);
CREATE PROCEDURE p6() DETERMINISTIC MODIFIES SQL DATA CALL p2();
SELECT ROUTINE_NAME, IS_DETERMINISTIC FROM INFORMATION_SCHEMA.ROUTINES
  WHERE ROUTINE_TYPE = 'PROCEDURE' ORDER BY ROUTINE_NAME;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 42601: syntax error: LOCALTIMESTAMP(6) cannot be used in a DETERMINISTIC procedure
-- error 42601: syntax error: LOCALTIMESTAMP(6) cannot be used in a DETERMINISTIC procedure
-- msg: CREATE PROCEDURE 1
-- error 42601: syntax error: non-deterministic procedure P2 cannot be used in a DETERMINISTIC procedure
-- ROUTINE_NAME: P1 IS_DETERMINISTIC: YES
-- ROUTINE_NAME: P2 IS_DETERMINISTIC: NO
-- ROUTINE_NAME: P5 IS_DETERMINISTIC: YES

-- # A CALL is atomic: if its body fails, it changes no row.
CREATE TABLE t (a INTEGER, CHECK (a < 10));
INSERT INTO t VALUES 1, 5;
CREATE PROCEDURE add(x INTEGER) MODIFIES SQL DATA UPDATE t SET a = a + x;
CREATE PROCEDURE add_twice(x INTEGER) MODIFIES SQL DATA CALL add(x * 2);
CALL add_twice(3);
SELECT * FROM t ORDER BY a;
CALL add_twice(2);
SELECT * FROM t ORDER BY a;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 23514: violates check constraint: CHECK (A < 10) on ":memory:".PUBLIC.T
-- A: 1
-- A: 5
-- msg: CALL
-- A: 5
-- A: 9

-- # A cast that is AS ASSIGNMENT is a dependency of an UPDATE, and of a CALL that
-- # uses it for an argument.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
CREATE TABLE t (a INTEGER);
INSERT INTO t VALUES 1;
CREATE PROCEDURE up(v VARCHAR(10)) MODIFIES SQL DATA UPDATE t SET a = v;
CREATE PROCEDURE plus(n INTEGER) MODIFIES SQL DATA UPDATE t SET a = a + n;
CREATE PROCEDURE calls(v VARCHAR(10)) MODIFIES SQL DATA CALL plus(v);
CALL up('abc');
CALL calls('ab');
SELECT * FROM t;
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
CALL up('abc');
CALL calls('ab');
CALL plus(1);
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: CALL
-- A: 5
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: procedure ":memory:".PUBLIC.CALLS
-- msg: DROP CAST 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.UP
-- error 42883: procedure does not exist: ":memory:".PUBLIC.CALLS
-- msg: CALL

-- # The dump has a procedure after the procedures that it calls, and loading the
-- # dump creates the procedures again.
CREATE TABLE t (a INTEGER);
CREATE PROCEDURE z() SPECIFIC z_name DETERMINISTIC MODIFIES SQL DATA DELETE FROM t;
CREATE PROCEDURE a() MODIFIES SQL DATA CALL z();
CREATE PROCEDURE b(x INTEGER) MODIFIES SQL DATA UPDATE t SET a = x;
/* out */
/* in */
CALL a();
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "A" INTEGER
-- #out );
-- #out CREATE PROCEDURE "PUBLIC"."Z"() SPECIFIC "Z_NAME" DETERMINISTIC MODIFIES SQL DATA DELETE FROM t;
-- #out CREATE PROCEDURE "PUBLIC"."A"() MODIFIES SQL DATA CALL z();
-- #out CREATE PROCEDURE "PUBLIC"."B"("X" INTEGER) MODIFIES SQL DATA UPDATE t SET a = x;
-- warning 02000: no data
-- msg: CALL

-- # DROP TYPE and DROP COLLATION with CASCADE also drop the procedures that call
-- # a procedure that they drop.
CREATE TABLE t (a VARCHAR(10));
CREATE TYPE d AS INTEGER FINAL;
CREATE COLLATION c FOR utf8 FROM ucs_basic_ci;
CREATE PROCEDURE p1(x d) MODIFIES SQL DATA DELETE FROM t;
CREATE PROCEDURE p2() MODIFIES SQL DATA CALL p1(1);
CREATE PROCEDURE p3() MODIFIES SQL DATA CALL p2();
CREATE PROCEDURE p4() MODIFIES SQL DATA DELETE FROM t WHERE a COLLATE public.c = 'a';
CREATE PROCEDURE p5() MODIFIES SQL DATA CALL p4();
DROP TYPE d RESTRICT;
DROP TYPE d CASCADE;
CALL p2();
CALL p3();
DROP COLLATION c CASCADE;
SELECT routine_name FROM information_schema.routines WHERE routine_schema = 'PUBLIC';
-- msg: CREATE TABLE 1
-- msg: CREATE TYPE 1
-- msg: CREATE COLLATION 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.D: procedure ":memory:".PUBLIC.P1
-- msg: DROP TYPE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P2
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P3
-- msg: DROP COLLATION 1

-- # A parameter of a distinct type in an UPDATE, DELETE and CALL.
CREATE TYPE a AS INTEGER FINAL;
CREATE TYPE b AS INTEGER FINAL;
CREATE TABLE t (x a, y INTEGER);
INSERT INTO t (x, y) VALUES (1, 1);
INSERT INTO t (x, y) VALUES (2, 2);
CREATE PROCEDURE u(p a, q INTEGER) MODIFIES SQL DATA UPDATE t SET x = p WHERE y = q;
CREATE PROCEDURE bad(p b) MODIFIES SQL DATA UPDATE t SET x = p;
CREATE PROCEDURE r(p a) MODIFIES SQL DATA DELETE FROM t WHERE x = p;
CREATE PROCEDURE bad(p b) MODIFIES SQL DATA DELETE FROM t WHERE x = p;
CREATE PROCEDURE c(p a) MODIFIES SQL DATA CALL u(p, 1);
CREATE PROCEDURE bad(p b) MODIFIES SQL DATA CALL u(p, 1);
CALL c(5);
SELECT CAST(x AS INTEGER) AS x, y FROM t ORDER BY y;
CALL r(5);
SELECT CAST(x AS INTEGER) AS x, y FROM t ORDER BY y;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: CREATE PROCEDURE 1
-- error 42846: cannot coerce "PUBLIC"."B" to "PUBLIC"."A"
-- msg: CREATE PROCEDURE 1
-- error 42883: cannot compare "PUBLIC"."A" and "PUBLIC"."B"
-- msg: CREATE PROCEDURE 1
-- error 42846: cannot coerce "PUBLIC"."B" to "PUBLIC"."A"
-- msg: CALL
-- X: 5 Y: 1
-- X: 2 Y: 2
-- msg: CALL
-- X: 2 Y: 2

-- # The body of a procedure can be a MERGE. A parameter can be in the source, the
-- # conditions and the values.
CREATE TABLE stock (id INTEGER, qty INTEGER);
CREATE TABLE delivery (id INTEGER, qty INTEGER, note INTEGER);
INSERT INTO stock VALUES (1, 10), (2, 20);
/* flags */
CREATE PROCEDURE add_stock(item INTEGER, extra INTEGER) MODIFIES SQL DATA
  MERGE INTO stock USING (VALUES (item)) AS v (id) ON stock.id = v.id
  WHEN MATCHED AND extra = 0 THEN DELETE
  WHEN MATCHED THEN UPDATE SET qty = qty + extra
  WHEN NOT MATCHED THEN INSERT VALUES (item, extra);
CALL add_stock(1, 5);
CALL add_stock(2, 0);
CALL add_stock(3, 30);
SELECT * FROM stock;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags F641
-- msg: INSERT 2
-- #flags F312, F313, F314, F591, F641, F661, T321
-- msg: CREATE PROCEDURE 1
-- #flags T321
-- msg: CALL
-- #flags T321
-- msg: CALL
-- #flags T321
-- msg: CALL
-- #flags
-- ID: 1 QTY: 15
-- ID: 3 QTY: 30

-- # CREATE PROCEDURE checks a MERGE, but does not run it. The tables and columns
-- # that it uses are dependencies of the procedure.
CREATE TABLE stock (id INTEGER, qty INTEGER, other INTEGER);
CREATE TABLE delivery (id INTEGER, qty INTEGER, other INTEGER);
CREATE VIEW v AS SELECT id AS k, qty AS q FROM stock;
CREATE PROCEDURE p1() MODIFIES SQL DATA MERGE INTO stock USING missing ON TRUE WHEN MATCHED THEN DELETE;
CREATE PROCEDURE p2() MODIFIES SQL DATA MERGE INTO stock USING delivery AS d ON stock.id = d.id WHEN MATCHED THEN UPDATE SET qty = 'x';
CREATE PROCEDURE p3() READS SQL DATA MERGE INTO stock USING delivery AS d ON stock.id = d.id WHEN MATCHED THEN DELETE;
CREATE PROCEDURE p4() MODIFIES SQL DATA MERGE INTO v USING delivery AS d ON v.k = d.id
  WHEN MATCHED THEN UPDATE SET q = d.qty
  WHEN NOT MATCHED THEN INSERT VALUES (d.id, 1 / 0);
ALTER TABLE stock DROP COLUMN other RESTRICT;
ALTER TABLE delivery DROP COLUMN other RESTRICT;
ALTER TABLE stock DROP COLUMN qty RESTRICT;
ALTER TABLE delivery DROP COLUMN id RESTRICT;
ALTER TABLE delivery DROP COLUMN qty RESTRICT;
DROP TABLE delivery RESTRICT;
DROP VIEW v RESTRICT;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- error 42P01: no such table: ":memory:".PUBLIC.MISSING
-- error 42846: cannot coerce CHARACTER(1) to INTEGER
-- error 42601: syntax error: a procedure with a MERGE must be MODIFIES SQL DATA, not READS SQL DATA
-- msg: CREATE PROCEDURE 1
-- msg: ALTER TABLE 1
-- msg: ALTER TABLE 1
-- error 2BP01: dependent objects still exist on view ":memory:".PUBLIC.V
-- error 2BP01: dependent objects still exist on procedure ":memory:".PUBLIC.P4
-- error 2BP01: dependent objects still exist on procedure ":memory:".PUBLIC.P4
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.DELIVERY
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.V
