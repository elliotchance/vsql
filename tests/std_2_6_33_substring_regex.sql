-- # SUBSTRING_REGEX is the characters of a match of an XQuery regular
-- # expression, or NULL when there's no match (General Rules, 4.b.vi). The
-- # result is a CHARACTER VARYING with the maximum length of the string (Syntax
-- # Rules, 8.f).
/* types */
VALUES SUBSTRING_REGEX('[0-9]+' IN 'abc 123 45');
-- COL1: 123 (CHARACTER VARYING(10))

/* flags */
VALUES SUBSTRING_REGEX('an' IN 'banana');
-- #flags F641, F661, F844
-- COL1: an

VALUES ROW(SUBSTRING_REGEX('n.' IN 'banana'), SUBSTRING_REGEX('a.*a' IN 'banana'), SUBSTRING_REGEX('a.*?a' IN 'banana'), SUBSTRING_REGEX('a|an|ana' IN 'banana'));
-- COL1: na COL2: anana COL3: ana COL4: a

/* types */
VALUES ROW(SUBSTRING_REGEX('x' IN 'banana'), SUBSTRING_REGEX('x*' IN 'banana') || '|');
-- COL1: NULL (CHARACTER VARYING(6)) COL2: | (CHARACTER VARYING(7))

-- # OCCURRENCE is the number of the match, counting from 1 (Syntax Rules,
-- # 8.c). The matches don't overlap, like OCCURRENCES_REGEX. An occurrence
-- # less than 1 is NULL (General Rules, 4.b.ii).
VALUES ROW(SUBSTRING_REGEX('[0-9]+' IN 'abc 123 45' OCCURRENCE 2), SUBSTRING_REGEX('[0-9]+' IN 'abc 123 45' OCCURRENCE 3), SUBSTRING_REGEX('[0-9]+' IN 'abc 123 45' OCCURRENCE 0), SUBSTRING_REGEX('[0-9]+' IN 'abc 123 45' OCCURRENCE -1));
-- COL1: 45 COL2: NULL COL3: NULL COL4: NULL

-- # GROUP is the number of a capture group, and 0 is the whole match (Syntax
-- # Rules, 8.d). A group that's less than 0 or more than the number of groups
-- # is NULL (General Rules, 4.b.iii), and so is a group that isn't in the match
-- # (General Rules, 4.b.vi.1.A).
VALUES ROW(SUBSTRING_REGEX('(\w+)@(\w+)' IN 'mail bob@example' GROUP 2), SUBSTRING_REGEX('(\w+)@(\w+)' IN 'mail bob@example' GROUP 1), SUBSTRING_REGEX('(\w+)@(\w+)' IN 'mail bob@example' GROUP 0), SUBSTRING_REGEX('(\w+)@(\w+)' IN 'mail bob@example' GROUP 3), SUBSTRING_REGEX('(a)' IN 'a' GROUP -1));
-- COL1: example COL2: bob COL3: bob@example COL4: NULL COL5: NULL

VALUES ROW(SUBSTRING_REGEX('(a)|(b)' IN 'b' GROUP 1), SUBSTRING_REGEX('(a)|(b)' IN 'b' GROUP 2), SUBSTRING_REGEX('a(x*)b' IN 'ab' GROUP 1) || '|', SUBSTRING_REGEX('(\d)(\d)' IN 'a12b34' OCCURRENCE 2 GROUP 2));
-- COL1: NULL COL2: b COL3: | COL4: 4

-- # The match can start at or after the start position (FROM), which is 1
-- # without FROM (Syntax Rules, 8.a). A start position that isn't in the
-- # string is NULL (General Rules, 4.b.iv).
VALUES ROW(SUBSTRING_REGEX('a.' IN 'banana' FROM 3), SUBSTRING_REGEX('a.' IN 'banana' FROM 7), SUBSTRING_REGEX('a.' IN 'banana' FROM 0), SUBSTRING_REGEX('x*' IN ''));
-- COL1: an COL2: NULL COL3: NULL COL4: NULL

-- # The flags are the same as OCCURRENCES_REGEX.
VALUES ROW(SUBSTRING_REGEX('B.N' FLAG 'i' IN 'banana'), SUBSTRING_REGEX('a.' FLAG 'q' IN 'xa.y'), SUBSTRING_REGEX('^b.' FLAG 'm' IN 'ab' || CHR(10) || 'bc'));
-- COL1: ban COL2: a. COL3: bc

