-- # VSQL.FUNCTIONS (V601-01) has a row for each function that can be called:
-- # each overload of a built-in function, and each function that
-- # create_function registers. It has the columns of ROUTINES. A built-in
-- # function is described as an external function, as if CREATE FUNCTION made
-- # it, and it also has a category and a short and long description, which
-- # are the same as the docs.
SELECT specific_catalog, specific_schema, specific_name, routine_catalog, routine_schema, routine_name, routine_type, data_type, numeric_precision, dtd_identifier, routine_body, external_name, external_language, parameter_style, is_deterministic, sql_data_access, is_null_call, category, short_description FROM vsql.functions WHERE routine_name = 'CBRT';
SELECT REPLACE(long_description, CHR(10), ' ') FROM vsql.functions WHERE routine_name = 'CBRT';
-- SPECIFIC_CATALOG: :memory: SPECIFIC_SCHEMA: VSQL SPECIFIC_NAME: CBRT_1 ROUTINE_CATALOG: :memory: ROUTINE_SCHEMA: VSQL ROUTINE_NAME: CBRT ROUTINE_TYPE: FUNCTION DATA_TYPE: DOUBLE PRECISION NUMERIC_PRECISION: 53 DTD_IDENTIFIER: 0 ROUTINE_BODY: EXTERNAL EXTERNAL_NAME: CBRT EXTERNAL_LANGUAGE: C PARAMETER_STYLE: GENERAL IS_DETERMINISTIC: YES SQL_DATA_ACCESS: NO SQL IS_NULL_CALL: YES CATEGORY: Exponent and Logarithm SHORT_DESCRIPTION: Cube root
-- COL1: Cube root. Unlike SQRT, the argument can be negative, so CBRT(-8) is -2. The result is approximate, even for a perfect cube.  CBRT is a vsql extension flagged by V403-10 (see sql-flagging).

-- # Each overload has a specific name that's numbered in the order they're
-- # registered. They're ordered by name, then by that number.
SELECT specific_name, data_type FROM vsql.functions WHERE routine_name IN ('MAKE_DATE', 'SIGN', 'PI');
-- SPECIFIC_NAME: MAKE_DATE_1 DATA_TYPE: DATE
-- SPECIFIC_NAME: PI_1 DATA_TYPE: DOUBLE PRECISION
-- SPECIFIC_NAME: SIGN_1 DATA_TYPE: DOUBLE PRECISION
-- SPECIFIC_NAME: SIGN_2 DATA_TYPE: NUMERIC
-- SPECIFIC_NAME: SIGN_3 DATA_TYPE: SMALLINT
-- SPECIFIC_NAME: SIGN_4 DATA_TYPE: INTEGER
-- SPECIFIC_NAME: SIGN_5 DATA_TYPE: BIGINT
-- SPECIFIC_NAME: SIGN_6 DATA_TYPE: DECFLOAT

-- # A function that vsql has beyond the standard is in the VSQL schema (so it
-- # can be called as VSQL.GCD). A standard function, such as ABS or UPPER, and
-- # an aggregate function, such as PRODUCT, aren't in a schema. An aggregate
-- # function is deterministic.
SELECT routine_name, routine_catalog, routine_schema, is_deterministic, is_null_call, data_type FROM vsql.functions WHERE specific_name IN ('GCD_1', 'ABS_1', 'UPPER_1', 'PRODUCT_1');
-- ROUTINE_NAME: ABS ROUTINE_CATALOG: NULL ROUTINE_SCHEMA: NULL IS_DETERMINISTIC: YES IS_NULL_CALL: YES DATA_TYPE: DOUBLE PRECISION
-- ROUTINE_NAME: GCD ROUTINE_CATALOG: :memory: ROUTINE_SCHEMA: VSQL IS_DETERMINISTIC: YES IS_NULL_CALL: YES DATA_TYPE: SMALLINT
-- ROUTINE_NAME: PRODUCT ROUTINE_CATALOG: NULL ROUTINE_SCHEMA: NULL IS_DETERMINISTIC: YES IS_NULL_CALL: YES DATA_TYPE: BIGINT
-- ROUTINE_NAME: UPPER ROUTINE_CATALOG: NULL ROUTINE_SCHEMA: NULL IS_DETERMINISTIC: YES IS_NULL_CALL: YES DATA_TYPE: CHARACTER LARGE OBJECT

