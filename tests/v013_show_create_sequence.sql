-- # SHOW CREATE SEQUENCE (V013-01) returns the SQL that creates the sequence
-- # again. It doesn't have the position of the sequence.
/* extensions V013-01 */
CREATE SEQUENCE seq1 START WITH 10 INCREMENT BY 5;
SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t (x);
SHOW CREATE SEQUENCE seq1;
SHOW CREATE SEQUENCE nope;
-- msg: CREATE SEQUENCE 1
-- COL1: 10
-- DEFINITION: CREATE SEQUENCE "PUBLIC"."SEQ1" START WITH 10 INCREMENT BY 5;
-- error 42P01: no such sequence: ":memory:".PUBLIC.NOPE
