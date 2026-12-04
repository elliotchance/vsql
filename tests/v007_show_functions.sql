-- # SHOW FUNCTIONS is a vsql extension (V007-01). It has a prototype for each
-- # function, also the ones that are built in. Each overload is a row. A
-- # function that is part of the grammar is only its name. LIKE (V007-02) only
-- # matches the name, not the prototype.
/* extensions V007-01 V007-02 */
/* flags */
SHOW FUNCTIONS LIKE 'gcd';
show functions like 'NOW';
SHOW FUNCTIONS LIKE 'SUBSTRING';
SHOW FUNCTIONS LIKE '%INTEGER%';
-- #flags V007-01, V007-02
-- PROTOTYPE: GCD(A BIGINT, B BIGINT) RETURNS BIGINT
-- PROTOTYPE: GCD(A BIGINT, B INTEGER) RETURNS BIGINT
-- PROTOTYPE: GCD(A BIGINT, B SMALLINT) RETURNS BIGINT
-- PROTOTYPE: GCD(A INTEGER, B BIGINT) RETURNS BIGINT
-- PROTOTYPE: GCD(A INTEGER, B INTEGER) RETURNS INTEGER
-- PROTOTYPE: GCD(A INTEGER, B SMALLINT) RETURNS INTEGER
-- PROTOTYPE: GCD(A SMALLINT, B BIGINT) RETURNS BIGINT
-- PROTOTYPE: GCD(A SMALLINT, B INTEGER) RETURNS INTEGER
-- PROTOTYPE: GCD(A SMALLINT, B SMALLINT) RETURNS SMALLINT
-- #flags V007-01, V007-02
-- PROTOTYPE: NOW() RETURNS TIMESTAMP WITH TIME ZONE
-- #flags V007-01, V007-02
-- PROTOTYPE: SUBSTRING
-- #flags V007-01, V007-02

-- # A function is not in a schema, so SHOW FUNCTIONS cannot have IN.
SHOW FUNCTIONS IN s1;
-- error 42601: syntax error: unexpected IN at line 1, column 16 near "SHOW FUNCTIONS IN s1"
