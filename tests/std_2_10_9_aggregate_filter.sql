/* setup */
CREATE TABLE t (g INT, x INT);
INSERT INTO t (g, x) VALUES (1, 1), (1, 2), (1, NULL), (2, 5), (2, -3);

-- # Two aggregate functions that are the same function of the same values
-- # (such as x and t.x) are the same result.
SELECT g, SUM(x) FILTER (WHERE x > 1), SUM(t.x) FILTER (WHERE t.x > 1), SUM(x) FROM t GROUP BY g ORDER BY g;
-- warning 01003: null value eliminated in set function
-- G: 1 COL2: 2 COL3: 2 COL4: 3
-- G: 2 COL2: 5 COL3: 5 COL4: 2

-- # A FILTER that can have a different value each time (RANDOM()) is not the
-- # same as another FILTER.
SELECT g, COUNT(x) FILTER (WHERE RANDOM() < 2), COUNT(x) FILTER (WHERE RANDOM() < 2) FROM t GROUP BY g ORDER BY g;
-- warning 01003: null value eliminated in set function
-- G: 1 COL2: 2 COL3: 2
-- G: 2 COL2: 2 COL3: 2

/* define products */
CREATE TABLE products (city VARCHAR(20), price FLOAT);
INSERT INTO products (city, price) VALUES ('New York', 8.05e0), ('New York', 18.05e0), ('San Francisco', 7.5e0), ('San Francisco', 17.5e0), ('San Francisco', NULL);

-- # FILTER only passes the rows where its condition is True to the function
-- # (General Rules, 4.a), and doesn't change the other functions. The row where
-- # x is NULL is filtered out, so there's no NULL to eliminate.
SELECT COUNT(*), COUNT(*) FILTER (WHERE x > 1), SUM(x) FILTER (WHERE x > 1), SUM(x) FROM t;
-- warning 01003: null value eliminated in set function
-- COL1: 5 COL2: 2 COL3: 7 COL4: 5

SELECT COUNT(*) FILTER (WHERE x > 1), SUM(x) FILTER (WHERE x > 1), MIN(x) FILTER (WHERE x > 1) FROM t;
-- COL1: 2 COL2: 7 COL3: 2

-- # With GROUP BY, each group is filtered separately. A group with no rows left
-- # is NULL (or 0 for COUNT), and DISTINCT is applied to the rows that are
-- # left.
SELECT g, COUNT(*) FILTER (WHERE x IS NULL), MAX(x) FILTER (WHERE x < 0), AVG(DISTINCT x) FILTER (WHERE g = 1) FROM t GROUP BY g;
-- warning 01003: null value eliminated in set function
-- G: 1 COL2: 1 COL3: NULL COL4: 1.5000000000000000
-- G: 2 COL2: 0 COL3: -3 COL4: NULL

SELECT COUNT(x) FILTER (WHERE x IS NULL), COUNT(ALL x) FILTER (WHERE g = 2), COUNT(DISTINCT g) FILTER (WHERE x > 0) FROM t;
-- warning 01003: null value eliminated in set function
-- COL1: 0 COL2: 2 COL3: 2

SELECT SUM(x) FILTER (WHERE x > 100), COUNT(*) FILTER (WHERE x > 100) FROM t;
-- COL1: NULL COL2: 0

-- # A filtered function can be used in an expression. A NULL x is neither > 1
-- # nor <= 1, so it's in neither count.
SELECT COUNT(*) FILTER (WHERE x > 1) + COUNT(*) FILTER (WHERE x <= 1) FROM t;
-- COL1: 4

-- # Only True passes the filter, so FALSE and UNKNOWN pass no rows.
SELECT COUNT(*) FILTER (WHERE TRUE), COUNT(*) FILTER (WHERE FALSE), COUNT(*) FILTER (WHERE UNKNOWN) FROM t;
-- COL1: 5 COL2: 0 COL3: 0

-- # A filtered function can be used in HAVING, and in ORDER BY (V202-03).
SELECT g FROM t GROUP BY g HAVING COUNT(*) FILTER (WHERE x > 0) > 1;
-- G: 1

/* extensions V202-03 */
SELECT g, SUM(x) FILTER (WHERE x > 0) FROM t GROUP BY g ORDER BY SUM(x) FILTER (WHERE x > 0) DESC;
-- G: 2 COL2: 5
-- G: 1 COL2: 3

-- # The filter can use any column of the group, including a grouping column.
SELECT g, SUM(x) FILTER (WHERE g > 1) FROM t GROUP BY g;
-- G: 1 COL2: NULL
-- G: 2 COL2: 2

