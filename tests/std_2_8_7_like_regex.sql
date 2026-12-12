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
-- error 2201T: invalid XQuery option flag: invalid XQuery option flag "z"

-- # The predicate in a WHERE clause, with NULL rows.
CREATE TABLE t (s VARCHAR(10));
INSERT INTO t VALUES ('abc'), ('123'), (NULL);
SELECT s FROM t WHERE s LIKE_REGEX '[0-9]';
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- S: 123
