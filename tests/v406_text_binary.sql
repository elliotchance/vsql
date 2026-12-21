-- # TEXT_TO_BINARY and BINARY_TO_TEXT are vsql extensions (V406-07 and
-- # V406-08) that convert text to its UTF-8 octets, and back.

-- # A character is one to four octets.
/* types */
VALUES ROW(TEXT_TO_BINARY('hé'), TEXT_TO_BINARY('€😀'), TEXT_TO_BINARY(''));
-- COL1: 68C3A9 (BINARY VARYING(10485760)) COL2: E282ACF09F9880 (BINARY VARYING(10485760)) COL3:  (BINARY VARYING(10485760))

/* types */
VALUES ROW(BINARY_TO_TEXT(X'68C3A9'), BINARY_TO_TEXT(X'E282ACF09F9880'), BINARY_TO_TEXT(X''));
-- COL1: hé (CHARACTER VARYING) COL2: €😀 (CHARACTER VARYING) COL3:  (CHARACTER VARYING)

-- # A CHARACTER(n) includes its padding spaces, and a BINARY(n) its padding
-- # X'00' octets.
CREATE TABLE t (a CHAR(3), b VARCHAR(4), c CLOB, d BINARY(3), e VARBINARY(4));
INSERT INTO t VALUES ('a', 'bc', 'déf', X'41', X'4243');
INSERT INTO t VALUES (NULL, NULL, NULL, NULL, NULL);
SELECT TEXT_TO_BINARY(a), TEXT_TO_BINARY(b), TEXT_TO_BINARY(c), BINARY_TO_HEX(TEXT_TO_BINARY(BINARY_TO_TEXT(d))), BINARY_TO_TEXT(e) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- COL1: 612020 COL2: 6263 COL3: 64C3A966 COL4: 410000 COL5: BC
-- COL1: NULL COL2: NULL COL3: NULL COL4: NULL COL5: NULL

-- # A CHARACTER LARGE OBJECT is a BINARY LARGE OBJECT, and back.
/* types */
VALUES ROW(TEXT_TO_BINARY(CAST('hé' AS CLOB)), BINARY_TO_TEXT(CAST(X'68C3A9' AS BLOB)));
-- COL1: 68C3A9 (BINARY LARGE OBJECT) COL2: hé (CHARACTER LARGE OBJECT)

-- # The text of the result of a function of binary strings.
VALUES ROW(BINARY_TO_BASE64(TEXT_TO_BINARY('hello')), BINARY_TO_TEXT(BASE64_TO_BINARY('aGVsbG8=')));
-- COL1: aGVsbG8= COL2: hello

-- # Octets that aren't UTF-8 are an error: an octet that can't start a
-- # character, a character that is cut short, a character in more octets than
-- # it needs, and a surrogate.
VALUES BINARY_TO_TEXT(X'FF');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(X'68C3');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(X'C0AF');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(X'EDA080');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(CAST(X'FF' AS BLOB));
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

-- # The first octet permits only some second octets, so that each character
-- # has its shortest encoding, and is not a surrogate or more than 10FFFF.
-- # These are the lowest and highest characters of each first octet.
VALUES ROW(CHAR_LENGTH(BINARY_TO_TEXT(X'7FC280DFBF')), CHAR_LENGTH(BINARY_TO_TEXT(X'E0A080E0BFBFE18080ECBFBF')), CHAR_LENGTH(BINARY_TO_TEXT(X'ED8080ED9FBFEE8080EFBFBF')), CHAR_LENGTH(BINARY_TO_TEXT(X'F0908080F0BFBFBFF1808080F3BFBFBFF4808080F48FBFBF')));
-- COL1: 3 COL2: 4 COL3: 4 COL4: 6

VALUES BINARY_TO_TEXT(X'E09FBF');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(X'F08FBFBF');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(X'F4908080');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(X'F5808080');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(X'80');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(X'E282');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

VALUES BINARY_TO_TEXT(X'E28241');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

-- # Text can be checked 8 ASCII octets at a time, also when a character that
-- # isn't ASCII is in the middle or at the end.
VALUES ROW(CHAR_LENGTH(BINARY_TO_TEXT(X'6162636465666768696A')), CHAR_LENGTH(BINARY_TO_TEXT(X'61626364C3A965666768696A6B6C6D')), CHAR_LENGTH(BINARY_TO_TEXT(X'6162636465666768F09F9880')));
-- COL1: 10 COL2: 14 COL3: 9

VALUES BINARY_TO_TEXT(X'6162636465666768FF');
-- error 22021: character not in repertoire: BINARY_TO_TEXT of octets that are not UTF-8

-- # A BINARY VARYING result that's longer than the longest BINARY VARYING
-- # (10485760 octets) is an error. The text can have that many characters, but
-- # not that many octets.
VALUES OCTET_LENGTH(TEXT_TO_BINARY(REPEAT('a', 10485760)));
-- COL1: 10485760

VALUES TEXT_TO_BINARY(REPEAT('é', 5242881));
-- error 22001: string data right truncation for BINARY VARYING(10485760)

VALUES OCTET_LENGTH(TEXT_TO_BINARY(CAST(REPEAT('é', 5242881) AS CLOB)));
-- COL1: 10485762

-- # Only text can be TEXT_TO_BINARY, and only binary strings can be
-- # BINARY_TO_TEXT.
VALUES TEXT_TO_BINARY(X'41');
-- error 42883: function does not exist: TEXT_TO_BINARY(BINARY(1))

VALUES BINARY_TO_TEXT('A');
-- error 42883: function does not exist: BINARY_TO_TEXT(CHARACTER(1))

-- # The flagger.
/* flags */
VALUES ROW(TEXT_TO_BINARY('A'), BINARY_TO_TEXT(X'41'));
-- #flags F641, F661, T021, T051, V406-07, V406-08
-- COL1: 41 COL2: A
