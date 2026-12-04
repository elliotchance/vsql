-- # The start position and string length of SUBSTRING must be an exact numeric
-- # with scale 0 (Syntax Rules, 3). A dynamic parameter is a NUMERIC with scale
-- # 0 (see std_2_20_7_dynamic_parameter_types.sql).
VALUES SUBSTRING('hello' FROM 2.5);
VALUES SUBSTRING('hello' FROM 1 FOR 2.9);
VALUES SUBSTRING('hello' FROM 1e0);
VALUES SUBSTRING('hello' FROM 1.5 + 1);
VALUES SUBSTRING('hello' FROM CAST(2 AS NUMERIC(3)) FOR CAST(2 AS BIGINT));
VALUES SUBSTRING('hello' FROM 1 + 1);
-- error 42601: syntax error: SUBSTRING start position must be an exact numeric with scale 0, got NUMERIC(2, 1)
-- error 42601: syntax error: SUBSTRING string length must be an exact numeric with scale 0, got NUMERIC(2, 1)
-- error 42601: syntax error: SUBSTRING start position must be an exact numeric with scale 0, got DOUBLE PRECISION
-- error 42601: syntax error: SUBSTRING start position must be an exact numeric with scale 0, got NUMERIC(12, 1)
-- COL1: el
-- COL1: ello

/* params 2e0 */
VALUES SUBSTRING('hello' FROM ?);
-- #params VALUES SUBSTRING('hello' FROM 2.0e0)
-- COL1: ello

-- # The value of a dynamic parameter is cast to a whole number.
/* params 2.5 */
VALUES SUBSTRING('hello' FROM ?);
-- #params VALUES SUBSTRING('hello' FROM 2.5e0)
-- COL1: ello

/* params 2.5e0 */
VALUES SUBSTRING('hello' FROM 1 FOR ?);
-- #params VALUES SUBSTRING('hello' FROM 1 FOR 2.5e0)
-- COL1: he
