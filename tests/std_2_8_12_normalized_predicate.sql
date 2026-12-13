-- # IS NORMALIZED is true when a string is in NFC.
/* flags */
VALUES 'abc' IS NORMALIZED;
-- #flags F641, F661, T061
-- COL1: TRUE

-- # A literal is always NFC, but REPLACE can make a string that is not.
VALUES ('é' IS NORMALIZED, REPLACE('ex', 'x', CHR(769)) IS NORMALIZED);
-- COL1: TRUE COL2: FALSE

-- # IS NOT NORMALIZED is the opposite.
VALUES ('é' IS NOT NORMALIZED, REPLACE('ex', 'x', CHR(769)) IS NOT NORMALIZED);
-- COL1: FALSE COL2: TRUE

-- # A normal form can be any of the four forms (F394).
/* flags */
VALUES ('é' IS NFC NORMALIZED, 'é' IS NFD NORMALIZED, 'abc' IS NFD NORMALIZED,
  'é' IS NOT NFD NORMALIZED);
-- #flags F394, F641, F661, T031, T061
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: TRUE

-- # A decomposed string is NFD.
VALUES REPLACE('ex', 'x', CHR(769)) IS NFD NORMALIZED;
-- COL1: TRUE

-- # Hangul and the order of combining marks.
VALUES ('한' IS NFD NORMALIZED, REPLACE('ax', 'x', CHR(803) || CHR(775)) IS NFD NORMALIZED,
  REPLACE(REPLACE('axy', 'x', CHR(775)), 'y', CHR(803)) IS NFD NORMALIZED);
-- COL1: FALSE COL2: TRUE COL3: FALSE

-- # NULL is UNKNOWN.
VALUES (CAST(NULL AS VARCHAR(10)) IS NORMALIZED, CAST(NULL AS VARCHAR(10)) IS NOT NFD NORMALIZED);
-- COL1: UNKNOWN COL2: UNKNOWN

-- # A column, and a CHARACTER LARGE OBJECT.
CREATE TABLE t (x VARCHAR(10), y CLOB);
INSERT INTO t (x, y) VALUES ('é', 'é');
SELECT x IS NORMALIZED AS a, y IS NFD NORMALIZED AS b FROM t WHERE x IS NORMALIZED;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: TRUE B: FALSE

-- # It needs a character string.
VALUES 123 IS NORMALIZED;
-- error 42804: data type mismatch IS NORMALIZED needs a character string: expected CHARACTER VARYING but got INTEGER

-- # NFKC and NFKD are the compatibility forms (F394).
VALUES ('ﬁ' IS NFKC NORMALIZED, 'fi' IS NFKC NORMALIZED, 'ﬁ' IS NOT NFKC NORMALIZED);
-- COL1: FALSE COL2: TRUE COL3: TRUE

VALUES ('½' IS NFKD NORMALIZED, '1⁄2' IS NFKD NORMALIZED, '½' IS NOT NFKD NORMALIZED);
-- COL1: FALSE COL2: TRUE COL3: TRUE

-- # A Hangul syllable is composed in NFKC and decomposed in NFKD.
VALUES ('한' IS NFKC NORMALIZED, '한' IS NFKD NORMALIZED);
-- COL1: TRUE COL2: FALSE

-- # It can be a <when operand> of a simple CASE.
VALUES CASE 'é' WHEN IS NFD NORMALIZED THEN 'nfd' WHEN IS NORMALIZED THEN 'nfc' END;
-- COL1: nfc
