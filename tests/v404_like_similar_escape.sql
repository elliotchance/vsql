-- # LIKE_ESCAPE and SIMILAR_ESCAPE are vsql extensions (V404-24 and V404-25).
-- # They put the escape character (a backslash by default) before each special
-- # character of a LIKE or SIMILAR TO pattern, and before the escape character.

/* setup */
CREATE TABLE t (id INT, s VARCHAR(20), e CHARACTER(1));
INSERT INTO t (id, s, e) VALUES (1, '100%_x', '!'), (2, 'Guns (N) Roses', '#'), (3, NULL, '!'), (4, 'a!b', NULL);

/* types */
VALUES ROW(LIKE_ESCAPE('100%_x'), SIMILAR_ESCAPE('100%_x'));
-- COL1: 100\%\_x (CHARACTER VARYING) COL2: 100\%\_x (CHARACTER VARYING)

-- # LIKE_ESCAPE escapes only %, _ and the escape character.
VALUES LIKE_ESCAPE('a\b%c_d|*+?{}()[]^-.:');
-- COL1: a\\b\%c\_d|*+?{}()[]^-.:

-- # SIMILAR_ESCAPE escapes the escape character and % _ | * + ? { ( ) [ ] ^ -,
-- # but not } . : or any other character.
VALUES SIMILAR_ESCAPE('a\b%c_d|*+?{}()[]^-.:');
-- COL1: a\\b\%c\_d\|\*\+\?\{}\(\)\[\]\^\-.:

-- # The escape character is escaped first, so it's never escaped twice.
VALUES ROW(LIKE_ESCAPE('!%', '!'), SIMILAR_ESCAPE('!!(', '!'));
-- COL1: !!!% COL2: !!!!!(

-- # An escape character that is itself a special character is doubled.
VALUES ROW(LIKE_ESCAPE('5%_', '%'), SIMILAR_ESCAPE('a+b', '+'));
-- COL1: 5%%%_ COL2: a++b

-- # They count characters, not bytes.
VALUES ROW(LIKE_ESCAPE('😊%£', '£'), SIMILAR_ESCAPE('é(😊)', '😊'));
-- COL1: 😊£%££ COL2: é😊(😊😊😊)

VALUES ROW(LIKE_ESCAPE(''), SIMILAR_ESCAPE('', '!'), LIKE_ESCAPE('plain'));
-- COL1:  COL2:  COL3: plain

-- # A pattern with the escaped string matches only the string itself.
SELECT id, '100%_x' LIKE LIKE_ESCAPE(s, e) ESCAPE e, '100 x' LIKE LIKE_ESCAPE(s) || '%' ESCAPE '\' FROM t WHERE id = 1;
-- ID: 1 COL2: TRUE COL3: FALSE

VALUES ROW('x Guns (N) Roses y' SIMILAR TO '%[^a-zA-Z0-9]' || SIMILAR_ESCAPE('Guns (N) Roses') || '[^a-zA-Z0-9]%' ESCAPE '\', ' C++ ' SIMILAR TO '% ' || SIMILAR_ESCAPE('C++') || ' %' ESCAPE '\', ' C ' SIMILAR TO '% ' || SIMILAR_ESCAPE('C++') || ' %' ESCAPE '\');
-- COL1: TRUE COL2: TRUE COL3: FALSE

VALUES ROW('a}b.c:d' SIMILAR TO SIMILAR_ESCAPE('a}b.c:d') ESCAPE '\', 'a\b' SIMILAR TO SIMILAR_ESCAPE('a\b') ESCAPE '\');
-- COL1: TRUE COL2: TRUE

VALUES ROW(SIMILAR_ESCAPE('C++ {1}.', '!'), '1000 sure' LIKE LIKE_ESCAPE('100%') || '%' ESCAPE '\', '100% sure' LIKE LIKE_ESCAPE('100%') || '%' ESCAPE '\', 'Guns N Roses' SIMILAR TO '%[^a-zA-Z0-9]' || SIMILAR_ESCAPE('(N)') || '[^a-zA-Z0-9]%' ESCAPE '\', 'a C++ b' SIMILAR TO '%(' || SIMILAR_ESCAPE('C++') || ')%' ESCAPE '\');
-- COL1: C!+!+ !{1}. COL2: FALSE COL3: TRUE COL4: FALSE COL5: TRUE

-- # NULL is NULL, also for the escape character.
SELECT id, LIKE_ESCAPE(s), SIMILAR_ESCAPE(s, e) FROM t ORDER BY id;
-- ID: 1 COL2: 100\%\_x COL3: 100!%!_x
-- ID: 2 COL2: Guns (N) Roses COL3: Guns #(N#) Roses
-- ID: 3 COL2: NULL COL3: NULL
-- ID: 4 COL2: a!b COL3: NULL

-- # The escape character must be exactly one character, as for ESCAPE.
VALUES LIKE_ESCAPE('a', '');
VALUES SIMILAR_ESCAPE('a', '!!');
VALUES LIKE_ESCAPE('a', CAST('!' AS CHARACTER(2)));
-- error 22019: invalid escape character
-- error 22019: invalid escape character
-- error 22019: invalid escape character

-- # Only character strings.
VALUES LIKE_ESCAPE(123);
VALUES SIMILAR_ESCAPE('a', '!', '#');
-- error 42883: function does not exist: LIKE_ESCAPE(INTEGER)
-- error 42883: function does not exist: SIMILAR_ESCAPE(CHARACTER(1), CHARACTER(1), CHARACTER(1))

-- # They're routines of the VSQL schema.
VALUES ROW(VSQL.LIKE_ESCAPE('%'), VSQL.SIMILAR_ESCAPE('|'));
-- COL1: \% COL2: \|

-- # A dynamic parameter is a CHARACTER VARYING.
/* types */
/* params '50%' '!' */
VALUES LIKE_ESCAPE(?, ?);
-- #params VALUES LIKE_ESCAPE('50%', '!')
-- COL1: 50!% (CHARACTER VARYING)

-- # The flagger.
/* flags */
SELECT LIKE_ESCAPE(s), SIMILAR_ESCAPE(s, e) FROM t WHERE id = 1;
-- #flags V404-24, V404-25
-- COL1: 100\%\_x COL2: 100!%!_x
