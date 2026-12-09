-- # TRANSLATE_REGEX replaces the matches of an XQuery regular expression
-- # (General Rules, 9). Without OCCURRENCE, it replaces each match (Syntax
-- # Rules, 12.c). Without WITH, the replacement is '' (Syntax Rules, 12.d).
/* types */
VALUES TRANSLATE_REGEX('[0-9]+' IN 'abc 123 45' WITH '#');
-- COL1: abc # # (CHARACTER VARYING)

/* flags */
VALUES TRANSLATE_REGEX('an' IN 'banana' WITH 'AN');
-- #flags F641, F661, F845
-- COL1: bANANa

VALUES ROW(TRANSLATE_REGEX('a' IN 'banana'), TRANSLATE_REGEX('x' IN 'banana' WITH 'y'), TRANSLATE_REGEX('a.*?a' IN 'banana' WITH '-'), TRANSLATE_REGEX('.+' IN 'banana') || '|');
-- COL1: bnn COL2: banana COL3: b-na COL4: |

-- # Without WITH, or with WITH '', the result is a CHARACTER VARYING with the
-- # maximum length of the string. Otherwise, the result can be longer than the
-- # string, so it has no maximum length (Syntax Rules, 12.f).
/* types */
VALUES ROW(TRANSLATE_REGEX('a' IN 'banana'), TRANSLATE_REGEX('a' IN 'banana' WITH ''), TRANSLATE_REGEX('a' IN 'banana' WITH 'aaa'), TRANSLATE_REGEX('a' IN 'banana' WITH '' || ''));
-- COL1: bnn (CHARACTER VARYING(6)) COL2: bnn (CHARACTER VARYING(6)) COL3: baaanaaanaaa (CHARACTER VARYING) COL4: bnn (CHARACTER VARYING)

-- # OCCURRENCE replaces only the match with that number, counting from 1. If
-- # there's no such match, the result is the string (General Rules,
-- # 9.b.iv.2.A.II). OCCURRENCE ALL replaces each match (General Rules,
-- # 9.b.iv.2.B).
VALUES ROW(TRANSLATE_REGEX('a' IN 'banana' WITH 'A' OCCURRENCE 2), TRANSLATE_REGEX('a' IN 'banana' WITH 'A' OCCURRENCE 4), TRANSLATE_REGEX('a' IN 'banana' WITH 'A' OCCURRENCE 0), TRANSLATE_REGEX('a' IN 'banana' WITH 'A' OCCURRENCE ALL));
-- COL1: banAna COL2: banana COL3: banana COL4: bAnAnA

-- # "$N" in the replacement is the capture group N, and "$0" is the whole
-- # match. A group that isn't in the match is ''. "\$" is "$" and "\\" is "\".
VALUES ROW(TRANSLATE_REGEX('(\w+)@(\w+)' IN 'bob@example' WITH '$2 at $1'), TRANSLATE_REGEX('[0-9]+' IN 'a1b22' WITH '<$0>'), TRANSLATE_REGEX('(a)|(b)' IN 'ab' WITH '[$1$2]'), TRANSLATE_REGEX('a' IN 'banana' WITH '\$\\'));
-- COL1: example at bob COL2: a<1>b<22> COL3: [a][b] COL4: b$\n$\n$\

-- # vsql adds a digit after "$" only if the number isn't more than the number of
-- # groups. Otherwise, the digit is text. A group that isn't in the pattern is
-- # '', as fn:replace() does.
VALUES ROW(TRANSLATE_REGEX('(a)' IN 'a' WITH '$10'), TRANSLATE_REGEX('(a)(b)(c)(d)(e)(f)(g)(h)(i)(j)' IN 'abcdefghij' WITH '$10$11'), TRANSLATE_REGEX('(a)' IN 'a' WITH '[$2]'));
-- COL1: a0 COL2: ja1 COL3: []

