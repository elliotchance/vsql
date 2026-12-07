/* define bookings */
CREATE TABLE bookings (id INT, starts DATE, ends DATE);
INSERT INTO bookings (id, starts, ends) VALUES (1, DATE '2020-01-01', DATE '2020-01-05');
INSERT INTO bookings (id, starts, ends) VALUES (2, DATE '2020-01-05', DATE '2020-01-10');
INSERT INTO bookings (id, starts, ends) VALUES (3, DATE '2020-01-08', NULL);
INSERT INTO bookings (id, starts, ends) VALUES (4, NULL, NULL);

/* include bookings */
/* extensions V001-01 */
EXPLAIN SELECT id FROM bookings WHERE (starts, ends) OVERLAPS (DATE '2020-01-04', ends);
-- STEP: 1 DESCRIPTION: Read all of BOOKINGS
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ROW(STARTS, ENDS) OVERLAPS ROW(DATE '2020-01-04', ENDS)
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
