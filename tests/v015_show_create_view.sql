-- # SHOW CREATE VIEW (V015-01) returns the SQL that creates the view again.
/* extensions V015-01 */
CREATE TABLE t1 (x INT);
CREATE VIEW v1 (a) AS SELECT x * 2 FROM t1 WHERE x > 1;
SHOW CREATE VIEW v1;
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- DEFINITION: CREATE VIEW "PUBLIC"."V1" ("A") AS SELECT x * 2 FROM t1 WHERE x > 1;

-- # The view must exist, and must not be a table.
/* extensions V015-01 */
CREATE TABLE t1 (x INT);
SHOW CREATE VIEW nope;
SHOW CREATE VIEW t1;
-- msg: CREATE TABLE 1
-- error 42P01: no such view: ":memory:".PUBLIC.NOPE
-- error 42601: syntax error: ":memory:".PUBLIC.T1 is a table, not a view