-- # A function that can return a different result for the same arguments isn't
-- # deterministic. A character string result can have any length.
SELECT routine_name, is_deterministic FROM vsql.functions WHERE specific_name IN ('NOW_1', 'RANDOM_1');
SELECT data_type, character_maximum_length, character_octet_length, character_set_name FROM vsql.functions WHERE routine_name = 'SPLIT_PART';
-- ROUTINE_NAME: NOW IS_DETERMINISTIC: NO
-- ROUTINE_NAME: RANDOM IS_DETERMINISTIC: NO
-- DATA_TYPE: CHARACTER VARYING CHARACTER_MAXIMUM_LENGTH: 10485760 CHARACTER_OCTET_LENGTH: 41943040 CHARACTER_SET_NAME: UTF8

-- # A function that's part of the grammar, such as SUBSTRING or RANK, has one
-- # row. It doesn't have a data type, an external name or parameters, and
-- # IS_NULL_CALL depends on its arguments. It's deterministic, unless it can
-- # return a different result for the same arguments, such as CURRENT_DATE.
SELECT specific_name, routine_schema, data_type, dtd_identifier, external_name, external_language, parameter_style, is_deterministic, is_null_call, category FROM vsql.functions WHERE routine_name IN ('SUBSTRING', 'RANK', 'COALESCE', 'CURRENT_DATE', 'CURRENT_SCHEMA', 'DIAGNOSTICS');
-- SPECIFIC_NAME: COALESCE_1 ROUTINE_SCHEMA: NULL DATA_TYPE: NULL DTD_IDENTIFIER: NULL EXTERNAL_NAME: NULL EXTERNAL_LANGUAGE: NULL PARAMETER_STYLE: NULL IS_DETERMINISTIC: YES IS_NULL_CALL: NULL CATEGORY: Conditional
-- SPECIFIC_NAME: CURRENT_DATE_1 ROUTINE_SCHEMA: NULL DATA_TYPE: NULL DTD_IDENTIFIER: NULL EXTERNAL_NAME: NULL EXTERNAL_LANGUAGE: NULL PARAMETER_STYLE: NULL IS_DETERMINISTIC: NO IS_NULL_CALL: NULL CATEGORY: Date and Time
-- SPECIFIC_NAME: CURRENT_SCHEMA_1 ROUTINE_SCHEMA: NULL DATA_TYPE: NULL DTD_IDENTIFIER: NULL EXTERNAL_NAME: NULL EXTERNAL_LANGUAGE: NULL PARAMETER_STYLE: NULL IS_DETERMINISTIC: NO IS_NULL_CALL: NULL CATEGORY: Session
-- SPECIFIC_NAME: DIAGNOSTICS_1 ROUTINE_SCHEMA: NULL DATA_TYPE: NULL DTD_IDENTIFIER: NULL EXTERNAL_NAME: NULL EXTERNAL_LANGUAGE: NULL PARAMETER_STYLE: NULL IS_DETERMINISTIC: NO IS_NULL_CALL: NULL CATEGORY: Diagnostics
-- SPECIFIC_NAME: RANK_1 ROUTINE_SCHEMA: NULL DATA_TYPE: NULL DTD_IDENTIFIER: NULL EXTERNAL_NAME: NULL EXTERNAL_LANGUAGE: NULL PARAMETER_STYLE: NULL IS_DETERMINISTIC: YES IS_NULL_CALL: NULL CATEGORY: Aggregate
-- SPECIFIC_NAME: SUBSTRING_1 ROUTINE_SCHEMA: NULL DATA_TYPE: NULL DTD_IDENTIFIER: NULL EXTERNAL_NAME: NULL EXTERNAL_LANGUAGE: NULL PARAMETER_STYLE: NULL IS_DETERMINISTIC: YES IS_NULL_CALL: NULL CATEGORY: String

