-- # SHOW SEQUENCES is a vsql extension (V009-01). It is the sequence
-- # generators of the current schema, sorted by name. LIKE is V009-02, and IN
-- # (V009-03) changes the schema.
/* extensions V009-01 V009-02 V009-03 */
/* flags */
CREATE SEQUENCE seq2;
CREATE SEQUENCE seq1;
CREATE SCHEMA s1;
CREATE SEQUENCE s1.seq3;
SHOW SEQUENCES;
SHOW SEQUENCES LIKE '%2';
show sequences in S1;
-- #flags T176
-- msg: CREATE SEQUENCE 1
-- #flags T176
-- msg: CREATE SEQUENCE 1
-- #flags F171
-- msg: CREATE SCHEMA 1
-- #flags T176
-- msg: CREATE SEQUENCE 1
-- #flags V009-01
-- SEQUENCE_NAME: SEQ1
-- SEQUENCE_NAME: SEQ2
-- #flags V009-01, V009-02
-- SEQUENCE_NAME: SEQ2
-- #flags V009-01, V009-03
-- SEQUENCE_NAME: SEQ3
