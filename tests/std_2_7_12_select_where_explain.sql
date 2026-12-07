/* setup */
CREATE TABLE foo (num FLOAT);
INSERT INTO foo (num) VALUES (13);
INSERT INTO foo (num) VALUES (27);
INSERT INTO foo (num) VALUES (35);

-- # WHERE keeps only the rows where the condition is TRUE (General Rules, 2).
-- # Each comparison here is between a DOUBLE PRECISION column and an exact
-- # numeric literal.
/* extensions V001-01 */
EXPLAIN SELECT * FROM foo WHERE num = 27.0;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NUM = 27.0
-- STEP: 3 DESCRIPTION: Calculate NUM from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM foo WHERE num <= 27.0;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NUM <= 27.0
-- STEP: 3 DESCRIPTION: Calculate NUM from step 2

-- # The column can be qualified with the table name.
/* extensions V001-01 */
EXPLAIN SELECT * FROM foo WHERE foo.num = 27.0;
-- STEP: 1 DESCRIPTION: Read all of FOO
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where FOO.NUM = 27.0
-- STEP: 3 DESCRIPTION: Calculate NUM from step 2