-- # USING OCTETS counts the start position in octets of the UTF-8, and USING is
-- # Feature F846. The result is the same characters.
/* flags */
VALUES SUBSTRING_REGEX('a.' IN '😊a😊a😊' FROM 6 USING OCTETS);
-- #flags F641, F661, F844, F846
-- COL1: a😊

VALUES ROW(SUBSTRING_REGEX('a.' IN '😊a😊a😊' FROM 2 USING OCTETS), SUBSTRING_REGEX('a.' IN '😊a😊a😊' FROM 3 USING CHARACTERS), SUBSTRING_REGEX('a' IN '😊' FROM 5 USING OCTETS));
-- COL1: a😊 COL2: a😊 COL3: NULL

-- # The result is NULL if the pattern, the flag, the string, the start
-- # position, the occurrence or the group is NULL (General Rules, 4.b.i).
VALUES ROW(SUBSTRING_REGEX(CAST(NULL AS VARCHAR(10)) IN 'a'), SUBSTRING_REGEX('a' IN 'a' OCCURRENCE CAST(NULL AS INTEGER)), SUBSTRING_REGEX('a' IN 'a' GROUP CAST(NULL AS INTEGER)), SUBSTRING_REGEX('a' FLAG CAST(NULL AS VARCHAR(10)) IN 'a'));
-- COL1: NULL COL2: NULL COL3: NULL COL4: NULL

-- # The pattern must be an XQuery regular expression, and the flag must be an
-- # XQuery option flag. The occurrence and the group are exact numerics with
-- # scale 0 (Syntax Rules, 7).
VALUES SUBSTRING_REGEX('[a' IN 'abc');
-- error 2201S: invalid XQuery regular expression: expected "]"

VALUES SUBSTRING_REGEX('a' FLAG 'z' IN 'abc');
-- error 2201T: invalid XQuery option flag: invalid XQuery option flag "z"

VALUES SUBSTRING_REGEX('a' IN 'abc' GROUP 1.5);
-- error 42601: syntax error: SUBSTRING_REGEX regex capture group must be an exact numeric with scale 0, got NUMERIC(2, 1)

VALUES SUBSTRING_REGEX('a' IN 123);
-- error 42883: function does not exist: SUBSTRING_REGEX(CHARACTER(1) IN INTEGER)

-- # A CHARACTER LARGE OBJECT is a CHARACTER LARGE OBJECT (Syntax Rules, 8.f.i.2).
/* types */
CREATE TABLE t (s CLOB(100), p VARCHAR(10));
INSERT INTO t VALUES ('abc 123', '[a-z]+');
SELECT SUBSTRING_REGEX('[0-9]+' IN s), SUBSTRING_REGEX(p IN s) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: 123 (CHARACTER LARGE OBJECT(100)) COL2: abc (CHARACTER LARGE OBJECT(100))

-- # A pattern or a flag that isn't a literal (or a dynamic parameter) is
-- # Feature F847.
/* flags */
CREATE TABLE t (s VARCHAR(10), p VARCHAR(10));
INSERT INTO t VALUES ('banana', 'n.');
SELECT SUBSTRING_REGEX(p IN s) FROM t;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: INSERT 1
-- #flags F844, F847
-- COL1: na

-- # A dynamic parameter is a CHARACTER VARYING, or a NUMERIC for the
-- # occurrence and the group (20.7, General Rules, 5.a.xxxvi and 5.a.xxxvii).
/* types */
/* params 'n(.)' 'banana' 2 1 */
VALUES SUBSTRING_REGEX(? IN ? OCCURRENCE ? GROUP ?);
-- #params VALUES SUBSTRING_REGEX('n(.)' IN 'banana' OCCURRENCE 2.0e0 GROUP 1.0e0)
-- COL1: a (CHARACTER VARYING)

-- # EXPLAIN shows the function as it was written.
/* extensions V001-01 */
EXPLAIN VALUES ROW(SUBSTRING_REGEX('a' IN 'banana'), SUBSTRING_REGEX('(a)' FLAG 'i' IN 'banana' FROM 2 USING CHARACTERS OCCURRENCE 2 GROUP 1));
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER VARYING(6), COL2 CHARACTER VARYING(6)) = ROW(SUBSTRING_REGEX('a' IN 'banana'), SUBSTRING_REGEX('(a)' FLAG 'i' IN 'banana' FROM 2 USING CHARACTERS OCCURRENCE 2 GROUP 1))
