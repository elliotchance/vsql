-- # LEVENSHTEIN and SOUNDEX are vsql extensions (V404-26 and V404-27) for fuzzy
-- # matching of text.

/* setup */
CREATE TABLE t (id INT, a VARCHAR(20), b VARCHAR(10));
INSERT INTO t (id, a, b) VALUES (1, 'Robert', 'Rupert'), (2, 'Smith', 'Smyth'), (3, NULL, 'x'), (4, 'x', NULL);

/* types */
VALUES ROW(LEVENSHTEIN('kitten', 'sitting'), LEVENSHTEIN('kitten', 'sitting', 2), SOUNDEX('Robert'));
-- COL1: 3 (INTEGER) COL2: 3 (INTEGER) COL3: R163 (CHARACTER VARYING(4))

-- # Empty strings, equal strings and other common examples.
VALUES ROW(LEVENSHTEIN('', ''), LEVENSHTEIN('', 'abc'), LEVENSHTEIN('abc', ''), LEVENSHTEIN('abc', 'abc'), LEVENSHTEIN('flaw', 'lawn'), LEVENSHTEIN('saturday', 'sunday'));
-- COL1: 0 COL2: 3 COL3: 3 COL4: 0 COL5: 2 COL6: 3

-- # It counts characters, not bytes, and it's case-sensitive.
VALUES ROW(LEVENSHTEIN('£', '$'), LEVENSHTEIN('😊a', 'a😊'), LEVENSHTEIN('é', 'e'), LEVENSHTEIN('a', 'A'), LEVENSHTEIN(UPPER('a'), UPPER('A')));
-- COL1: 1 COL2: 2 COL3: 1 COL4: 1 COL5: 0

-- # The padding of a CHARACTER is counted, the same as for CHAR_LENGTH.
VALUES ROW(LEVENSHTEIN(CAST('ab' AS CHARACTER(4)), 'ab'), LEVENSHTEIN(TRIM(CAST('ab' AS CHARACTER(4))), 'ab'));
-- COL1: 2 COL2: 0

-- # With a maximum, the result is the distance if it's at most the maximum,
-- # otherwise the maximum + 1.
VALUES ROW(LEVENSHTEIN('kitten', 'sitting', 0), LEVENSHTEIN('kitten', 'sitting', 1), LEVENSHTEIN('kitten', 'sitting', 3), LEVENSHTEIN('kitten', 'sitting', 4), LEVENSHTEIN('kitten', 'sitting', 100));
-- COL1: 1 COL2: 2 COL3: 3 COL4: 3 COL5: 3

VALUES ROW(LEVENSHTEIN('abc', 'abc', 0), LEVENSHTEIN('', '', 0), LEVENSHTEIN('', 'abc', 2), LEVENSHTEIN('abc', '', 3), LEVENSHTEIN('abc', '', 5), LEVENSHTEIN('a', 'b', 9223372036854775807));
-- COL1: 0 COL2: 0 COL3: 3 COL4: 3 COL5: 3 COL6: 1

VALUES ROW(LEVENSHTEIN('abcdef', 'uvwxyz'), LEVENSHTEIN('abcdef', 'uvwxyz', 2), LEVENSHTEIN('saturday', 'sunday', 2), LEVENSHTEIN('sunday', 'saturday', 3));
-- COL1: 6 COL2: 3 COL3: 3 COL4: 3

-- # Only a band of the table is used, so a small maximum is fast for long
-- # strings.
VALUES ROW(LEVENSHTEIN(REPEAT('a', 1000), REPEAT('a', 999) || 'b', 2), LEVENSHTEIN(REPEAT('ab', 500), REPEAT('ba', 500), 1), LEVENSHTEIN(REPEAT('ab', 500), REPEAT('ba', 500), 2), LEVENSHTEIN(REPEAT('ab', 500), REPEAT('ba', 500)));
-- COL1: 1 COL2: 2 COL3: 2 COL4: 2

-- # A CHARACTER LARGE OBJECT is a character string too.
VALUES ROW(LEVENSHTEIN(CAST('abc' AS CHARACTER LARGE OBJECT), 'abd'), LEVENSHTEIN('abc', CAST('xbc' AS CHARACTER LARGE OBJECT), 0), SOUNDEX(CAST('Lee' AS CHARACTER LARGE OBJECT)));
-- COL1: 1 COL2: 1 COL3: L000

