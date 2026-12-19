-- # LOG2 is a vsql extension (V403-30): the logarithm in base 2, the same as
-- # LOG(2, x).

VALUES LOG2(8);
-- COL1: 3e0

VALUES LOG2(1024);
-- COL1: 10e0

VALUES LOG2(0.5);
-- COL1: -1e0

VALUES LOG2(1);
-- COL1: 0e0

-- # The argument must be greater than 0, like LOG.
VALUES LOG2(0);
-- error 22003: numeric value out of range

VALUES LOG2(-1);
-- error 22003: numeric value out of range

-- # NULL is NULL, and any number is converted to a DOUBLE PRECISION.
VALUES ROW(LOG2(CAST(NULL AS DOUBLE PRECISION)), LOG2(CAST(8 AS NUMERIC(1))), LOG2(CAST(1024 AS SMALLINT)));
-- COL1: NULL COL2: 3e0 COL3: 10e0

-- # The flagger.
/* flags */
VALUES LOG2(8);
-- #flags V403-30
-- COL1: 3e0
