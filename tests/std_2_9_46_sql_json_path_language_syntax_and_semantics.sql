-- # A path starts with its mode. vsql supports only lax mode, not strict mode
-- # (Feature T831).
VALUES JSON_VALUE(JSON('1'), 'lax $');
-- COL1: 1

VALUES JSON_VALUE(JSON('1'), 'strict $');
-- error 42601: syntax error: strict mode is not supported at position 1 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), '$');
-- error 42601: syntax error: expected lax or strict at position 1 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax');
-- error 42601: syntax error: unexpected end at position 4 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax $ $');
-- error 42601: syntax error: unexpected "$" at position 7 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax ]');
-- error 42601: syntax error: unexpected "]" at position 5 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax abc');
-- error 42601: syntax error: unexpected "abc" at position 5 of SQL/JSON path

-- # The literals are numbers, strings, true, false and null (9.45, General
-- # Rules, 1).
VALUES (JSON_VALUE(JSON('1'), 'lax "x"'), JSON_VALUE(JSON('1'), 'lax true' RETURNING BOOLEAN), JSON_VALUE(JSON('1'), 'lax false' RETURNING BOOLEAN), JSON_VALUE(JSON('1'), 'lax null'));
-- COL1: x COL2: TRUE COL3: FALSE COL4: NULL

-- # A named variable needs a PASSING clause (Feature T823), which vsql doesn't
-- # support yet (Syntax Rules, 4). @ can only be in a filter expression
-- # (Syntax Rules, 5), which vsql doesn't support yet (Feature T835).
VALUES JSON_VALUE(JSON('1'), 'lax $x');
-- error 42601: syntax error: unknown variable $x at position 5 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax @');
-- error 42601: syntax error: @ must be in a filter expression at position 5 of SQL/JSON path

-- # A member accessor is a key name or a string (General Rules, 11.g.ii.1). In
-- # lax mode an array is unwrapped, and an item that isn't an object, or has
-- # no member with the key, is skipped.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"a": {"b c": 1}, "d": [{"e": 2}, 3, {"e": 4}, {"f": 5}]}'));
SELECT JSON_VALUE(j, 'lax $.a."b c"'), JSON_VALUE(j, 'lax $.a.''b c'''), JSON_VALUE(j, 'lax $.d[2].e'), JSON_EXISTS(j, 'lax $.x'), JSON_EXISTS(j, 'lax $.a.b'), JSON_EXISTS(j, 'lax $.d.f') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: 1 COL2: 1 COL3: 4 COL4: FALSE COL5: FALSE COL6: TRUE

VALUES JSON_VALUE(JSON('[{"e": 2}, 3, {"e": 4}]'), 'lax $.e' ERROR ON ERROR);
-- error 22034: more than one SQL/JSON item

-- # The members of an object are found by key, also when a key comes before or
-- # after all of the others. If more than one member has the key, it's the
-- # last one (implementation-dependent).
VALUES (JSON_VALUE(JSON('{"m": 1, "c": 2, "x": 3, "m": 4}'), 'lax $.m'), JSON_EXISTS(JSON('{"m": 1}'), 'lax $.a'), JSON_EXISTS(JSON('{"m": 1}'), 'lax $.z'), JSON_EXISTS(JSON('{"m": 1}'), 'lax $.n'));
-- COL1: 4 COL2: FALSE COL3: FALSE COL4: FALSE

-- # A key can't start with "$", and must be a name or a string. vsql doesn't
-- # support the wildcard member accessor (Feature T834) or item methods
-- # (Feature T832) yet.
VALUES JSON_VALUE(JSON('1'), 'lax $.$a');
-- error 42601: syntax error: unexpected "$a" at position 7 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax $.*');
-- error 42601: syntax error: unexpected "*" at position 7 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax $.size()');
-- error 42601: syntax error: unexpected "(" at position 11 of SQL/JSON path