-- # In a subquery, the filter can use the subquery's columns.
SELECT g, (SELECT COUNT(*) FILTER (WHERE t2.x > t2.g) FROM t t2) FROM t t1 GROUP BY g;
-- G: 1 COL2: 2
-- G: 2 COL2: 2

-- # Only the argument's columns are aggregated (6.9, Syntax Rules, 4), so
-- # SUM(t1.x) is an aggregate of the outer query even with a filter, and the
-- # filter is evaluated on the rows of t1. The outer query is grouped, so it has
-- # one row.
SELECT (SELECT SUM(t1.x) FILTER (WHERE t1.x > 1) FROM t t2 WHERE t2.x = 5) FROM t t1;
-- COL1: 7

SELECT (SELECT COUNT(t1.x) FILTER (WHERE t1.g = 2) FROM t t2 WHERE t2.x = 5) FROM t t1;
-- COL1: 2

-- # COUNT(*) in a VALUES is an aggregate of the outer query, so its filter can
-- # use the outer query's columns.
SELECT (VALUES (COUNT(*) FILTER (WHERE t.x > 1))) FROM t;
-- COL1: 2

-- # A NULL price is in neither filter.
/* include products */
SELECT city, COUNT(*) FILTER (WHERE price > 10e0), AVG(price) FILTER (WHERE price < 10e0) FROM products GROUP BY city;
-- CITY: New York COL2: 1 COL3: 8.05e0
-- CITY: San Francisco COL2: 1 COL3: 7.5e0

-- # FILTER is kept when the plan is shown.
/* extensions V001-01 */
EXPLAIN SELECT COUNT(*) FILTER (WHERE x > 1), SUM(x) FILTER (WHERE x > 1) FROM t;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate COUNT(*) FILTER (WHERE X > 1), SUM(X) FILTER (WHERE X > 1) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2 from step 2

-- # The filter must be a boolean, and can't contain an aggregate function (6.9,
-- # Syntax Rules, 5), a subquery or an outer reference (Syntax Rules, 8). The filter of an
-- # aggregate function of an outer query can't use the subquery's columns.
SELECT COUNT(*) FILTER (WHERE x) FROM t;
SELECT SUM(x) FILTER (WHERE COUNT(*) > 1) FROM t;
SELECT COUNT(*) FILTER (WHERE SUM(x) > 1) FROM t;
SELECT SUM(x) FILTER (WHERE x IN (SELECT x FROM t)) FROM t;
SELECT (SELECT COUNT(*) FILTER (WHERE t1.x > 1) FROM t t2) FROM t t1;
SELECT (SELECT MAX(t2.x) FILTER (WHERE t1.x > 1) FROM t t2) FROM t t1;
SELECT (SELECT (SELECT SUM(t2.x) FILTER (WHERE t1.x > 1) FROM t t3) FROM t t2) FROM t t1;
SELECT (SELECT SUM(t1.x) FILTER (WHERE t2.x > 1) FROM t t2) FROM t t1;
-- error 42804: data type mismatch in FILTER: expected BOOLEAN but got INTEGER
-- error 42601: syntax error: nested set function: SUM(X) FILTER (WHERE COUNT(*) > 1)
-- error 42601: syntax error: nested set function: COUNT(*) FILTER (WHERE SUM(X) > 1)
-- error 42601: syntax error: a subquery cannot be used in an aggregate function
-- error 42601: syntax error: outer reference in FILTER: T1.X
-- error 42601: syntax error: outer reference in FILTER: T1.X
-- error 42601: syntax error: outer reference in FILTER: T1.X
-- error 42601: syntax error: inner reference in FILTER: T2.X

-- # Only an aggregate function can have a FILTER, and it needs WHERE.
SELECT x FILTER (WHERE x > 1) FROM t;
SELECT ABS(x) FILTER (WHERE x > 1) FROM t;
SELECT COUNT(*) FILTER (x > 1) FROM t;
-- error 42601: syntax error: unexpected FILTER at line 1, column 10 near "SELECT x FILTER ("
-- error 42601: syntax error: unexpected FILTER at line 1, column 15 near "(x) FILTER ("
-- error 42601: syntax error: unexpected identifier at line 1, column 25 near ") FILTER (x >", expecting WHERE

-- # A filtered function is still an aggregate function: it can't be in WHERE,
-- # and the query is grouped, so other columns must be grouping columns.
SELECT x FROM t WHERE COUNT(*) FILTER (WHERE x > 1) > 0;
SELECT g, COUNT(*) FILTER (WHERE x > 0) FROM t;
-- error 42601: syntax error: an aggregate function cannot be used in WHERE
-- error 42803: column G must be in the GROUP BY clause or used in an aggregate function
