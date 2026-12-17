-- # An <identifier start> can be a Unicode letter (Syntax Rules, 1), and the
-- # case-normal form of a regular identifier is upper case (Syntax Rules,
-- # 24). Thus, ü and Ü are the same name.
CREATE TABLE ü (x INT);
INSERT INTO Ü (x) VALUES (1);
SELECT * FROM ü;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 1

-- # ä and Ä are also the same name.
CREATE TABLE Ä (y INT);
CREATE TABLE ä (z INT);
-- msg: CREATE TABLE 1
-- error 42P07: duplicate table: ":memory:".PUBLIC.Ä

-- # An <identifier extend> can be a combining mark (Mn), and the case-normal
-- # form is in NFC, so a<U+0308>b is the same name as Äb.
CREATE TABLE a<U+0308>b (y INT);
INSERT INTO Äb (y) VALUES (2);
SELECT * FROM "ÄB";
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- Y: 2

-- # U+00B7 is an <identifier extend>, but it cannot start an identifier.
CREATE TABLE a·b (x INT);
CREATE TABLE · (x INT);
-- msg: CREATE TABLE 1
-- error 42601: syntax error: invalid character: ·

-- # A character that is not an <identifier start> or an <identifier extend>
-- # is an error, not ignored.
CREATE TABLE 🐘 (x INT);
-- error 42601: syntax error: invalid character: 🐘