-- # A negative maximum is an error.
VALUES LEVENSHTEIN('a', 'b', -1);
-- error 22023: invalid parameter value: LEVENSHTEIN: max_distance must not be negative

-- # Binary strings, and a maximum that isn't an integer, aren't accepted.
VALUES LEVENSHTEIN(CAST(X'01' AS VARBINARY(1)), CAST(X'02' AS VARBINARY(1)));
VALUES LEVENSHTEIN('a', 'b', 2.5);
VALUES SOUNDEX(CAST(X'01' AS VARBINARY(1)));
VALUES SOUNDEX(123);
-- error 42883: function does not exist: LEVENSHTEIN(BINARY VARYING(1), BINARY VARYING(1))
-- error 42883: function does not exist: LEVENSHTEIN(CHARACTER(1), CHARACTER(1), NUMERIC(2, 1))
-- error 42883: function does not exist: SOUNDEX(BINARY VARYING(1))
-- error 42883: function does not exist: SOUNDEX(INTEGER)

-- # The standard Soundex examples.
VALUES ROW(SOUNDEX('Robert'), SOUNDEX('Rupert'), SOUNDEX('Rubin'), SOUNDEX('Ashcraft'), SOUNDEX('Tymczak'), SOUNDEX('Pfister'), SOUNDEX('Lee'), SOUNDEX('Honeyman'));
-- COL1: R163 COL2: R163 COL3: R150 COL4: A261 COL5: T522 COL6: P236 COL7: L000 COL8: H555

-- # Letters are case-insensitive, and any other character (including a letter
-- # that isn't ASCII) is ignored.
VALUES ROW(SOUNDEX('robert'), SOUNDEX('O''Brien'), SOUNDEX('éclair'), SOUNDEX('Washington'), SOUNDEX('Bbb'), SOUNDEX('Whh'), SOUNDEX(' 1 Jackson'));
-- COL1: R163 COL2: O165 COL3: C460 COL4: W252 COL5: B000 COL6: W000 COL7: J250

-- # A string without an ASCII letter is an empty string.
VALUES ROW(SOUNDEX('') || '|', SOUNDEX('123 !') || '|', SOUNDEX('éü') || '|');
-- COL1: | COL2: | COL3: |

-- # The examples of the docs.
VALUES ROW(LEVENSHTEIN('kitten', 'sitting', 5), LEVENSHTEIN('Johnson', 'JOHNSTON'), LEVENSHTEIN(UPPER('Johnson'), 'JOHNSTON', 2), SOUNDEX('Smith') = SOUNDEX('Smyth'), SOUNDEX('Hello'));
-- COL1: 3 COL2: 7 COL3: 1 COL4: TRUE COL5: H400

-- # NULL is NULL.
SELECT id, SOUNDEX(a), SOUNDEX(b), LEVENSHTEIN(a, b), LEVENSHTEIN(a, b, 1), LEVENSHTEIN(a, 'x', CAST(NULL AS INTEGER)) FROM t ORDER BY id;
-- ID: 1 COL2: R163 COL3: R163 COL4: 2 COL5: 2 COL6: NULL
-- ID: 2 COL2: S530 COL3: S530 COL4: 1 COL5: 1 COL6: NULL
-- ID: 3 COL2: NULL COL3: X000 COL4: NULL COL5: NULL COL6: NULL
-- ID: 4 COL2: X000 COL3: NULL COL4: NULL COL5: NULL COL6: NULL

-- # They're routines of the VSQL schema.
VALUES ROW(VSQL.LEVENSHTEIN('a', 'b'), VSQL.SOUNDEX('a'));
-- COL1: 1 COL2: A000

-- # A dynamic parameter is a CHARACTER VARYING, and the maximum is a BIGINT.
/* types */
/* params 'abc' 'abd' 1 'Smyth' */
VALUES ROW(LEVENSHTEIN(?, ?, ?), SOUNDEX(?));
-- #params VALUES ROW(LEVENSHTEIN('abc', 'abd', 1.0e0), SOUNDEX('Smyth'))
-- COL1: 1 (INTEGER) COL2: S530 (CHARACTER VARYING(4))

-- # The flagger.
/* flags */
SELECT LEVENSHTEIN(a, b), SOUNDEX(a) FROM t WHERE id = 1;
-- #flags V404-26, V404-27
-- COL1: 2 COL2: R163
