-- # FLOAT4, FLOAT8 and DOUBLE are aliases for the approximate numeric types,
-- # which are vsql extensions (V703). FLOAT4 and FLOAT8 are not reserved words,
-- # so they can still be names, but DOUBLE is reserved, so a column named
-- # DOUBLE must be quoted.
/* extensions V703-01 V703-02 V703-03 */
CREATE TABLE float_aliases (float4 FLOAT4, float8 FLOAT8, "DOUBLE" DOUBLE);
-- msg: CREATE TABLE 1
INSERT INTO float_aliases VALUES (1.5, 2.5, 3.5);
-- msg: INSERT 1
SELECT float4, float8, "DOUBLE" FROM float_aliases;
-- FLOAT4: 1.5e0 FLOAT8: 2.5e0 DOUBLE: 3.5e0
SELECT column_name, data_type, numeric_precision FROM information_schema.columns WHERE table_name = 'FLOAT_ALIASES' ORDER BY column_name;
-- COLUMN_NAME: DOUBLE DATA_TYPE: DOUBLE PRECISION NUMERIC_PRECISION: 53
-- COLUMN_NAME: FLOAT4 DATA_TYPE: REAL NUMERIC_PRECISION: 24
-- COLUMN_NAME: FLOAT8 DATA_TYPE: DOUBLE PRECISION NUMERIC_PRECISION: 53

-- # A DOUBLE without PRECISION is DOUBLE PRECISION, and FLOAT4 and FLOAT8 are
-- # the same as REAL and DOUBLE PRECISION in a cast.
/* extensions V703-01 V703-02 V703-03 */
VALUES (CAST(1 AS FLOAT4), CAST(2 AS FLOAT8), CAST(3 AS DOUBLE), CAST(4 AS DOUBLE PRECISION));
-- COL1: 1e0 COL2: 2e0 COL3: 3e0 COL4: 4e0

/* flags */
/* extensions V703-01 V703-02 V703-03 */
CREATE TABLE float_flags (a FLOAT4, b FLOAT8, c DOUBLE);
-- #flags V703-01, V703-02, V703-03
-- msg: CREATE TABLE 1

/* flags */
CREATE TABLE double_precision (a DOUBLE PRECISION);
-- #flags
-- msg: CREATE TABLE 1
