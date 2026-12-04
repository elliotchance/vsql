-- # Each argument of a function is compiled once. Thus, the time to compile
-- # nested function calls is in proportion to the number of calls. When each
-- # argument was compiled twice, these 30 nested calls were 2^30 compiles of
-- # the innermost argument (#2106).
VALUES REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE('abc', 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B'), 'b', 'B');
-- COL1: aBc

-- # The argument of an aggregate function is also compiled once, and a nested
-- # aggregate function is still an error.
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (-2), (3);
SELECT SUM(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(ABS(x))))))))))))))))))))))))))))))) FROM t;
SELECT SUM(ABS(SUM(x))) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: 5
-- error 42601: syntax error: nested set function: SUM(ABS(SUM(X)))
