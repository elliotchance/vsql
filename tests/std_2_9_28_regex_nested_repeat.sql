-- # A quantifier on a group that has a quantifier (such as "(a*)*") keeps
-- # the time linear in the length of the string (#2418). The long strings
-- # check the time, and the short strings check the result.
VALUES REPEAT('a', 50000) LIKE_REGEX '^(a*)*b$';
VALUES REPEAT('a', 50000) LIKE_REGEX '^(a*)*$';
VALUES REPEAT('a', 50000) LIKE_REGEX '^(a*)+$';
VALUES REPEAT('a', 50000) LIKE_REGEX '^(a*?)*$';
VALUES REPEAT('a', 50000) LIKE_REGEX '^(a|aa)*$';
VALUES REPEAT('a', 50000) LIKE_REGEX '^(a*b*)*c$';
VALUES 'aabba' LIKE_REGEX '^(a*b*)*$';
VALUES 'aaa' LIKE_REGEX '^(aa)*$';
VALUES 'aaaa' LIKE_REGEX '^(aa)*$';
VALUES 'aaa' LIKE_REGEX '^(a{1,2}){2}$';
VALUES 'aaaaa' LIKE_REGEX '^(a{1,2}){2}$';
VALUES 'aa' LIKE_REGEX '^(a?){3}$';
VALUES 'aaaa' LIKE_REGEX '^(a?){3}$';
VALUES 'aaaa' LIKE_REGEX '^(a?){2,3}$';
VALUES 'aaaaaaa' LIKE_REGEX '^((a{2}){1,2}){1,2}$';
VALUES 'aaaaaaaa' LIKE_REGEX '^((a{2}){1,2}){1,2}$';
VALUES 'xaby' LIKE_REGEX '(ab|a)(b|y)';
-- COL1: FALSE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: FALSE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: TRUE

-- # SIMILAR TO has the same rule. A character that matches a space can
-- # stay at the end of the string, which has the trailing spaces.
VALUES REPEAT('a', 50000) SIMILAR TO '(a*)*b';
VALUES REPEAT('a', 50000) SIMILAR TO '(a*)*';
VALUES REPEAT('a', 50000) SIMILAR TO '(a*)+';
VALUES REPEAT('a', 50000) SIMILAR TO '(a|aa)*';
VALUES REPEAT('a', 50000) SIMILAR TO '(a%)*';
VALUES REPEAT('a', 50000) SIMILAR TO '(a*b*)*c';
VALUES 'aabba' SIMILAR TO '(a*b*)*';
VALUES 'aaa' SIMILAR TO '(aa)*';
VALUES 'aaaa' SIMILAR TO '(aa)*';
VALUES 'aaa' SIMILAR TO '(a{1,2}){2}';
VALUES 'aaaaa' SIMILAR TO '(a{1,2}){2}';
VALUES 'aa' SIMILAR TO '(a?){3}';
VALUES 'aaaa' SIMILAR TO '(a?){2,3}';
VALUES 'aaaaaaa' SIMILAR TO '((a{2}){1,2}){1,2}';
VALUES 'aaaaaaaa' SIMILAR TO '((a{2}){1,2}){1,2}';
VALUES 'ab' SIMILAR TO '(a|ab)( |b)';
VALUES 'ab' SIMILAR TO '(ab|a)( |b)';
VALUES 'ab' SIMILAR TO '(ab|a)( |b)c';
VALUES 'abc' SIMILAR TO '(ab|a)%c';
VALUES 'aa  ' SIMILAR TO '(a* )*';
VALUES 'a a a' SIMILAR TO '(a* *)*';
VALUES 'a a b' SIMILAR TO '(a* *)*';
-- COL1: FALSE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: FALSE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: TRUE
-- COL1: FALSE

-- # The regex functions first find where the next match starts, with all
-- # of the positions together. A back-reference uses each position alone.
VALUES OCCURRENCES_REGEX('(a*)*b' IN REPEAT('a', 50000));
VALUES OCCURRENCES_REGEX('b' IN 'aaaaaaaaaaab');
VALUES OCCURRENCES_REGEX('x*' IN 'ab');
VALUES OCCURRENCES_REGEX('(a|ab)(c|bcd)(d*)' IN 'xabcdabcabcd');
VALUES POSITION_REGEX('(a*)*b' IN 'xxxxxaaab');
VALUES POSITION_REGEX('b' IN 'aaaaaaaaaaab');
VALUES POSITION_REGEX('b' IN 'aaaaaaaaaaaa');
VALUES SUBSTRING_REGEX('(a|ab)(c|bcd)(d*)' IN 'xxxxabcd');
VALUES SUBSTRING_REGEX('(a|ab)(c|bcd)(d*)' IN 'xxxxabcd' GROUP 2);
VALUES SUBSTRING_REGEX('(a*?)*b' IN 'xxaab' GROUP 1);
VALUES TRANSLATE_REGEX('(a*)*b' IN 'xabyaab' WITH '-');
VALUES TRANSLATE_REGEX('(.)\1' IN 'xaabbyz' WITH '-');
-- COL1: 0
-- COL1: 1
-- COL1: 3
-- COL1: 3
-- COL1: 6
-- COL1: 12
-- COL1: 0
-- COL1: abcd
-- COL1: bcd
-- COL1: a
-- COL1: x-y-
-- COL1: x--yz
