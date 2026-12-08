-- # OCCURRENCES_REGEX is the number of matches of an XQuery regular
-- # expression that don't overlap (General Rules, 18.b.iv). The result is an
-- # INTEGER (Syntax Rules, 1).
/* types */
VALUES OCCURRENCES_REGEX('a' IN 'banana');
-- COL1: 3 (INTEGER)

/* flags */
VALUES OCCURRENCES_REGEX('an' IN 'banana');
-- #flags F641, F661, F842
-- COL1: 2

VALUES ROW(OCCURRENCES_REGEX('ana' IN 'banana'), OCCURRENCES_REGEX('x' IN 'banana'), OCCURRENCES_REGEX('[a-c]' IN 'abcd'));
-- COL1: 1 COL2: 0 COL3: 3

VALUES ROW(OCCURRENCES_REGEX('[a-z]+' IN 'one two  three'), OCCURRENCES_REGEX('A' FLAG 'i' IN 'banana' FROM 3), OCCURRENCES_REGEX('A.' FLAG 'i' IN 'ABCABCAXYaxy' FROM 1));
-- COL1: 3 COL2: 2 COL3: 4

-- # The next match starts at the end of the match before it. An empty match
-- # is a match, and the next match starts after it. Thus, a pattern that can
-- # be empty also matches at the end of the string (9.28, General Rules,
-- # 11.b).
VALUES ROW(OCCURRENCES_REGEX('x*' IN 'abc'), OCCURRENCES_REGEX('a*' IN 'baaac'), OCCURRENCES_REGEX('' IN 'ab'));
-- COL1: 4 COL2: 4 COL3: 3

-- # The match at a position is the match that a backtracking matcher finds
-- # first: an alternation tries its branches from the left, a greedy
-- # quantifier tries the most repetitions first and a reluctant quantifier
-- # ("?" after it) tries the fewest first.
VALUES ROW(OCCURRENCES_REGEX('a|ab|b' IN 'ab'), OCCURRENCES_REGEX('ab|a|b' IN 'ab'));
-- COL1: 2 COL2: 1

VALUES ROW(OCCURRENCES_REGEX('a+' IN 'aaa'), OCCURRENCES_REGEX('a+?' IN 'aaa'), OCCURRENCES_REGEX('a*?' IN 'aa'));
-- COL1: 1 COL2: 3 COL3: 3

VALUES ROW(OCCURRENCES_REGEX('a{1,2}' IN 'aaaa'), OCCURRENCES_REGEX('a{1,2}?' IN 'aaaa'), OCCURRENCES_REGEX('a{2}' IN 'aaaaa'), OCCURRENCES_REGEX('a{2,}' IN 'aaaaa'));
-- COL1: 2 COL2: 4 COL3: 2 COL4: 1

VALUES ROW(OCCURRENCES_REGEX('(a?){3}' IN 'aab'), OCCURRENCES_REGEX('(a?)*' IN 'b'), OCCURRENCES_REGEX('(a|ab)(c|bcd)' IN 'abcd abc'));
-- COL1: 3 COL2: 2 COL3: 2

VALUES ROW(OCCURRENCES_REGEX('(a|aa)*b' IN 'aaab'), OCCURRENCES_REGEX('(?:ab)+' IN 'ababxab'), OCCURRENCES_REGEX('a$' FLAG 'm' IN 'a' || CHR(10) || 'a'), OCCURRENCES_REGEX('a$' IN 'a' || CHR(10) || 'a'));
-- COL1: 1 COL2: 2 COL3: 2 COL4: 1

-- # A back-reference matches the characters of its group.
VALUES ROW(OCCURRENCES_REGEX('(a)\1' IN 'aaaaa'), OCCURRENCES_REGEX('(.)\1' IN 'aabccd'), OCCURRENCES_REGEX('(a|b)\1' FLAG 'i' IN 'aAbBab'));
-- COL1: 2 COL2: 2 COL3: 2

-- # The match can start at or after the start position (FROM). Without FROM,
-- # it's 1 (Syntax Rules, 3.c). "^" still only matches at the start of the
-- # string (or of a line, with the "m" flag).
VALUES ROW(OCCURRENCES_REGEX('a' IN 'banana' FROM 3), OCCURRENCES_REGEX('a' IN 'banana' FROM 6), OCCURRENCES_REGEX('^a' IN 'aaa'), OCCURRENCES_REGEX('^a' IN 'aaa' FROM 2));
-- COL1: 2 COL2: 1 COL3: 1 COL4: 0

