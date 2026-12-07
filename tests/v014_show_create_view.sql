-- # SHOW CREATE VIEW (V014-01) returns the SQL that creates the view again.
/* extensions V014-01 */
CREATE TABLE t1 (x INT);
CREATE VIEW v1 (a) AS SELECT x * 2 FROM t1 WHERE x > 1;
SHOW CREATE VIEW v1;
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- DEFINITION: CREATE VIEW "PUBLIC"."V1" ("A") AS SELECT x * 2 FROM t1 WHERE x > 1;

-- # The view must exist, and must not be a table.
/* extensions V014-01 */
CREATE TABLE t1 (x INT);
SHOW CREATE VIEW nope;
SHOW CREATE VIEW t1;
-- msg: CREATE TABLE 1
-- error 42P01: no such view: ":memory:".PUBLIC.NOPE
-- error 42601: syntax error: ":memory:".PUBLIC.T1 is a table, not a view

-- # It's flagged as V014-01.
/* extensions V014-01 */
/* flags */
CREATE TABLE t1 (x INT);
CREATE VIEW v1 AS SELECT x FROM t1;
SHOW CREATE VIEW v1;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE VIEW 1
-- #flags V014-01
-- DEFINITION: CREATE VIEW "PUBLIC"."V1" ("X") AS SELECT x FROM t1;

-- # A string with a control character (such as a newline or a tab) is a
-- # Unicode string in the definition, so that the definition does not have the
-- # character itself. A backslash is then two backslashes. Another string, and
-- # the white space between the tokens, do not change.
/* extensions V014-01 */
CREATE VIEW v1 AS SELECT 'a<U+000A>b' AS x, 'c\d<U+0009>''e' AS y,<U+000A>'f\g' AS z FROM (VALUES 1) t (n);
SHOW CREATE VIEW v1;
SELECT x = 'a' || U&'\000A' || 'b', y = 'c\d' || U&'\0009' || '''e' FROM v1;
SELECT view_definition FROM information_schema.views WHERE table_name = 'V1';
-- msg: CREATE VIEW 1
-- DEFINITION: CREATE VIEW "PUBLIC"."V1" ("X", "Y", "Z") AS SELECT U&'a\000Ab' AS x, U&'c\\d\0009''e' AS y,
-- 'f\g' AS z FROM (VALUES 1) t (n);
-- COL1: TRUE COL2: TRUE
-- VIEW_DEFINITION: SELECT U&'a\000Ab' AS x, U&'c\\d\0009''e' AS y,
-- 'f\g' AS z FROM (VALUES 1) t (n)
