-- # When the WHERE fixes the PRIMARY KEY, the row is found with a RANGE of the
-- # key instead of a scan, and only that row is deleted (#200).
/* extensions V001-02 */
CREATE TABLE PrimaryProduct (id INT NOT NULL, PRIMARY KEY(id));
INSERT INTO PrimaryProduct (id) VALUES (1);
INSERT INTO PrimaryProduct (id) VALUES (2);
EXPLAIN DELETE FROM PrimaryProduct WHERE id = 1;
DELETE FROM PrimaryProduct WHERE id = 1;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- STEP: 1 DESCRIPTION: Read PRIMARYPRODUCT by its primary key where ID = 1
-- msg: DELETE 1
