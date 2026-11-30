-- # ARG_MIN and ARG_MAX are vsql extensions (V405-07 and V405-08), aggregate
-- # functions from DuckDB, ClickHouse and Snowflake (MIN_BY and MAX_BY in
-- # Spark, BigQuery and Trino). Neither name is reserved.

/* setup */
CREATE TABLE orders (customer VARCHAR(10), product VARCHAR(10), qty INT, ordered_at DATE, price NUMERIC(5, 2), notes CLOB);
INSERT INTO orders (customer, product, qty, ordered_at, price) VALUES
  ('alice', 'apple', 3, DATE '2024-01-05', 1.50),
  ('alice', 'pear', 1, DATE '2024-03-01', 2.00),
  ('alice', NULL, 7, DATE '2024-02-10', 0.75),
  ('bob', 'kiwi', NULL, NULL, NULL),
  ('bob', 'plum', 2, DATE '2023-12-31', 3.25),
  ('carol', 'fig', NULL, NULL, NULL);

-- # The value of the row with the lowest or highest key.
SELECT ARG_MIN(product, ordered_at), ARG_MAX(product, ordered_at) FROM orders WHERE customer = 'alice';
-- COL1: apple COL2: pear

-- # The key and the value can be any type, and the result has the type of
-- # the value.
/* types */
SELECT ARG_MAX(qty, price), ARG_MIN(price, product), ARG_MAX(ordered_at, qty), ARG_MIN(qty > 2, qty) FROM orders WHERE customer = 'alice';
-- warning 01003: null value eliminated in set function
-- COL1: 1 (INTEGER) COL2: 1.50 (NUMERIC(5, 2)) COL3: 2024-02-10 (DATE) COL4: FALSE (BOOLEAN)

-- # A row with a NULL key is ignored, with a warning, but a NULL value of the
-- # winning row is the result.
SELECT ARG_MAX(product, qty), ARG_MIN(qty, price) FROM orders WHERE customer IN ('alice', 'bob');
-- warning 01003: null value eliminated in set function
-- COL1: NULL COL2: 7

SELECT ARG_MAX(product, ordered_at) FROM orders WHERE customer = 'bob';
-- warning 01003: null value eliminated in set function
-- COL1: plum

-- # When every key is NULL (or there are no rows) the result is NULL.
/* types */
SELECT ARG_MIN(product, qty), ARG_MAX(qty, product) FROM orders WHERE customer = 'carol';
-- warning 01003: null value eliminated in set function
-- COL1: NULL (CHARACTER VARYING(10)) COL2: NULL (INTEGER)

/* types */
SELECT ARG_MIN(product, qty) FROM orders WHERE customer = 'nobody';
-- COL1: NULL (CHARACTER VARYING(10))

-- # A tie on the key returns the value of one of the rows.
SELECT ARG_MIN(x, k) IN ('a', 'b') FROM (VALUES ('a', 1), ('b', 1), ('c', 2)) AS t (x, k);
-- COL1: TRUE

-- # With GROUP BY, FILTER and HAVING.
SELECT customer, ARG_MAX(product, ordered_at), ARG_MIN(product, price) FILTER (WHERE qty > 1), ARG_MAX(qty, qty) FROM orders GROUP BY customer HAVING ARG_MAX(qty, qty) > 1 ORDER BY customer;
-- warning 01003: null value eliminated in set function
-- CUSTOMER: alice COL2: pear COL3: NULL COL4: 7
-- CUSTOMER: bob COL2: plum COL3: plum COL4: 2

-- # DISTINCT and ALL can only be used with one argument, like the binary set
-- # functions.
SELECT ARG_MIN(DISTINCT product, qty) FROM orders;
-- error 42601: syntax error: unexpected "," at line 1, column 32 near "(DISTINCT product, qty", expecting ")"

SELECT ARG_MAX(ALL product, qty) FROM orders;
-- error 42601: syntax error: unexpected "," at line 1, column 27 near "(ALL product, qty", expecting ")"

-- # In a correlated subquery.
SELECT customer, (SELECT ARG_MAX(u.product, u.qty) FROM orders AS u WHERE u.customer = o.customer) FROM orders AS o WHERE qty = 2;
-- warning 01003: null value eliminated in set function
-- CUSTOMER: bob COL2: plum

-- # The names are case-insensitive.
SELECT arg_min(product, qty), Arg_Max(product, qty) FROM orders WHERE customer = 'bob';
-- warning 01003: null value eliminated in set function
-- COL1: plum COL2: plum

-- # The key can't be a large object, but the value can.
SELECT ARG_MIN(product, notes) FROM orders;
-- error 42601: syntax error: key of ARG_MIN cannot be a CHARACTER LARGE OBJECT

SELECT ARG_MAX(notes, qty) FROM orders WHERE customer = 'alice';
-- COL1: NULL

-- # They need exactly two arguments.
SELECT ARG_MIN(product) FROM orders;
-- error 42883: function does not exist: ARG_MIN(CHARACTER VARYING(10))

SELECT ARG_MAX(product, qty, price) FROM orders;
-- error 42883: function does not exist: ARG_MAX(CHARACTER VARYING(10), INTEGER, NUMERIC(5, 2))

-- # They're aggregate functions wherever SUM is.
SELECT * FROM orders WHERE ARG_MIN(qty, qty) > 1;
-- error 42601: syntax error: an aggregate function cannot be used in WHERE

SELECT SUM(ARG_MAX(qty, price)) FROM orders;
-- error 42601: syntax error: nested set function: SUM(ARG_MAX(QTY, PRICE))

-- # A column or a table can be called arg_min or arg_max.
CREATE TABLE arg_min (arg_max INT, k INT);
INSERT INTO arg_min (arg_max, k) VALUES (1, 2), (4, 3);
SELECT ARG_MIN(arg_max, k), ARG_MAX(arg_max, k) FROM arg_min;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: 1 COL2: 4

-- # The flagger.
/* flags */
SELECT ARG_MIN(product, qty), ARG_MAX(product, qty) FROM orders WHERE customer = 'bob';
-- flags: V405-07, V405-08
-- warning 01003: null value eliminated in set function
-- COL1: plum COL2: plum

/* flags */
/* extensions V202-03 */
SELECT customer FROM orders GROUP BY customer ORDER BY ARG_MAX(qty, qty), customer;
-- flags: F868, V202-03, V405-08
-- warning 01003: null value eliminated in set function
-- CUSTOMER: carol
-- CUSTOMER: bob
-- CUSTOMER: alice

-- # The examples in the docs.
SELECT customer, ARG_MAX(product, ordered_at)
FROM (VALUES ('ann', 'apple', DATE '2024-01-05'), ('ann', 'pear', DATE '2024-03-01'), ('bob', 'plum', DATE '2023-12-31')) AS orders (customer, product, ordered_at)
GROUP BY customer ORDER BY customer;
-- CUSTOMER: ann COL2: pear
-- CUSTOMER: bob COL2: plum

SELECT item, ARG_MIN(store, price)
FROM (VALUES ('milk', 'north', 1.25), ('milk', 'south', 0.99), ('eggs', 'north', 3.10)) AS prices (item, store, price)
GROUP BY item ORDER BY item;
-- ITEM: eggs COL2: north
-- ITEM: milk COL2: south
