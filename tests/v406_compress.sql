-- # COMPRESS and DECOMPRESS are vsql extensions (V406-05 and V406-06) that
-- # compress a binary string with gzip (RFC 1952), and back.

-- # DECOMPRESS(COMPRESS(x)) is always x. The result has the same type as the
-- # argument.
/* types */
VALUES ROW(DECOMPRESS(COMPRESS(X'CAFE')), DECOMPRESS(COMPRESS(X'')), SUBSTRING(COMPRESS(X'CAFE') FROM 1 FOR 2));
-- COL1: CAFE (BINARY VARYING(10485760)) COL2:  (BINARY VARYING(10485760)) COL3: 1F8B (BINARY VARYING(10485760))

/* types */
VALUES ROW(DECOMPRESS(COMPRESS(CAST(X'CAFE' AS BLOB))), SUBSTRING(COMPRESS(CAST(X'CAFE' AS BLOB)) FROM 1 FOR 2));
-- COL1: CAFE (BINARY LARGE OBJECT) COL2: 1F8B (BINARY LARGE OBJECT)

CREATE TABLE t (a BINARY(3), b VARBINARY(4), c BLOB);
INSERT INTO t VALUES (X'4D', X'4D61', X'4D616E');
INSERT INTO t VALUES (NULL, NULL, NULL);
SELECT DECOMPRESS(COMPRESS(a)), DECOMPRESS(COMPRESS(b)), DECOMPRESS(COMPRESS(c)) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- COL1: 4D0000 COL2: 4D61 COL3: 4D616E
-- COL1: NULL COL2: NULL COL3: NULL

-- # Octets that repeat are much shorter. Octets that don't compress are a little
-- # longer.
VALUES ROW(OCTET_LENGTH(COMPRESS(CAST(X'00' AS BINARY(100000)))) < 1000, OCTET_LENGTH(COMPRESS(RANDOM_BINARY(1000))) > 1000);
-- COL1: TRUE COL2: TRUE

-- # DECOMPRESS reads gzip that other programs make. These are the octets of
-- # "hello", and then of "hello" and "world" as two gzip members.
VALUES DECOMPRESS(X'1F8B0800000000000003CB48CDC9C9070086A6103605000000');
-- COL1: 68656C6C6F

VALUES DECOMPRESS(X'1F8B0800000000000003CB48CDC9C9070086A61036050000001F8B08000000000000032BCF2FCA4901004311773A05000000');
-- COL1: 68656C6C6F776F726C64

-- # Octets that aren't gzip, gzip that is cut short and gzip with a wrong CRC
-- # are errors.
VALUES DECOMPRESS(X'CAFE');
-- error 22023: invalid parameter value: DECOMPRESS of octets that are not gzip

VALUES DECOMPRESS(X'');
-- error 22023: invalid parameter value: DECOMPRESS of octets that are not gzip

VALUES DECOMPRESS(X'1F8B0800000000000003CB48CDC9C907');
-- error 22023: invalid parameter value: DECOMPRESS of octets that are not gzip

VALUES DECOMPRESS(X'1F8B0800000000000003CB48CDC9C9070086A6103705000000');
-- error 22023: invalid parameter value: DECOMPRESS of octets that are not gzip

VALUES DECOMPRESS(CAST(X'CAFE' AS BLOB));
-- error 22023: invalid parameter value: DECOMPRESS of octets that are not gzip

-- # A BINARY VARYING result that's longer than the longest BINARY VARYING
-- # (10485760 octets) is an error, as soon as it's too long.
CREATE TABLE big (c BLOB);
INSERT INTO big VALUES (COMPRESS(CAST(CAST(X'00' AS BINARY(10485760)) AS BLOB) || X'00'));
SELECT DECOMPRESS(CAST(c AS VARBINARY(100000))) FROM big;
SELECT OCTET_LENGTH(DECOMPRESS(c)) FROM big;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 22001: string data right truncation for BINARY VARYING(10485760)
-- COL1: 10485761

-- # Only binary strings can be compressed.
VALUES COMPRESS('CAFE');
-- error 42883: function does not exist: COMPRESS(CHARACTER(4))

VALUES DECOMPRESS(TRUE);
-- error 42883: function does not exist: DECOMPRESS(BOOLEAN)

-- # The flagger.
/* flags */
VALUES DECOMPRESS(COMPRESS(X'4D'));
-- #flags F641, F661, T021, V406-05, V406-06
-- COL1: 4D
