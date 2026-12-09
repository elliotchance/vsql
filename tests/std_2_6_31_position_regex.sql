-- # POSITION_REGEX is the position of a match of an XQuery regular expression,
-- # counting from 1, or 0 when there's no match (General Rules, 19.b.vi). The
-- # result is an INTEGER (Syntax Rules, 1).
/* types */
VALUES POSITION_REGEX('a' IN 'banana');
-- COL1: 2 (INTEGER)

/* flags */
VALUES POSITION_REGEX('an' IN 'banana');
-- #flags F641, F661, F843
-- COL1: 2

VALUES ROW(POSITION_REGEX('n.' IN 'banana'), POSITION_REGEX('x' IN 'banana'), POSITION_REGEX('[0-9]+' IN 'abc 123'), POSITION_REGEX('a+?' IN 'baaa'));
-- COL1: 3 COL2: 0 COL3: 5 COL4: 2

VALUES ROW(POSITION_REGEX('[0-9]+' IN 'abc 123 45'), POSITION_REGEX(AFTER '[0-9]+' IN 'abc 123 45' OCCURRENCE 2), POSITION_REGEX('(\w+)@(\w+)' IN 'mail bob@example' GROUP 2), POSITION_REGEX(START 'c(.)(..)' FLAG 'i' IN 'ABCDEF' FROM 1 OCCURRENCE 1 GROUP 2), POSITION_REGEX('dog' IN 'dog cat dog' FROM 1 OCCURRENCE 2));
-- COL1: 5 COL2: 11 COL3: 10 COL4: 5 COL5: 9

-- # OCCURRENCE is the number of the match, counting from 1 (Syntax Rules,
-- # 4.f). The matches don't overlap, like OCCURRENCES_REGEX. There's no match
-- # with an occurrence less than 1 (General Rules, 19.b.ii).
VALUES ROW(POSITION_REGEX('a' IN 'banana' OCCURRENCE 2), POSITION_REGEX('a' IN 'banana' OCCURRENCE 3), POSITION_REGEX('a' IN 'banana' OCCURRENCE 4), POSITION_REGEX('a' IN 'banana' OCCURRENCE 0), POSITION_REGEX('a' IN 'banana' OCCURRENCE -1));
-- COL1: 4 COL2: 6 COL3: 0 COL4: 0 COL5: 0

VALUES ROW(POSITION_REGEX('ana' IN 'banana' OCCURRENCE 2), POSITION_REGEX('x*' IN 'abc' OCCURRENCE 4), POSITION_REGEX('x*' IN 'abc' OCCURRENCE 5));
-- COL1: 0 COL2: 4 COL3: 0

-- # START is the position of the first character of the match (the default,
-- # Syntax Rules, 4.b), and AFTER is the position after its last character
-- # (General Rules, 19.b.vi.1.B and 19.b.vi.1.C).
VALUES ROW(POSITION_REGEX(START 'an' IN 'banana'), POSITION_REGEX(AFTER 'an' IN 'banana'), POSITION_REGEX(AFTER 'a' IN 'banana' OCCURRENCE 3), POSITION_REGEX(AFTER 'x*' IN 'abc'));
-- COL1: 2 COL2: 4 COL3: 7 COL4: 1

-- # GROUP is the number of a capture group, in the order of their "(" (9.28,
-- # General Rules, 8 and 10). 0 is the whole match (Syntax Rules, 4.g). A group
-- # that's less than 0 or more than the number of groups is 0 (General Rules,
-- # 19.b.iii), and so is a group that isn't in the match (General Rules,
-- # 19.b.vi.1.A).
VALUES ROW(POSITION_REGEX('(a)(n)' IN 'banana' GROUP 2), POSITION_REGEX('(a)(n)' IN 'banana' GROUP 0), POSITION_REGEX('(a)(n)' IN 'banana' GROUP 3), POSITION_REGEX('(a)(n)' IN 'banana' GROUP -1));
-- COL1: 3 COL2: 2 COL3: 0 COL4: 0

VALUES ROW(POSITION_REGEX('(a)|(b)' IN 'b' GROUP 1), POSITION_REGEX('(a)|(b)' IN 'b' GROUP 2), POSITION_REGEX(AFTER '(a)|(b)' IN 'b' GROUP 1), POSITION_REGEX('(?:a)(b)' IN 'ab' GROUP 1));
-- COL1: 0 COL2: 1 COL3: 0 COL4: 2

VALUES ROW(POSITION_REGEX(AFTER '(a)(n+)' IN 'bannna' GROUP 2), POSITION_REGEX('(a)(n)' IN 'banana' OCCURRENCE 2 GROUP 1), POSITION_REGEX('((a)(n))' IN 'banana' GROUP 3), POSITION_REGEX('(.)\1' IN 'abccd' GROUP 1));
-- COL1: 6 COL2: 4 COL3: 3 COL4: 3

-- # A group in a quantifier is its last match. An empty group has a position.
VALUES ROW(POSITION_REGEX('(?:(a)|b)+' IN 'ab' GROUP 1), POSITION_REGEX('(?:(a)|(b))+' IN 'ab' GROUP 2), POSITION_REGEX('a(x*)b' IN 'ab' GROUP 1), POSITION_REGEX(AFTER 'a(x*)b' IN 'ab' GROUP 1));
-- COL1: 1 COL2: 2 COL3: 2 COL4: 2