-- # A start position that isn't in the string is -1, even for an empty string
-- # (General Rules, 18.b.ii).
VALUES ROW(OCCURRENCES_REGEX('a' IN 'banana' FROM 0), OCCURRENCES_REGEX('a' IN 'banana' FROM 7), OCCURRENCES_REGEX('x*' IN ''), OCCURRENCES_REGEX('a' IN 'banana' FROM -5));
-- COL1: -1 COL2: -1 COL3: -1 COL4: -1

-- # The flags are "s", "m", "i", "x" and "q" (9.28, General Rules, 9.a).
-- # Without FLAG, there are no flags (Syntax Rules, 3.e).
VALUES ROW(OCCURRENCES_REGEX('A' FLAG 'i' IN 'banana'), OCCURRENCES_REGEX('.' FLAG 'q' IN 'a.b.'), OCCURRENCES_REGEX('a n' FLAG 'x' IN 'banana'), OCCURRENCES_REGEX('A' FLAG '' IN 'banana'));
-- COL1: 3 COL2: 2 COL3: 2 COL4: 0

VALUES ROW(OCCURRENCES_REGEX('^a' FLAG 'm' IN 'ab' || CHR(10) || 'ac'), OCCURRENCES_REGEX('^a' IN 'ab' || CHR(10) || 'ac'), OCCURRENCES_REGEX('b.a' IN 'b' || CHR(10) || 'a'), OCCURRENCES_REGEX('b.a' FLAG 's' IN 'b' || CHR(10) || 'a'));
-- COL1: 2 COL2: 1 COL3: 0 COL4: 1

-- # The start position is counted in characters, or in octets of the UTF-8
-- # with USING OCTETS. A start position that isn't the first octet of a
-- # character starts at the next character (General Rules, 18.b.iii). USING
-- # is Feature F846.
/* flags */
VALUES OCCURRENCES_REGEX('a' IN '😊a😊a' FROM 5 USING OCTETS);
-- #flags F641, F661, F842, F846
-- COL1: 2

VALUES ROW(OCCURRENCES_REGEX('a' IN '😊a😊a' FROM 2 USING OCTETS), OCCURRENCES_REGEX('a' IN '😊a😊a' FROM 6 USING OCTETS), OCCURRENCES_REGEX('a' IN '😊a😊a' FROM 10 USING OCTETS), OCCURRENCES_REGEX('a' IN '😊a😊a' FROM 11 USING OCTETS));
-- COL1: 2 COL2: 1 COL3: 1 COL4: -1

VALUES ROW(OCCURRENCES_REGEX('a' IN '😊a😊a' FROM 3 USING CHARACTERS), OCCURRENCES_REGEX('a' IN '😊a😊a' FROM 5 USING CHARACTERS), occurrences_regex('😊' flag 'q' in '😊a😊a' from 1 using octets));
-- COL1: 1 COL2: -1 COL3: 2

-- # The result is NULL if the pattern, the flag, the string or the start
-- # position is NULL (General Rules, 18.b.i). vsql also returns NULL for a
-- # NULL start position.
/* types */
VALUES ROW(OCCURRENCES_REGEX(CAST(NULL AS VARCHAR(10)) IN 'a'), OCCURRENCES_REGEX('a' FLAG CAST(NULL AS VARCHAR(10)) IN 'a'), OCCURRENCES_REGEX('a' IN CAST(NULL AS VARCHAR(10))), OCCURRENCES_REGEX('a' IN 'a' FROM CAST(NULL AS INTEGER)));
-- COL1: NULL (INTEGER) COL2: NULL (INTEGER) COL3: NULL (INTEGER) COL4: NULL (INTEGER)

-- # The pattern must be an XQuery regular expression (9.28, General Rules, 4),
-- # and the flag must be an XQuery option flag (9.28, General Rules, 5). If
-- # both aren't, the error is for the pattern.
VALUES OCCURRENCES_REGEX('(a' IN 'abc');
-- error 2201S: invalid XQuery regular expression: expected ")"

VALUES OCCURRENCES_REGEX('a' FLAG 'g' IN 'abc');
-- error 2201T: invalid XQuery option flag: invalid XQuery option flag "g"

