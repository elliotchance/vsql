-- # A quantifier on one character (such as "[^/]*") uses the end of the run of
-- # characters that match, and does not keep each position (#2547). These
-- # check that it finds the same matches, in the same sequence.
VALUES TRANSLATE_REGEX('/[^/]*$' IN '/music/mixes/a.mp3' WITH '');
VALUES TRANSLATE_REGEX('/[^/]*' IN '/music/mixes/a.mp3' WITH '-');
VALUES SUBSTRING_REGEX('a.*b' IN 'xaabbabc');
VALUES SUBSTRING_REGEX('a.*?b' IN 'xaabbabc');
VALUES SUBSTRING_REGEX('a{2,3}' IN 'abaaaaa');
VALUES SUBSTRING_REGEX('a{2,3}?' IN 'abaaaaa');
VALUES SUBSTRING_REGEX('a{3,}' IN 'aabaaaaa');
VALUES SUBSTRING_REGEX('.*' IN 'ab' || U&'\000A' || 'cd');
VALUES CHAR_LENGTH(SUBSTRING_REGEX('.*' FLAG 's' IN 'ab' || U&'\000A' || 'cd'));
-- COL1: /music/mixes
-- COL1: ---
-- COL1: aabbab
-- COL1: aab
-- COL1: aaa
-- COL1: aa
-- COL1: aaaaa
-- COL1: ab
-- COL1: 5

-- # More than one position is before the second quantifier. With a maximum,
-- # each position can have a different number of matches after it.
VALUES SUBSTRING_REGEX('(a*)(a*)b' IN 'xaaab' GROUP 1);
VALUES SUBSTRING_REGEX('(a*)(a*)b' IN 'xaaab' GROUP 2);
VALUES SUBSTRING_REGEX('(a*?)(a*)b' IN 'xaaab' GROUP 1);
VALUES SUBSTRING_REGEX('(a*?)(a*)b' IN 'xaaab' GROUP 2);
VALUES SUBSTRING_REGEX('(a|ab)(.{2,})c' IN 'abbcabc' GROUP 2);
VALUES SUBSTRING_REGEX('(a*)(a{1,2})b' IN 'xaaab' GROUP 1);
VALUES SUBSTRING_REGEX('(a*)(a{1,2}?)b' IN 'xaaab' GROUP 2);
VALUES SUBSTRING_REGEX('(a*)a*\1b' IN 'xaaaab' GROUP 1);
VALUES 'aaabaa' LIKE_REGEX '^a*b?a{2,}$';
VALUES 'aaaba' LIKE_REGEX '^a*b?a{2,}$';
VALUES 'aaaaa' LIKE_REGEX '^a{1,2}a{1,2}$';
-- COL1: aaa
-- COL1:
-- COL1:
-- COL1: aaa
-- COL1: bbcab
-- COL1: aa
-- COL1: a
-- COL1: aa
-- COL1: TRUE
-- COL1: FALSE
-- COL1: FALSE

-- # The time is linear in the length of a run, also with many positions.
VALUES OCCURRENCES_REGEX('a*a*a*b' IN REPEAT('a', 50000));
VALUES CHAR_LENGTH(SUBSTRING_REGEX('a*a*a*' IN REPEAT('a', 50000)));
VALUES CHAR_LENGTH(TRANSLATE_REGEX('a[^b]*$' IN REPEAT('a', 50000) WITH 'b'));
-- COL1: 0
-- COL1: 50000
-- COL1: 1

-- # A quantifier on a group keeps each position, because a match of the group
-- # can have more than one length.
VALUES SUBSTRING_REGEX('x(ab|a)*?b' IN 'xaabab');
VALUES SUBSTRING_REGEX('x(ab|a)*b' IN 'xaabab');
VALUES SUBSTRING_REGEX('(ab){2,}?' IN 'xababab');
-- COL1: xaabab
-- COL1: xaabab
-- COL1: abab
