-- # NORMALIZE returns a string in a Unicode normalization form (Unicode
-- # Standard Annex #15). Without a normal form, it is NFC (General Rules, 5.c).
VALUES NORMALIZE(U&'\0065\0301');
-- COL1: é

VALUES NORMALIZE(U&'\0065\0301') = U&'\00E9';
-- COL1: TRUE

-- # NFD is the canonical decomposition.
VALUES CHAR_LENGTH(NORMALIZE(U&'\00E9', NFD));
-- COL1: 2

VALUES UNICODE(SUBSTRING(NORMALIZE(U&'\00E9', NFD) FROM 2 FOR 1));
-- COL1: 769

-- # NFKC and NFKD also decompose compatibility characters, such as the
-- # ligature U+FB01 and the fraction U+00BD, which NFC and NFD keep.
VALUES NORMALIZE(U&'\FB01', NFC) = U&'\FB01';
-- COL1: TRUE

VALUES NORMALIZE(U&'\FB01', NFD) = U&'\FB01';
-- COL1: TRUE

VALUES NORMALIZE(U&'\FB01', NFKC);
-- COL1: fi

VALUES NORMALIZE(U&'\FB01', NFKD) = 'fi';
-- COL1: TRUE

VALUES NORMALIZE(U&'\00BD', NFC) = U&'\00BD';
-- COL1: TRUE

VALUES NORMALIZE(U&'\00BD', NFD) = U&'\00BD';
-- COL1: TRUE

VALUES NORMALIZE(U&'\00BD', NFKC) = U&'\0031\2044\0032';
-- COL1: TRUE

VALUES NORMALIZE(U&'\00BD', NFKD) = U&'\0031\2044\0032';
-- COL1: TRUE

-- # NFKC composes again after the compatibility decomposition: U+1E9B is
-- # "s" and a dot above, which is U+1E61 in NFKC.
VALUES NORMALIZE(U&'\1E9B', NFKD) = NORMALIZE(U&'\0073\0307', NFKD);
-- COL1: TRUE

VALUES NORMALIZE(U&'\1E9B', NFKC) = U&'\1E61';
-- COL1: TRUE

-- # A sequence of marks is put in canonical order (by combining class).
-- # REVERSE gives "a", acute accent (class 230) and dot below (class 220),
-- # which is not in a normal form.
VALUES UNICODE(SUBSTRING(NORMALIZE(REVERSE(U&'\0301\0323a'), NFD) FROM 2 FOR 1));
-- COL1: 803

VALUES NORMALIZE(REVERSE(U&'\0301\0323a'), NFD) = NORMALIZE(U&'a\0323\0301', NFD);
-- COL1: TRUE

-- # Hangul syllables are decomposed and composed by their parts.
VALUES CHAR_LENGTH(NORMALIZE(U&'\AC00', NFD));
-- COL1: 2

VALUES UNICODE(NORMALIZE(U&'\AC00', NFD));
-- COL1: 4352

VALUES NORMALIZE(NORMALIZE(U&'\AC00', NFD), NFC) = U&'\AC00';
-- COL1: TRUE

-- # A normal form can be longer than the operand, so without a result length
-- # the result is a CHARACTER VARYING of the maximum length (Syntax Rules,
-- # 18.c), or a CHARACTER LARGE OBJECT of the maximum length for one.
/* types */
VALUES NORMALIZE(CAST('abc' AS VARCHAR(10)));
-- COL1: abc (CHARACTER VARYING(10485760))

/* types */
VALUES NORMALIZE(CAST('abc' AS CLOB));
-- COL1: abc (CHARACTER LARGE OBJECT)

-- # The <normalize function result length> is the length of the result
-- # (Syntax Rules, 18.c.i.2 and 18.c.ii.2).
/* types */
VALUES NORMALIZE(CAST('abc' AS VARCHAR(10)), NFC, 5);
-- COL1: abc (CHARACTER VARYING(5))

/* types */
VALUES NORMALIZE(CAST('abc' AS CLOB), NFC, 5);
-- COL1: abc (CHARACTER LARGE OBJECT(5))

/* types */
VALUES NORMALIZE(CAST('abc' AS CLOB), NFC, 5 OCTETS);
-- COL1: abc (CHARACTER LARGE OBJECT(5 OCTETS))

-- # A multiplier is part of a <character large object length>, not a
-- # <character length> (18.c.i.1 and 18.c.ii.1).
/* types */
VALUES NORMALIZE(CAST('abc' AS CLOB), NFC, 1K);
-- COL1: abc (CHARACTER LARGE OBJECT(1024))

