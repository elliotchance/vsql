-- # LIKE_REGEX is true when the XQuery regular expression matches any part of
-- # the string (F841), the same as fn:matches in XQuery.
VALUES 'banana' LIKE_REGEX 'an';
VALUES 'banana' LIKE_REGEX '^an';
VALUES 'banana' LIKE_REGEX 'a.*a';
VALUES 'banana' NOT LIKE_REGEX '^an';
VALUES 'banana' LIKE_REGEX 'x';
-- COL1: TRUE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: FALSE

-- # A NULL value, pattern or flag is UNKNOWN.
VALUES CAST(NULL AS VARCHAR(10)) LIKE_REGEX 'a';
VALUES 'a' LIKE_REGEX CAST(NULL AS VARCHAR(10));
VALUES 'a' LIKE_REGEX 'a' FLAG CAST(NULL AS VARCHAR(10));
-- COL1: UNKNOWN
-- COL1: UNKNOWN
-- COL1: UNKNOWN

-- # FLAG has the XQuery option flags: i (case-insensitive), s (dot matches a
-- # new line), m (^ and $ at a line boundary), x (ignore whitespace in the
-- # pattern) and q (the pattern is literal).
VALUES 'BANANA' LIKE_REGEX 'an';
VALUES 'BANANA' LIKE_REGEX 'an' FLAG 'i';
VALUES 'a' || U&'\000A' || 'b' LIKE_REGEX 'a.b';
VALUES 'a' || U&'\000A' || 'b' LIKE_REGEX 'a.b' FLAG 's';
VALUES 'a' || U&'\000A' || 'b' LIKE_REGEX '^b' FLAG 'm';
VALUES 'ab' LIKE_REGEX 'a b' FLAG 'x';
VALUES 'axb' LIKE_REGEX 'a.b';
VALUES 'axb' LIKE_REGEX 'a.b' FLAG 'q';
-- COL1: FALSE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: FALSE

-- # The pattern, flag and value must be character strings.
VALUES 1 LIKE_REGEX 'a';
-- error 42883: operator does not exist: INTEGER LIKE_REGEX CHARACTER

-- # An invalid pattern is 2201S, and an invalid flag is 2201T.
VALUES 'a' LIKE_REGEX '(';
VALUES 'a' LIKE_REGEX 'a' FLAG 'z';
-- error 2201S: invalid XQuery regular expression: expected ")"
-- error 2201T: invalid XQuery option flag: "z"

-- # The predicate in a WHERE clause, with NULL rows.
CREATE TABLE t (s VARCHAR(10));
INSERT INTO t VALUES ('abc'), ('123'), (NULL);
SELECT s FROM t WHERE s LIKE_REGEX '[0-9]';
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- S: 123

-- # A test with the flags directive, which every feature needs (see
-- # docs/testing.rst).
/* flags */
VALUES 'banana' LIKE_REGEX 'an';
-- #flags F641, F661, F841
-- COL1: TRUE

-- # A pattern or a flag that isn't a literal (or a dynamic parameter) is
-- # Feature F847.
/* flags */
CREATE TABLE t2 (s VARCHAR(10), p VARCHAR(10), f VARCHAR(10));
INSERT INTO t2 VALUES ('banana', 'an', 'i');
SELECT s FROM t2 WHERE s LIKE_REGEX p FLAG f;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: INSERT 1
-- #flags F841, F847
-- S: banana

-- # The predicate is pushed down into the query of the view, and EXPLAIN
-- # prints it.
CREATE TABLE tv (s VARCHAR(10));
INSERT INTO tv VALUES ('abc'), ('123');
CREATE VIEW v AS SELECT s FROM tv;
SELECT s FROM v WHERE s LIKE_REGEX '[0-9]';
/* extensions V001-01 */
EXPLAIN SELECT s FROM v WHERE s LIKE_REGEX '[0-9]';
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: CREATE VIEW 1
-- S: 123
-- STEP: 1 DESCRIPTION: Read all of TV
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE_REGEX '[0-9]'
-- STEP: 3 DESCRIPTION: Calculate S from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as V
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where S LIKE_REGEX '[0-9]'
-- STEP: 6 DESCRIPTION: Calculate S from step 5

-- # A dynamic parameter is a CHARACTER VARYING in the value, pattern and flag
-- # positions, even when all three are parameters (20.7, General Rules,
-- # 5.a.xxv and 5.a.xxxvi).
/* params 'BANANA' 'an' 'i' */
VALUES ? LIKE_REGEX ? FLAG ?;
-- #params VALUES 'BANANA' LIKE_REGEX 'an' FLAG 'i'
-- COL1: TRUE