-- # Every built-in function has a category and descriptions, as plain text
-- # (without the markup of the docs). Another name for a function is the same
-- # as that function. The functions are not counted, so that a change that
-- # adds a function does not change this test.
SELECT COUNT(*) FROM vsql.functions WHERE routine_schema IS NULL AND (category IS NULL OR short_description IS NULL OR long_description IS NULL);
SELECT COUNT(*) FROM vsql.functions WHERE short_description LIKE '%`%' OR long_description LIKE '%`%' OR long_description LIKE '%:doc:%' OR long_description LIKE '%.. code-block::%';
SELECT DISTINCT routine_name, short_description FROM vsql.functions WHERE routine_name IN ('CEILING', 'CHARACTER_LENGTH');
SELECT REPLACE(long_description, CHR(10), ' ') FROM vsql.functions WHERE routine_name = 'CURRENT_CATALOG';
-- COL1: 0
-- COL1: 0
-- ROUTINE_NAME: CEILING SHORT_DESCRIPTION: Same as CEIL
-- ROUTINE_NAME: CHARACTER_LENGTH SHORT_DESCRIPTION: Same as CHAR_LENGTH
-- COL1: CURRENT_CATALOG is the name of the current catalog, which is the file name up to the first .. So, if the complete file path is /tmp/mydb.cool.vsql the CURRENT_CATALOG would be mydb. It can be changed with set-catalog.  When using in-memory databases, the CURRENT_CATALOG will be :memory:.

-- # A function that create_function registers is in FUNCTIONS and ROUTINES,
-- # without a category or descriptions, even if it has the name of a built-in
-- # function.
/* external_function CREATE FUNCTION count_nulls(x INTEGER, y INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION gcd(x VARCHAR(10)) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
SELECT specific_name, routine_schema, external_name, parameter_style, is_deterministic, is_null_call, category, short_description, long_description FROM vsql.functions WHERE routine_name = 'COUNT_NULLS' OR specific_name = 'GCD_10';
SELECT specific_name FROM information_schema.routines;
-- SPECIFIC_NAME: COUNT_NULLS_1 ROUTINE_SCHEMA: VSQL EXTERNAL_NAME: COUNT_NULLS PARAMETER_STYLE: SQL IS_DETERMINISTIC: NO IS_NULL_CALL: NO CATEGORY: NULL SHORT_DESCRIPTION: NULL LONG_DESCRIPTION: NULL
-- SPECIFIC_NAME: GCD_10 ROUTINE_SCHEMA: VSQL EXTERNAL_NAME: GCD PARAMETER_STYLE: SQL IS_DETERMINISTIC: NO IS_NULL_CALL: NO CATEGORY: NULL SHORT_DESCRIPTION: NULL LONG_DESCRIPTION: NULL
-- SPECIFIC_NAME: COUNT_NULLS_1
-- SPECIFIC_NAME: GCD_1

-- # The PostgreSQL functions are in FUNCTIONS when they're registered for
-- # PostgreSQL clients. They're called when an argument is NULL, so
-- # IS_NULL_CALL is NO. A variadic function, such as CONCAT, is also called
-- # when an argument is NULL, which it leaves out.
/* postgresql */
SELECT specific_name, is_deterministic, sql_data_access, is_null_call FROM vsql.functions WHERE routine_name IN ('VERSION', 'CONCAT', 'CONCAT_WS');
-- SPECIFIC_NAME: CONCAT_1 IS_DETERMINISTIC: YES SQL_DATA_ACCESS: NO SQL IS_NULL_CALL: NO
-- SPECIFIC_NAME: CONCAT_WS_1 IS_DETERMINISTIC: YES SQL_DATA_ACCESS: NO SQL IS_NULL_CALL: NO
-- SPECIFIC_NAME: VERSION_1 IS_DETERMINISTIC: NO SQL_DATA_ACCESS: NO SQL IS_NULL_CALL: NO