-- # An array accessor has a subscript, or a range of subscripts with "to"
-- # (General Rules, 11.g.ii.3). Subscripts start at 0, and "last" is the last
-- # subscript of the array (General Rules, 11.d). In lax mode an item that
-- # isn't an array is wrapped in an array, and a subscript that is outside of
-- # the array is skipped.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('[10, 20, 30, [40, 50]]'));
SELECT JSON_VALUE(j, 'lax $[0]'), JSON_VALUE(j, 'lax $[last - 1]'), JSON_VALUE(j, 'lax $[last][last]'), JSON_VALUE(j, 'lax $[0][0]'), JSON_VALUE(j, 'lax $[3][$[0] / 10]') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: 10 COL2: 30 COL3: 50 COL4: 10 COL5: 50

CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('[10, 20, 30, [40, 50]]'));
SELECT JSON_EXISTS(j, 'lax $[4]'), JSON_EXISTS(j, 'lax $[-1]'), JSON_EXISTS(j, 'lax $[2 to 1]'), JSON_EXISTS(j, 'lax $[-5 to 0]'), JSON_EXISTS(j, 'lax $[99999999999 to 1e300]'), JSON_EXISTS(JSON('[]'), 'lax $[last]') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: FALSE COL2: FALSE COL3: FALSE COL4: TRUE COL5: FALSE COL6: FALSE

-- # A range is every element from the first subscript to the second. A
-- # subscript that isn't an integer is truncated (implementation-defined).
VALUES JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[1 to last]' ERROR ON ERROR);
-- error 22034: more than one SQL/JSON item

VALUES (JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[-1 to 0]'), JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[1.9]'), JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[-0.5 to 0.5]'), JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[2e0]'));
-- COL1: 10 COL2: 20 COL3: 10 COL4: 30

-- # A subscript must be one number. The error is 22033 (invalid SQL/JSON
-- # subscript).
VALUES JSON_VALUE(JSON('[10, 20, 30]'), 'lax $["1"]' ERROR ON ERROR);
-- error 22033: invalid SQL/JSON subscript

VALUES JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[$]' ERROR ON ERROR);
-- error 22033: invalid SQL/JSON subscript

