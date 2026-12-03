-- # A function that doesn't exist is an error that shows the types of the
-- # arguments, which is how a function is chosen. A literal like 1 is a
-- # SMALLINT.
VALUES no_such_function();
VALUES no_such_function(1);
VALUES no_such_function(1, 'a', 2.5);
-- error 42883: function does not exist: NO_SUCH_FUNCTION()
-- error 42883: function does not exist: NO_SUCH_FUNCTION(INTEGER)
-- error 42883: function does not exist: NO_SUCH_FUNCTION(INTEGER, CHARACTER(1), NUMERIC(2, 1))

-- # An argument can't be left out.
VALUES no_such_function(1,);
-- error 42601: syntax error: unexpected ")" at line 1, column 27 near "(1,)"; hint: remove the "," before )

-- # Each argument of a function that CREATE FUNCTION registers is assigned to
-- # the type of its parameter (9.18, General Rules, 4.c.i). A CHARACTER is
-- # padded with spaces, and a string that is too long is an error, unless
-- # only spaces are removed.
/* external_function CREATE FUNCTION fixed(x CHARACTER(3)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION short(x VARCHAR(2)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION small_lob(x CLOB(2)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
VALUES fixed('a');
VALUES short('ab   ');
VALUES short('abcdef');
VALUES small_lob('abc');
VALUES fixed(CAST(NULL AS VARCHAR(10)));
-- COL1: [a  ]
-- COL1: [ab]
-- error 22001: string data right truncation for CHARACTER VARYING(2)
-- error 22001: string data right truncation for CHARACTER LARGE OBJECT(2)
-- COL1: [NULL]

-- # An exact number is assigned to the precision and scale of the parameter,
-- # and to the precision of a DECFLOAT. A number that doesn't fit is an error.
/* external_function CREATE FUNCTION money(x NUMERIC(5, 2)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION decimal_float(x DECFLOAT) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION small_decimal_float(x DECFLOAT(16)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
VALUES money(1.567);
VALUES money(12345);
VALUES decimal_float(1.5);
VALUES decimal_float(15);
VALUES small_decimal_float(1.23456789012345678);
-- COL1: [1.56]
-- error 22003: numeric value out of range
-- COL1: [1.5]
-- COL1: [15]
-- COL1: [1.234567890123457]

-- # A DATE argument of a TIMESTAMP parameter is a TIMESTAMP with the precision
-- # of the parameter.
/* external_function CREATE FUNCTION at_time(x TIMESTAMP(2)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
VALUES at_time(DATE '2020-01-02');
-- COL1: [2020-01-02T00:00:00.00]