-- # VSQL.FUNCTION_PARAMETERS (V601-02) has a row for each parameter of each
-- # function in FUNCTIONS, with the columns of PARAMETERS. The parameters of a
-- # function that vsql has beyond the standard have names, which aren't
-- # reserved words.
SELECT * FROM vsql.function_parameters WHERE specific_name = 'GCD_1';
-- SPECIFIC_CATALOG: :memory: SPECIFIC_SCHEMA: VSQL SPECIFIC_NAME: GCD_1 ORDINAL_POSITION: 1 PARAMETER_MODE: IN IS_RESULT: NO AS_LOCATOR: NO PARAMETER_NAME: A FROM_SQL_SPECIFIC_CATALOG: NULL FROM_SQL_SPECIFIC_SCHEMA: NULL FROM_SQL_SPECIFIC_NAME: NULL TO_SQL_SPECIFIC_CATALOG: NULL TO_SQL_SPECIFIC_SCHEMA: NULL TO_SQL_SPECIFIC_NAME: NULL DATA_TYPE: SMALLINT CHARACTER_MAXIMUM_LENGTH: NULL CHARACTER_OCTET_LENGTH: NULL CHARACTER_SET_CATALOG: NULL CHARACTER_SET_SCHEMA: NULL CHARACTER_SET_NAME: NULL COLLATION_CATALOG: NULL COLLATION_SCHEMA: NULL COLLATION_NAME: NULL NUMERIC_PRECISION: 16 NUMERIC_PRECISION_RADIX: 2 NUMERIC_SCALE: 0 DATETIME_PRECISION: NULL INTERVAL_TYPE: NULL INTERVAL_PRECISION: NULL UDT_CATALOG: NULL UDT_SCHEMA: NULL UDT_NAME: NULL SCOPE_CATALOG: NULL SCOPE_SCHEMA: NULL SCOPE_NAME: NULL MAXIMUM_CARDINALITY: NULL DTD_IDENTIFIER: 1
-- SPECIFIC_CATALOG: :memory: SPECIFIC_SCHEMA: VSQL SPECIFIC_NAME: GCD_1 ORDINAL_POSITION: 2 PARAMETER_MODE: IN IS_RESULT: NO AS_LOCATOR: NO PARAMETER_NAME: B FROM_SQL_SPECIFIC_CATALOG: NULL FROM_SQL_SPECIFIC_SCHEMA: NULL FROM_SQL_SPECIFIC_NAME: NULL TO_SQL_SPECIFIC_CATALOG: NULL TO_SQL_SPECIFIC_SCHEMA: NULL TO_SQL_SPECIFIC_NAME: NULL DATA_TYPE: SMALLINT CHARACTER_MAXIMUM_LENGTH: NULL CHARACTER_OCTET_LENGTH: NULL CHARACTER_SET_CATALOG: NULL CHARACTER_SET_SCHEMA: NULL CHARACTER_SET_NAME: NULL COLLATION_CATALOG: NULL COLLATION_SCHEMA: NULL COLLATION_NAME: NULL NUMERIC_PRECISION: 16 NUMERIC_PRECISION_RADIX: 2 NUMERIC_SCALE: 0 DATETIME_PRECISION: NULL INTERVAL_TYPE: NULL INTERVAL_PRECISION: NULL UDT_CATALOG: NULL UDT_SCHEMA: NULL UDT_NAME: NULL SCOPE_CATALOG: NULL SCOPE_SCHEMA: NULL SCOPE_NAME: NULL MAXIMUM_CARDINALITY: NULL DTD_IDENTIFIER: 2