VALUES JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[1');
-- error 42601: syntax error: unexpected end at position 8 of SQL/JSON path

-- # vsql doesn't support more than one subscript (Feature T833) yet.
VALUES JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[0, 1]');
-- error 42601: syntax error: unexpected "," at position 8 of SQL/JSON path

-- # "last" can only be in a subscript (Syntax Rules, 6).
VALUES JSON_VALUE(JSON('[10, 20, 30]'), 'lax last');
-- error 42601: syntax error: last must be in a subscript at position 5 of SQL/JSON path

VALUES JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[0] + last');
-- error 42601: syntax error: last must be in a subscript at position 12 of SQL/JSON path

-- # The wildcard array accessor is every element (General Rules, 11.g.ii.4). In
-- # lax mode an item that isn't an array is wrapped in an array.
VALUES JSON_VALUE(JSON('[1, 2]'), 'lax $[*]' ERROR ON ERROR);
-- error 22034: more than one SQL/JSON item

VALUES (JSON_VALUE(JSON('[7]'), 'lax $[*]'), JSON_VALUE(JSON('7'), 'lax $[*]'), JSON_EXISTS(JSON('[]'), 'lax $[*]'));
-- COL1: 7 COL2: 7 COL3: FALSE

VALUES JSON_VALUE(JSON('[7]'), 'lax $[*');
-- error 42601: syntax error: unexpected end at position 8 of SQL/JSON path

-- # Each kind of element can be found in an array.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('[null, true, 1, 100, 1.5, 1e2, "", "s", [], [1], {}, {"a": 1}, false]'));
SELECT JSON_VALUE(j, 'lax $[0]'), JSON_VALUE(j, 'lax $[1]'), JSON_VALUE(j, 'lax $[3]'), JSON_VALUE(j, 'lax $[4]'), JSON_VALUE(j, 'lax $[5]'), JSON_VALUE(j, 'lax $[7]'), JSON_VALUE(j, 'lax $[9][0]'), JSON_VALUE(j, 'lax $[11].a'), JSON_VALUE(j, 'lax $[12]') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: NULL COL2: TRUE COL3: 100 COL4: 1.5 COL5: 1.0E2 COL6: s COL7: 1 COL8: 1 COL9: FALSE

-- # + and - before an operand (General Rules, 11.h). In lax mode an array is
-- # unwrapped. Each item must be a number. The error is 2203B (SQL/JSON number
-- # not found).
VALUES (JSON_VALUE(JSON('[5]'), 'lax -$'), JSON_VALUE(JSON('[5]'), 'lax +$'), JSON_VALUE(JSON('2.50'), 'lax -$'), JSON_VALUE(JSON('2e0'), 'lax -$'), JSON_VALUE(JSON('1'), 'lax - -3'));
-- COL1: -5 COL2: 5 COL3: -2.50 COL4: -2.0E0 COL5: 3

VALUES JSON_VALUE(JSON('[1, "a"]'), 'lax -$' ERROR ON ERROR);
-- error 2203B: SQL/JSON number not found

VALUES JSON_VALUE(JSON('"a"'), 'lax +$' ERROR ON ERROR);
-- error 2203B: SQL/JSON number not found

-- # The arithmetic operators are the same as in SQL (General Rules, 11.i and
-- # 11.j). % is MOD. * has a higher precedence than +, and parentheses change
-- # the order.
VALUES (JSON_VALUE(JSON('1'), 'lax 1 + 2 * 3'), JSON_VALUE(JSON('1'), 'lax (1 + 2) * 3'), JSON_VALUE(JSON('1'), 'lax 10 - 4 - 3'), JSON_VALUE(JSON('1'), 'lax 7 / 2'), JSON_VALUE(JSON('1'), 'lax 7 % 3'), JSON_VALUE(JSON('1'), 'lax -7.5 % 2'));
-- COL1: 7 COL2: 9 COL3: 3 COL4: 3.5000000000000000 COL5: 1 COL6: -1.5

-- # An approximate operand makes the result approximate.
VALUES (JSON_VALUE(JSON('1'), 'lax 1 + 2e0'), JSON_VALUE(JSON('1'), 'lax 1e0 - 3'), JSON_VALUE(JSON('1'), 'lax 2e0 * 3'), JSON_VALUE(JSON('1'), 'lax 7e0 / 2'), JSON_VALUE(JSON('1'), 'lax 7e0 % 2'));
-- COL1: 3.0E0 COL2: -2.0E0 COL3: 6.0E0 COL4: 3.5E0 COL5: 1.0E0

VALUES JSON_VALUE(JSON('1'), 'lax 1 / 0' ERROR ON ERROR);
-- error 22012: division by zero

VALUES JSON_VALUE(JSON('1'), 'lax 1 % 0' ERROR ON ERROR);
-- error 22012: division by zero

VALUES JSON_VALUE(JSON('1'), 'lax 1e308 * 10' ERROR ON ERROR);
-- error 22003: numeric value out of range

-- # Each operand must be one number. The error is 22038 (singleton SQL/JSON
-- # item required). In lax mode the operands of *, / and % are unwrapped, but
-- # the operands of + and - are not.
VALUES (JSON_VALUE(JSON('[3]'), 'lax $ * 2'), JSON_VALUE(JSON('[3]'), 'lax 6 / $'), JSON_VALUE(JSON('[3]'), 'lax $ % 2'));
-- COL1: 6 COL2: 2.0000000000000000 COL3: 1

VALUES JSON_VALUE(JSON('[3]'), 'lax $ + 1' ERROR ON ERROR);
-- error 22038: singleton SQL/JSON item required

VALUES JSON_VALUE(JSON('[3, 4]'), 'lax $ * 2' ERROR ON ERROR);
-- error 22038: singleton SQL/JSON item required

VALUES JSON_VALUE(JSON('{}'), 'lax 1 - $.a' ERROR ON ERROR);
-- error 22038: singleton SQL/JSON item required

VALUES JSON_VALUE(JSON('"3"'), 'lax $ * 2' ERROR ON ERROR);
-- error 22038: singleton SQL/JSON item required

VALUES JSON_VALUE(JSON('1'), 'lax (1 + 2');
-- error 42601: syntax error: unexpected end at position 11 of SQL/JSON path