VALUES OCCURRENCES_REGEX('a{2,1}' FLAG 'g' IN 'abc');
-- error 2201S: invalid XQuery regular expression: 2 is more than 1 in a quantifier

-- # The pattern is only checked when there's a result.
VALUES ROW(OCCURRENCES_REGEX('(a' IN CAST(NULL AS VARCHAR(10))), OCCURRENCES_REGEX('(a' FLAG 'g' IN 'abc' FROM 9));
-- COL1: NULL COL2: -1

-- # The pattern, the flag and the string are character strings, and the start
-- # position is an exact numeric with scale 0 (Syntax Rules, 3.a and 3.b).
VALUES OCCURRENCES_REGEX(1 IN 'abc');
-- error 42883: function does not exist: OCCURRENCES_REGEX(INTEGER IN CHARACTER(3))

VALUES OCCURRENCES_REGEX('a' FLAG X'00' IN 'abc');
-- error 42883: function does not exist: OCCURRENCES_REGEX(CHARACTER(1) FLAG BINARY(1) IN CHARACTER(3))

VALUES OCCURRENCES_REGEX('a' IN 'abc' FROM 1.5);
-- error 42601: syntax error: OCCURRENCES_REGEX start position must be an exact numeric with scale 0, got NUMERIC(2, 1)

-- # A CHARACTER LARGE OBJECT is a character string.
/* types */
CREATE TABLE t (s CLOB, p VARCHAR(10));
INSERT INTO t VALUES ('banana', 'an'), ('a😊a', '😊');
SELECT OCCURRENCES_REGEX('a' IN s), OCCURRENCES_REGEX('a' IN s FROM 2 USING OCTETS) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: 3 (INTEGER) COL2: 3 (INTEGER)
-- COL1: 2 (INTEGER) COL2: 1 (INTEGER)

-- # A pattern or a flag that isn't a literal (or a dynamic parameter) is
-- # Feature F847.
/* flags */
CREATE TABLE t (s VARCHAR(10), p VARCHAR(10));
INSERT INTO t VALUES ('banana', 'an'), ('banana', 'an');
SELECT OCCURRENCES_REGEX(p IN s) FROM t;
-- #flags
-- msg: CREATE TABLE 1
-- #flags F641
-- msg: INSERT 2
-- #flags F842, F847
-- COL1: 2
-- COL1: 2

CREATE TABLE t (s VARCHAR(10), p VARCHAR(10));
INSERT INTO t VALUES ('banana', '(n');
SELECT OCCURRENCES_REGEX(p IN s) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 2201S: invalid XQuery regular expression: expected ")"

/* flags */
CREATE TABLE t (s VARCHAR(10), f VARCHAR(10));
INSERT INTO t VALUES ('Banana', 'i'), ('Banana', '');
SELECT OCCURRENCES_REGEX('b' FLAG f IN s) FROM t;
-- #flags
-- msg: CREATE TABLE 1
-- #flags F641
-- msg: INSERT 2
-- #flags F842, F847
-- COL1: 1
-- COL1: 0

-- # A dynamic parameter is a CHARACTER VARYING, or a NUMERIC with scale 0 for
-- # the start position (20.7, General Rules, 5.a.xxxvi and 5.a.xxxvii). Thus,
-- # 1.5 is rounded to 2.
/* params 'a' 'i' 'BANANA' 3 */
VALUES OCCURRENCES_REGEX(? FLAG ? IN ? FROM ? USING CHARACTERS);
-- #params VALUES OCCURRENCES_REGEX('a' FLAG 'i' IN 'BANANA' FROM 3.0e0 USING CHARACTERS)
-- COL1: 2

/* params 1.5 */
VALUES OCCURRENCES_REGEX('a' IN 'banana' FROM ?);
-- #params VALUES OCCURRENCES_REGEX('a' IN 'banana' FROM 1.5e0)
-- COL1: 3

-- # EXPLAIN shows the function as it was written.
/* extensions V001-01 */
EXPLAIN VALUES ROW(OCCURRENCES_REGEX('a' IN 'banana'), OCCURRENCES_REGEX('a' FLAG 'i' IN 'banana' FROM 2 USING OCTETS));
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER, COL2 INTEGER) = ROW(OCCURRENCES_REGEX('a' IN 'banana'), OCCURRENCES_REGEX('a' FLAG 'i' IN 'banana' FROM 2 USING OCTETS))
