-- # Changing the PRIMARY KEY of a row that's found with a range of the key
-- # (#200).
/* extensions V001-03 */
CREATE TABLE PrimaryProduct (id INT NOT NULL, PRIMARY KEY(id));
INSERT INTO PrimaryProduct (id) VALUES (1);
EXPLAIN UPDATE PrimaryProduct SET id = 2 WHERE id = 1;
UPDATE PrimaryProduct SET id = 2 WHERE id = 1;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- STEP: 1 DESCRIPTION: Read PRIMARYPRODUCT by its primary key where ID = 1
-- msg: UPDATE 1