SELECT specific_name, ordinal_position, parameter_name FROM vsql.function_parameters WHERE specific_name IN ('ROUND_1', 'ROUND_2', 'MAKE_TIME_1', 'ABS_1');
-- SPECIFIC_NAME: ABS_1 ORDINAL_POSITION: 1 PARAMETER_NAME: NULL
-- SPECIFIC_NAME: MAKE_TIME_1 ORDINAL_POSITION: 1 PARAMETER_NAME: HOURS
-- SPECIFIC_NAME: MAKE_TIME_1 ORDINAL_POSITION: 2 PARAMETER_NAME: MINUTES
-- SPECIFIC_NAME: MAKE_TIME_1 ORDINAL_POSITION: 3 PARAMETER_NAME: SECONDS
-- SPECIFIC_NAME: ROUND_1 ORDINAL_POSITION: 1 PARAMETER_NAME: X
-- SPECIFIC_NAME: ROUND_2 ORDINAL_POSITION: 1 PARAMETER_NAME: X
-- SPECIFIC_NAME: ROUND_2 ORDINAL_POSITION: 2 PARAMETER_NAME: PLACES

-- # A variadic function, such as CONCAT, has a last parameter named VARIADIC
-- # for the rest of its arguments. It's an ARRAY, without a maximum
-- # cardinality or any other type information. An interval parameter can have
-- # any fields.
SELECT specific_name, ordinal_position, parameter_name, data_type, character_maximum_length, character_set_name, numeric_precision, maximum_cardinality, dtd_identifier FROM vsql.function_parameters WHERE specific_name IN ('CONCAT_1', 'CONCAT_WS_1');
SELECT data_type, interval_type, interval_precision, datetime_precision FROM vsql.function_parameters WHERE specific_name = 'ANY_VALUE_19';
-- SPECIFIC_NAME: CONCAT_1 ORDINAL_POSITION: 1 PARAMETER_NAME: VARIADIC DATA_TYPE: ARRAY CHARACTER_MAXIMUM_LENGTH: NULL CHARACTER_SET_NAME: NULL NUMERIC_PRECISION: NULL MAXIMUM_CARDINALITY: NULL DTD_IDENTIFIER: 1
-- SPECIFIC_NAME: CONCAT_WS_1 ORDINAL_POSITION: 1 PARAMETER_NAME: SEPARATOR DATA_TYPE: CHARACTER VARYING CHARACTER_MAXIMUM_LENGTH: 10485760 CHARACTER_SET_NAME: UTF8 NUMERIC_PRECISION: NULL MAXIMUM_CARDINALITY: NULL DTD_IDENTIFIER: 1
-- SPECIFIC_NAME: CONCAT_WS_1 ORDINAL_POSITION: 2 PARAMETER_NAME: VARIADIC DATA_TYPE: ARRAY CHARACTER_MAXIMUM_LENGTH: NULL CHARACTER_SET_NAME: NULL NUMERIC_PRECISION: NULL MAXIMUM_CARDINALITY: NULL DTD_IDENTIFIER: 2
-- DATA_TYPE: INTERVAL INTERVAL_TYPE: NULL INTERVAL_PRECISION: NULL DATETIME_PRECISION: NULL

-- # A function without parameters, such as PI, or that's part of the grammar,
-- # such as SUBSTRING, has no rows. Every parameter belongs to a function in
-- # FUNCTIONS.
SELECT COUNT(*) FROM vsql.function_parameters WHERE specific_name IN ('PI_1', 'SUBSTRING_1');
SELECT COUNT(*) FROM vsql.function_parameters AS p WHERE NOT EXISTS (SELECT * FROM vsql.functions AS f WHERE f.specific_name = p.specific_name);
-- COL1: 0
-- COL1: 0

-- # The views are in the VSQL schema, so they can't be changed.
DELETE FROM vsql.functions;
-- error 42501: insufficient privilege: VSQL is read-only

-- # Reading the views is flagged.
/* flags */
SELECT COUNT(*) FROM vsql.functions WHERE routine_name = 'GCD';
SELECT COUNT(*) FROM vsql.function_parameters WHERE specific_name = 'GCD_1';
-- #flags V601-01
-- COL1: 9
-- #flags F391, V601-02
-- COL1: 2