-- # With the "q" flag, the replacement is text.
VALUES ROW(TRANSLATE_REGEX('a.' FLAG 'q' IN 'xa.y' WITH '$1\'), TRANSLATE_REGEX('B' FLAG 'i' IN 'abc' WITH '-'));
-- COL1: x$1\y COL2: a-c

-- # The replacement must be an XQuery replacement string (9.29, General Rules,
-- # 5). vsql checks it only if there's a match to replace.
VALUES TRANSLATE_REGEX('a' IN 'abc' WITH '\n');
-- error 2201V: invalid XQuery replacement string: "\" must be before "\" or "$"

VALUES TRANSLATE_REGEX('a' IN 'abc' WITH 'x\');
-- error 2201V: invalid XQuery replacement string: "\" must be before "\" or "$"

VALUES TRANSLATE_REGEX('a' IN 'abc' WITH '$x');
-- error 2201V: invalid XQuery replacement string: "$" must be before a digit

VALUES TRANSLATE_REGEX('a' IN 'abc' WITH 'x$');
-- error 2201V: invalid XQuery replacement string: "$" must be before a digit

VALUES TRANSLATE_REGEX('z' IN 'abc' WITH '$');
-- COL1: abc

-- # A match can't be empty (9.29, General Rules, 3). fn:replace() also doesn't
-- # let a pattern match an empty string, even if the match isn't empty.
VALUES TRANSLATE_REGEX('x*' IN 'abc' WITH '-');
-- error 2201U: attempt to replace a zero-length string

VALUES TRANSLATE_REGEX('a*' IN 'aab' WITH '-' OCCURRENCE 1);
-- error 2201U: attempt to replace a zero-length string

VALUES TRANSLATE_REGEX('x*' IN 'abc' WITH '-' OCCURRENCE 5);
-- COL1: abc

-- # The match can start at or after the start position (FROM), which is 1
-- # without FROM (Syntax Rules, 12.a). The characters before it don't change.
-- # A start position that isn't in the string is NULL (General Rules, 9.b.ii).
VALUES ROW(TRANSLATE_REGEX('a' IN 'banana' WITH '-' FROM 3), TRANSLATE_REGEX('a' IN 'banana' WITH '-' FROM 3 OCCURRENCE 2), TRANSLATE_REGEX('a' IN 'banana' FROM 7), TRANSLATE_REGEX('a' IN 'banana' FROM 0));
-- COL1: ban-n- COL2: banan- COL3: NULL COL4: NULL

-- # USING OCTETS counts the start position in octets of the UTF-8, and USING is
-- # Feature F846.
/* flags */
VALUES TRANSLATE_REGEX('a' IN '😊a😊a😊' WITH '-' FROM 6 USING OCTETS);
-- #flags F641, F661, F845, F846
-- COL1: 😊a😊-😊

-- # The result is NULL if the pattern, the flag, the string, the replacement,
-- # the start position or the occurrence is NULL (General Rules, 9.b.i and
-- # 9.b.iv.2.A.I).
VALUES ROW(TRANSLATE_REGEX(CAST(NULL AS VARCHAR(10)) IN 'a'), TRANSLATE_REGEX('a' IN 'a' WITH CAST(NULL AS VARCHAR(10))), TRANSLATE_REGEX('a' IN 'a' OCCURRENCE CAST(NULL AS INTEGER)), TRANSLATE_REGEX('a' FLAG CAST(NULL AS VARCHAR(10)) IN 'a'));
-- COL1: NULL COL2: NULL COL3: NULL COL4: NULL

-- # The pattern must be an XQuery regular expression, and the flag must be an
-- # XQuery option flag. The replacement must be a string, and the occurrence
-- # must be an exact numeric with scale 0.
VALUES TRANSLATE_REGEX('[a' IN 'abc');
-- error 2201S: invalid XQuery regular expression: expected "]"

VALUES TRANSLATE_REGEX('a' FLAG 'z' IN 'abc');
-- error 2201T: invalid XQuery option flag: invalid XQuery option flag "z"

VALUES TRANSLATE_REGEX('a' IN 'abc' OCCURRENCE 1.5);
-- error 42601: syntax error: TRANSLATE_REGEX regex occurrence must be an exact numeric with scale 0, got NUMERIC(2, 1)

VALUES TRANSLATE_REGEX('a' IN 'abc' WITH 1);
-- error 42883: function does not exist: TRANSLATE_REGEX(CHARACTER(1) IN CHARACTER(3) WITH INTEGER)

-- # A CHARACTER LARGE OBJECT is a CHARACTER LARGE OBJECT (Syntax Rules, 12.f).
/* types */
CREATE TABLE t (s CLOB(100), p VARCHAR(10));
INSERT INTO t VALUES ('abc 123', '[a-z]+');
SELECT TRANSLATE_REGEX('[0-9]+' IN s), TRANSLATE_REGEX(p IN s WITH 'x'), TRANSLATE_REGEX(p IN p WITH 'x') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: abc  (CHARACTER LARGE OBJECT(100)) COL2: x 123 (CHARACTER LARGE OBJECT) COL3: [x-x]+ (CHARACTER VARYING)

-- # A pattern, a flag or a replacement that isn't a literal (or a dynamic
-- # parameter) is Feature F847.
/* flags */
CREATE TABLE t (s VARCHAR(10), r VARCHAR(10));
INSERT INTO t VALUES ('banana', '-');
SELECT TRANSLATE_REGEX('n' IN s WITH r) FROM t;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: INSERT 1
-- #flags F845, F847
-- COL1: ba-a-a

-- # A dynamic parameter is a CHARACTER VARYING, or a NUMERIC for the
-- # occurrence (20.7, General Rules, 5.a.xxxvi and 5.a.xxxvii).
/* types */
/* params 'n(.)' 'banana' '<$1>' 2 */
VALUES TRANSLATE_REGEX(? IN ? WITH ? OCCURRENCE ?);
-- #params VALUES TRANSLATE_REGEX('n(.)' IN 'banana' WITH '<$1>' OCCURRENCE 2.0e0)
-- COL1: bana<a> (CHARACTER VARYING)

-- # EXPLAIN shows the function as it was written.
/* extensions V001-01 */
EXPLAIN VALUES ROW(TRANSLATE_REGEX('a' IN 'banana'), TRANSLATE_REGEX('(a)' FLAG 'i' IN 'banana' WITH '$1' FROM 2 USING CHARACTERS OCCURRENCE ALL));
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER VARYING(6), COL2 CHARACTER VARYING) = ROW(TRANSLATE_REGEX('a' IN 'banana'), TRANSLATE_REGEX('(a)' FLAG 'i' IN 'banana' WITH '$1' FROM 2 USING CHARACTERS OCCURRENCE ALL))
