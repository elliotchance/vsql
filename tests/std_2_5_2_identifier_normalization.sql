-- # The body of a delimited identifier is compared as a character string
-- # literal of SQL_IDENTIFIER (Syntax Rules, 30), so it is normalized to NFC
-- # (5.3, General Rules, 2). Thus, canonically equivalent names are the same
-- # name.

CREATE SCHEMA "f<U+0307>";
CREATE SCHEMA "<U+1E1F>";
-- msg: CREATE SCHEMA 1
-- error 42P06: duplicate schema: ḟ

-- # A literal can name an object that was created with a name that is not NFC.

CREATE SCHEMA "e<U+0301>";
SET SCHEMA '"e<U+0301>"';
SET SCHEMA '"é"';
-- msg: CREATE SCHEMA 1
-- msg: SET SCHEMA 1
-- msg: SET SCHEMA 1

-- # The name is stored in NFC.

CREATE TABLE "a<U+0301>" ("o<U+0301>" INT);
INSERT INTO "á" ("ó") VALUES (1);
SELECT "ó" FROM "a<U+0301>";
SELECT CHAR_LENGTH(table_name), CHAR_LENGTH(column_name) FROM information_schema.columns WHERE table_name = 'á';
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- ó: 1
-- COL1: 1 COL2: 1
