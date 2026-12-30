/* setup */
CREATE TABLE sales (region VARCHAR(10), amount INTEGER);
INSERT INTO sales (region, amount) VALUES ('EU', 10), ('EU', 20), ('US', 5);
CREATE TABLE audit (note VARCHAR(20));

/* types */
CREATE PROCEDURE totals(IN r VARCHAR(10), OUT total INTEGER, OUT orders BIGINT)
  READS SQL DATA
  SELECT SUM(amount), COUNT(*) INTO total, orders FROM sales WHERE region = r;
CALL totals('EU', ?, ?);
CALL totals('XX', ?, ?);
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- TOTAL: 30 (INTEGER) ORDERS: 2 (BIGINT)
-- msg: CALL
-- TOTAL: NULL (INTEGER) ORDERS: 0 (BIGINT)

/* types */
CREATE PROCEDURE raise(INOUT x INTEGER) READS SQL DATA
  SELECT x + amount INTO raise.x FROM sales WHERE region = 'US';
/* params 7 */
CALL raise(?);
/* params NULL INTEGER */
CALL raise(?);
-- msg: CREATE PROCEDURE 1
-- #params CALL raise(7.0e0)
-- msg: CALL
-- X: 12 (INTEGER)
-- #params CALL raise(CAST(NULL AS INTEGER))
-- msg: CALL
-- X: NULL (INTEGER)

CREATE PROCEDURE everything(OUT r VARCHAR(10), OUT a INTEGER) READS SQL DATA
  SELECT * INTO public.everything.r, a FROM sales WHERE amount = 5;
CALL everything(?, ?);
CREATE PROCEDURE distinct_region(OUT r VARCHAR(10)) READS SQL DATA
  SELECT DISTINCT region INTO r FROM sales WHERE region = 'EU';
CALL distinct_region(?);
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- R: US A: 5
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- R: EU

CREATE PROCEDURE no_row(OUT o INTEGER, INOUT io INTEGER) READS SQL DATA
  SELECT amount, amount INTO o, io FROM sales WHERE region = 'XX';
/* params 1 2 */
CALL no_row(?, ?);
-- msg: CREATE PROCEDURE 1
-- #params CALL no_row(1.0e0, 2.0e0)
-- warning 02000: no data
-- msg: CALL
-- O: NULL IO: 2

CREATE PROCEDURE many(OUT o INTEGER) READS SQL DATA
  SELECT amount INTO o FROM sales;
CALL many(?);
CREATE PROCEDURE overflow(OUT o SMALLINT) READS SQL DATA
  SELECT amount * 100000 INTO o FROM sales WHERE region = 'US';
CALL overflow(?);
-- msg: CREATE PROCEDURE 1
-- error 21000: cardinality violation: more than one row returned by SELECT ... INTO
-- msg: CREATE PROCEDURE 1
-- error 22003: numeric value out of range

CREATE PROCEDURE e1(OUT o INTEGER) READS SQL DATA SELECT region, amount INTO o FROM sales;
CREATE PROCEDURE e2(OUT o INTEGER, OUT q INTEGER) READS SQL DATA SELECT amount INTO o, q FROM sales;
CREATE PROCEDURE e3(OUT o INTEGER) READS SQL DATA SELECT region INTO o FROM sales;
CREATE PROCEDURE e4(IN i INTEGER) READS SQL DATA SELECT amount INTO i FROM sales;
CREATE PROCEDURE e5(OUT o INTEGER) READS SQL DATA SELECT amount INTO zz FROM sales;
CREATE PROCEDURE e6(OUT o INTEGER) READS SQL DATA SELECT amount INTO sales.o FROM sales;
CREATE PROCEDURE e7(OUT o INTEGER) READS SQL DATA SELECT amount FROM sales;
CREATE PROCEDURE e8(OUT o INTEGER) CONTAINS SQL SELECT amount INTO o FROM sales;
CREATE PROCEDURE e9(OUT o INTEGER) READS SQL DATA SELECT amount INTO o FROM missing;
CREATE PROCEDURE e10(OUT o INTEGER) READS SQL DATA SELECT amount INTO ? FROM sales;
CREATE PROCEDURE e11(OUT o INTEGER) READS SQL DATA SELECT amount INTO o FROM sales ORDER BY amount;
CREATE PROCEDURE e12(OUT o INTEGER) READS SQL DATA INSERT INTO audit (note) VALUES ('a');
SELECT amount INTO o FROM sales;
-- error 42601: syntax error: the select list has 2 columns, but there is 1 target
-- error 42601: syntax error: the select list has 1 column, but there are 2 targets
-- error 42846: cannot coerce CHARACTER VARYING(10) to INTEGER
-- error 42601: syntax error: parameter I must be OUT or INOUT to get a value
-- error 42703: no such column: ZZ
-- error 42703: no such column: SALES.O
-- error 42601: syntax error: unexpected FROM at line 1, column 65 near "DATA SELECT amount FROM sales"
-- error 42601: syntax error: a procedure with a SELECT must be READS SQL DATA or MODIFIES SQL DATA, not CONTAINS SQL
-- error 42P01: no such table: ":memory:".PUBLIC.MISSING
-- error 42601: syntax error: unexpected "?" at line 1, column 71 near "SELECT amount INTO ? FROM"
-- error 42601: syntax error: unexpected ORDER at line 1, column 84 near "o FROM sales ORDER BY"
-- error 42601: syntax error: a procedure with an INSERT must be MODIFIES SQL DATA, not READS SQL DATA
-- error 42601: syntax error: unexpected INTO at line 1, column 15 near "SELECT amount INTO o"

CREATE SEQUENCE seq1;
CREATE PROCEDURE next_one(OUT o INTEGER) MODIFIES SQL DATA
  SELECT NEXT VALUE FOR seq1 INTO o FROM sales WHERE region = 'US';
-- msg: CREATE SEQUENCE 1
-- error 42601: syntax error: NEXT VALUE FOR cannot be used in a procedure

CREATE PROCEDURE total(OUT o INTEGER) READS SQL DATA
  SELECT SUM(amount) INTO o FROM sales;
START TRANSACTION READ ONLY;
CALL total(?);
CALL missing(?);
COMMIT;
CREATE PROCEDURE total_modifies(OUT o INTEGER) MODIFIES SQL DATA
  SELECT SUM(amount) INTO o FROM sales;
CALL total_modifies(?);
START TRANSACTION READ ONLY;
CALL total_modifies(?);
ROLLBACK;
START TRANSACTION;
INSERT INTO sales (region, amount) VALUES ('US', 100);
CALL total(?);
ROLLBACK;
CALL total(?);
-- msg: CREATE PROCEDURE 1
-- msg: START TRANSACTION
-- msg: CALL
-- O: 35
-- error 42883: procedure does not exist: ":memory:".PUBLIC.MISSING
-- msg: COMMIT
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- O: 35
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute CALL
-- msg: ROLLBACK
-- msg: START TRANSACTION
-- msg: INSERT 1
-- msg: CALL
-- O: 135
-- msg: ROLLBACK
-- msg: CALL
-- O: 35

CREATE PROCEDURE total(OUT o INTEGER) READS SQL DATA
  SELECT SUM(amount) INTO o FROM sales;
DROP TABLE sales RESTRICT;
DROP TABLE sales CASCADE;
CALL total(?);
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.SALES
-- msg: DROP TABLE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.TOTAL