-- # The match can start at or after the start position (FROM), which is 1
-- # without FROM (Syntax Rules, 4.d). A start position that isn't in the
-- # string is 0 (General Rules, 19.b.iv).
VALUES ROW(POSITION_REGEX('a' IN 'banana' FROM 3), POSITION_REGEX('a' IN 'banana' FROM 3 OCCURRENCE 2), POSITION_REGEX('a' IN 'banana' FROM 7), POSITION_REGEX('a' IN 'banana' FROM 0), POSITION_REGEX('x*' IN ''));
-- COL1: 4 COL2: 6 COL3: 0 COL4: 0 COL5: 0

-- # The flags are the same as OCCURRENCES_REGEX.
VALUES ROW(POSITION_REGEX('N' FLAG 'i' IN 'banana'), POSITION_REGEX('.' FLAG 'q' IN 'a.b'), POSITION_REGEX('^b' FLAG 'm' IN 'ab' || CHR(10) || 'b'));
-- COL1: 3 COL2: 2 COL3: 4

-- # The positions are counted in characters, or in octets of the UTF-8 with
-- # USING OCTETS (General Rules, 19.b.vi). USING is Feature F846.
/* flags */
VALUES POSITION_REGEX('a' IN '😊a😊a' USING OCTETS);
-- #flags F641, F661, F843, F846
-- COL1: 5

VALUES ROW(POSITION_REGEX('a' IN '😊a😊a' USING OCTETS OCCURRENCE 2), POSITION_REGEX(AFTER 'a' IN '😊a😊a' USING OCTETS OCCURRENCE 2), POSITION_REGEX(AFTER '(😊)a' IN 'x😊a' USING OCTETS GROUP 1), POSITION_REGEX('a' IN '😊a😊a' FROM 6 USING OCTETS), POSITION_REGEX('a' IN '😊a😊a' USING CHARACTERS OCCURRENCE 2));
-- COL1: 10 COL2: 11 COL3: 6 COL4: 10 COL5: 4

-- # The result is NULL if the pattern, the flag, the string, the start
-- # position, the occurrence or the group is NULL (General Rules, 19.b.i).
/* types */
VALUES ROW(POSITION_REGEX(CAST(NULL AS VARCHAR(10)) IN 'a'), POSITION_REGEX('a' IN 'a' OCCURRENCE CAST(NULL AS INTEGER)), POSITION_REGEX('a' IN 'a' GROUP CAST(NULL AS INTEGER)), POSITION_REGEX('a' IN CAST(NULL AS VARCHAR(10)) OCCURRENCE 0));
-- COL1: NULL (INTEGER) COL2: NULL (INTEGER) COL3: NULL (INTEGER) COL4: NULL (INTEGER)

-- # The pattern must be an XQuery regular expression, and the flag must be an
-- # XQuery option flag.
VALUES POSITION_REGEX('a)' IN 'abc');
-- error 2201S: invalid XQuery regular expression: unexpected ")"

VALUES POSITION_REGEX('a' FLAG 'mg' IN 'abc');
-- error 2201T: invalid XQuery option flag: invalid XQuery option flag "g"

-- # The occurrence and the group are exact numerics with scale 0 (Syntax
-- # Rules, 4.c).
VALUES POSITION_REGEX('a' IN 'abc' OCCURRENCE 1.5);
-- error 42601: syntax error: POSITION_REGEX regex occurrence must be an exact numeric with scale 0, got NUMERIC(2, 1)

VALUES POSITION_REGEX('a' IN 'abc' GROUP 'a');
-- error 42601: syntax error: POSITION_REGEX regex capture group must be an exact numeric with scale 0, got CHARACTER(1)

VALUES POSITION_REGEX(1 FLAG 'i' IN 'abc');
-- error 42883: function does not exist: POSITION_REGEX(INTEGER FLAG CHARACTER(1) IN CHARACTER(3))

-- # AFTER (a <non-reserved word>) before IN or FLAG is the pattern, such as a
-- # column. OCCURRENCE is also a <non-reserved word>.
CREATE TABLE t (after VARCHAR(10), occurrence INTEGER);
INSERT INTO t VALUES ('n', 2);
SELECT POSITION_REGEX(after IN 'banana'), POSITION_REGEX(after FLAG 'i' IN 'BANANA' OCCURRENCE occurrence), POSITION_REGEX(AFTER after IN 'banana'), occurrence FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: 3 COL2: 5 COL3: 4 OCCURRENCE: 2

-- # A dynamic parameter is a NUMERIC with scale 0 for the occurrence and the
-- # group (20.7, General Rules, 5.a.xxxvii).
/* params 2 1 */
VALUES POSITION_REGEX('(a)' IN 'banana' OCCURRENCE ? GROUP ?);
-- #params VALUES POSITION_REGEX('(a)' IN 'banana' OCCURRENCE 2.0e0 GROUP 1.0e0)
-- COL1: 4

-- # EXPLAIN shows the function as it was written.
/* extensions V001-01 */
EXPLAIN VALUES ROW(POSITION_REGEX('a' IN 'banana'), POSITION_REGEX(AFTER '(a)' FLAG 'i' IN 'banana' FROM 2 USING OCTETS OCCURRENCE 2 GROUP 1));
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER, COL2 INTEGER) = ROW(POSITION_REGEX('a' IN 'banana'), POSITION_REGEX(AFTER '(a)' FLAG 'i' IN 'banana' FROM 2 USING OCTETS OCCURRENCE 2 GROUP 1))