VALUES NORMALIZE('abc', NFC, 1K);
-- error 42601: syntax error: NORMALIZE result length is not a <character length>

VALUES NORMALIZE('abc', NFC, 0);
-- error 42601: syntax error: NORMALIZE result length must be greater than 0

VALUES NORMALIZE('abc', NFC, 10485761);
-- error 42601: syntax error: NORMALIZE result length must not be greater than 10485760

/* types */
VALUES NORMALIZE(CAST('abc' AS CLOB), NFC, 1T);
-- COL1: abc (CHARACTER LARGE OBJECT(1099511627776))

/* flags */
VALUES NORMALIZE(CAST('abc' AS CLOB), NFC, 1P);
-- #flags F394, F641, F661, T044, T046, T050, T061
-- COL1: abc

VALUES NORMALIZE(CAST('abc' AS CLOB), NFC, 8192P);
-- error 42601: syntax error: NORMALIZE result length must not be greater than 9223372036854775807

-- # A result that is longer than the result length is an error (General
-- # Rules, 5.d.ii).
VALUES NORMALIZE(U&'\FB01', NFKD, 3);
-- COL1: fi

VALUES NORMALIZE(U&'\FB01', NFKD, 1);
-- error 22001: string data right truncation for CHARACTER VARYING(1)

VALUES NORMALIZE(CAST(U&'\FB01' AS CLOB(10)), NFKD, 1);
-- error 22001: string data right truncation for CHARACTER LARGE OBJECT(1)

-- # A CLOB operand without a result length does not limit the result to the
-- # length of the operand.
/* types */
VALUES NORMALIZE(CAST(U&'\FB01' AS CLOB(1)), NFKD);
-- COL1: fi (CHARACTER LARGE OBJECT)

-- # A length in octets is the number of octets of the result.
/* types */
VALUES NORMALIZE(U&'\00E9', NFC, 2 OCTETS);
-- COL1: é (CHARACTER VARYING(2 OCTETS))

VALUES OCTET_LENGTH(NORMALIZE(U&'\00E9', NFD, 3 OCTETS));
-- COL1: 3

VALUES NORMALIZE(U&'\00E9', NFD, 2 OCTETS);
-- error 22001: string data right truncation for CHARACTER VARYING(2 OCTETS)

-- # A NULL value is NULL (General Rules, 5.b).
VALUES NORMALIZE(CAST(NULL AS VARCHAR(3)));
-- COL1: NULL

-- # NORMALIZE is T061 (UCS support), and a normal form is F394.
/* flags */
VALUES NORMALIZE('abc');
-- #flags F641, F661, T061
-- COL1: abc

/* flags */
VALUES NORMALIZE('abc', NFD);
-- #flags F394, F641, F661, T061
-- COL1: abc

/* flags */
VALUES NORMALIZE('abc', NFC, 5);
-- #flags F394, F641, F661, T061
-- COL1: abc

/* flags */
VALUES NORMALIZE('abc', NFC, 5 OCTETS);
-- #flags F394, F641, F661, T061, T062
-- COL1: abc

/* extensions V001-01 */
EXPLAIN VALUES NORMALIZE('abc');
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER VARYING(10485760)) = ROW(NORMALIZE('abc'))

/* extensions V001-01 */
EXPLAIN VALUES NORMALIZE('abc', NFD);
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER VARYING(10485760)) = ROW(NORMALIZE('abc', NFD))

/* extensions V001-01 */
EXPLAIN VALUES NORMALIZE('abc', NFKC, 2);
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER VARYING(2)) = ROW(NORMALIZE('abc', NFKC, 2))

-- # The argument must be a character string, and the normal form and the
-- # result length must be valid.
VALUES NORMALIZE(123);
VALUES NORMALIZE('abc', XYZ);
VALUES NORMALIZE('abc', NFC, NFD);
VALUES NORMALIZE('abc', NFC, 5, 6);
VALUES NORMALIZE('abc' USING NFC);
-- error 42883: function does not exist: NORMALIZE(INTEGER)
-- error 42601: syntax error: unexpected identifier at line 1, column 25 near "('abc', XYZ)"
-- error 42601: syntax error: unexpected NFD at line 1, column 30 near ", NFC, NFD)"
-- error 42601: syntax error: unexpected "," at line 1, column 31 near "NFC, 5, 6"
-- error 42601: syntax error: unexpected USING at line 1, column 24 near "NORMALIZE('abc' USING NFC"
