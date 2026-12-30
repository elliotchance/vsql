-- # The shorter of two character strings is padded with spaces before they're
-- # compared (8.2, General Rules, 3.b), so trailing spaces don't matter but
-- # leading spaces do (E021-12).
VALUES ROW(1, 'hello' = 'hello   ');
VALUES ROW(2, 'hello  ' = 'hello');
VALUES ROW(3, 'hello  ' = 'hello  ');
VALUES ROW(4, '  hello' = 'hello');
VALUES ROW(5, 'hello' = '  hello');
VALUES ROW(6, '  hello' = '  hello');
-- COL1: 1 COL2: TRUE
-- COL1: 2 COL2: TRUE
-- COL1: 3 COL2: TRUE
-- COL1: 4 COL2: FALSE
-- COL1: 5 COL2: FALSE
-- COL1: 6 COL2: TRUE

-- # Datetimes are only comparable if they have the same fields.
VALUES DATE '2020-01-01' = TIMESTAMP '2020-01-01 00:00:00';
VALUES DATE '2020-01-01' = TIME '00:00:00';
VALUES TIME '00:00:00' < TIMESTAMP '2020-01-01 00:00:00';
-- error 42883: cannot compare DATE and TIMESTAMP(0) WITHOUT TIME ZONE
-- error 42883: cannot compare DATE and TIME(0) WITHOUT TIME ZONE
-- error 42883: cannot compare TIME(0) WITHOUT TIME ZONE and TIMESTAMP(0) WITHOUT TIME ZONE

-- # A datetime can be cast to have the same fields, and times with a time zone
-- # are compared.
VALUES ROW(DATE '2020-01-01' = CAST(TIMESTAMP '2020-01-01 10:00:00' AS DATE), TIMESTAMP '2020-01-01 00:00:00+00:00' = TIMESTAMP '2020-01-01 00:00:00+00:00');
-- COL1: TRUE COL2: TRUE

-- # A NUMERIC is compared with a DOUBLE PRECISION as an approximate number. Its
-- # digits can have less than 32 bits, up to 53 bits, or more.
VALUES ROW(CAST(-100.5 AS DOUBLE PRECISION) = -100.5, CAST(-100.5 AS DOUBLE PRECISION) < -100.4);
VALUES ROW(CAST(98765432101.25 AS DOUBLE PRECISION) = 98765432101.25, CAST(-98765432101.25 AS DOUBLE PRECISION) = -98765432101.25);
VALUES ROW(CAST(-98765432101.25 AS DOUBLE PRECISION) > 98765432101.25, CAST(900719925474099.1 AS DOUBLE PRECISION) = 900719925474099.1);
VALUES CAST(12345678901234567890.5 AS DOUBLE PRECISION) = 12345678901234567890.5;
-- COL1: TRUE COL2: TRUE
-- COL1: TRUE COL2: TRUE
-- COL1: FALSE COL2: TRUE
-- COL1: TRUE
