-- # SHOW SCHEMAS is a vsql extension (V008-01). It is the schemas of the
-- # current catalog, sorted by name. LIKE is V008-02.
/* extensions V008-01 V008-02 */
/* flags */
CREATE SCHEMA s1;
SHOW SCHEMAS;
show schemas like 'p%';
-- #flags F171
-- msg: CREATE SCHEMA 1
-- #flags V008-01
-- SCHEMA_NAME: INFORMATION_SCHEMA
-- SCHEMA_NAME: PUBLIC
-- SCHEMA_NAME: S1
-- SCHEMA_NAME: VSQL
-- #flags V008-01, V008-02
-- SCHEMA_NAME: PUBLIC

-- # A schema is not in a schema, so SHOW SCHEMAS cannot have IN.
SHOW SCHEMAS IN s1;
-- error 42601: syntax error: unexpected IN at line 1, column 14 near "SHOW SCHEMAS IN s1"
