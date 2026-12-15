-- # A path starts with its mode, which is lax or strict. Strict mode needs
-- # Feature T831.
VALUES JSON_VALUE(JSON('1'), 'lax $');
-- COL1: 1

/* flags */
VALUES JSON_VALUE(JSON('1'), 'strict $');
-- #flags F641, F661, T801, T821, T831
-- COL1: 1

VALUES JSON_VALUE(JSON('1'), 'strict');
-- error 42601: syntax error: unexpected end at position 7 of SQL/JSON path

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

-- # A named variable must be in the PASSING clause (Syntax Rules, 4). @ can
-- # only be in a filter expression (Syntax Rules, 5).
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

-- # A key can't start with "$", and must be a name or a string. A name
-- # followed by "(" is an item method, so a key with the name of an item
-- # method is still a key without "(".
VALUES JSON_VALUE(JSON('1'), 'lax $.$a');
-- error 42601: syntax error: unexpected "$a" at position 7 of SQL/JSON path

VALUES (JSON_VALUE(JSON('{"size": 3}'), 'lax $.size'), JSON_VALUE(JSON('{"size": 3}'), 'lax $."size"'));
-- COL1: 3 COL2: 3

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

-- # A subscript list has more than one subscript, which needs Feature T833.
-- # The elements are in the order of the subscripts, and an element can be
-- # more than once. Each subscript is evaluated for each array.
/* flags */
VALUES JSON_QUERY(JSON('[10, 20, 30, 40]'), 'lax $[last, 0, 1 to 2, 0]' WITH WRAPPER);
-- #flags F641, F661, T801, T821, T828, T829, T833
-- COL1: [40,10,20,30,10]

VALUES (JSON_QUERY(JSON('[[1, 2], [3, 4, 5]]'), 'lax $[*][0, last]' WITH WRAPPER), JSON_QUERY(JSON('[10, 20]'), 'lax $[5, 1, -1]' WITH WRAPPER));
-- COL1: [1,2,3,5] COL2: [20]

VALUES JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[0,]');
-- error 42601: syntax error: unexpected "]" at position 9 of SQL/JSON path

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

-- # In strict mode, an array isn't unwrapped by a member accessor, and an item
-- # that isn't an object, or has no member with the key, is an error. The
-- # error is 2203A (SQL/JSON member not found).
VALUES (JSON_VALUE(JSON('{"a": 1}'), 'strict $.a'), JSON_VALUE(JSON('[{"a": 1}]'), 'strict $.a'), JSON_EXISTS(JSON('{"a": 1}'), 'strict $.b'));
-- COL1: 1 COL2: NULL COL3: FALSE

VALUES JSON_VALUE(JSON('{"a": 1}'), 'strict $.b' ERROR ON ERROR);
-- error 2203A: SQL/JSON member not found

VALUES JSON_VALUE(JSON('[{"a": 1}]'), 'strict $.a' ERROR ON ERROR);
-- error 2203A: SQL/JSON member not found

-- # In strict mode, an array accessor of an item that isn't an array is an
-- # error. The error is 22039 (SQL/JSON array not found). A subscript that
-- # isn't in the array, or a range that is backwards, is an error too. The
-- # error is 22033 (invalid SQL/JSON subscript).
VALUES (JSON_QUERY(JSON('[1, 2, 3]'), 'strict $[1 to last]' WITH WRAPPER), JSON_QUERY(JSON('[1, 2, 3]'), 'strict $[*]' WITH WRAPPER), JSON_QUERY(JSON('[1, 2, 3]'), 'strict $[2, 0]' WITH WRAPPER));
-- COL1: [2,3] COL2: [1,2,3] COL3: [3,1]

VALUES JSON_VALUE(JSON('{"a": 1}'), 'strict $[0]' ERROR ON ERROR);
-- error 22039: SQL/JSON array not found

VALUES JSON_VALUE(JSON('1'), 'strict $[*]' ERROR ON ERROR);
-- error 22039: SQL/JSON array not found

VALUES JSON_VALUE(JSON('[1, 2, 3]'), 'strict $[3]' ERROR ON ERROR);
-- error 22033: invalid SQL/JSON subscript

VALUES JSON_VALUE(JSON('[1, 2, 3]'), 'strict $[-1]' ERROR ON ERROR);
-- error 22033: invalid SQL/JSON subscript

VALUES JSON_VALUE(JSON('[1, 2, 3]'), 'strict $[2 to 1]' ERROR ON ERROR);
-- error 22033: invalid SQL/JSON subscript

-- # In strict mode, the operand of + or - before an item, and the operands of
-- # *, / and %, aren't unwrapped.
VALUES (JSON_VALUE(JSON('3'), 'strict -$ * 2'), JSON_VALUE(JSON('[3]'), 'strict $[0] % 2'));
-- COL1: -6 COL2: 1

VALUES JSON_VALUE(JSON('[3]'), 'strict -$' ERROR ON ERROR);
-- error 2203B: SQL/JSON number not found

VALUES JSON_VALUE(JSON('[3]'), 'strict $ * 2' ERROR ON ERROR);
-- error 22038: singleton SQL/JSON item required

-- # The wildcard member accessor is the value of each member, and needs
-- # Feature T834 (General Rules, 11.g.ii.2). The order of the members is
-- # implementation-dependent. vsql uses the order of the text, and keeps each
-- # member with the same key. In lax mode, an array is unwrapped, and an item
-- # that isn't an object is skipped.
/* flags */
VALUES JSON_QUERY(JSON('{"b": 1, "a": [2], "b": 3}'), 'lax $.*' WITH WRAPPER);
-- #flags F641, F661, T801, T821, T828, T829, T834
-- COL1: [1,[2],3]

VALUES (JSON_QUERY(JSON('[{"a": 1, "b": 2}, 3, {"c": {"d": 4}}]'), 'lax $.*' WITH WRAPPER), JSON_EXISTS(JSON('{}'), 'lax $.*'), JSON_EXISTS(JSON('{}'), 'strict $.*'), JSON_VALUE(JSON('{"c": {"d": 4}}'), 'lax $.*.d'));
-- COL1: [1,2,{"d":4}] COL2: FALSE COL3: FALSE COL4: 4

-- # In strict mode, the wildcard member accessor of an item that isn't an
-- # object is an error. The error is 2203C (SQL/JSON object not found).
VALUES JSON_QUERY(JSON('[1]'), 'strict $.*' ERROR ON ERROR);
-- error 2203C: SQL/JSON object not found

VALUES JSON_QUERY(JSON('[{"a": 1}]'), 'strict $.*' ERROR ON ERROR);
-- error 2203C: SQL/JSON object not found

-- # A filter expression is each item for which its predicate is True, and
-- # needs Feature T835 (General Rules, 11.g.ii.5). @ is the item that the
-- # predicate tests. In lax mode, an array is unwrapped.
/* flags */
VALUES JSON_EXISTS(JSON('[1, 2]'), 'lax $ ? (@ > 1)');
-- #flags F641, F661, T801, T821, T835
-- COL1: TRUE

CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('[{"n": "a", "p": 5}, {"n": "b", "p": 15}, {"n": "c"}, {"n": "d", "p": "x"}]'));
SELECT JSON_VALUE(j, 'lax $[*] ? (@.p > 10).n'), JSON_VALUE(j, 'lax $ ? (@.p > 10).n'), JSON_EXISTS(j, 'strict $ ? (@.p > 10)'), JSON_QUERY(j, 'strict $[*] ? (@.p == 5)'), JSON_QUERY(j, 'lax $.n ? (@ > "a" && @ < "d")' WITH WRAPPER) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: b COL2: b COL3: FALSE COL4: {"n":"a","p":5} COL5: ["b","c"]

-- # The predicates are exists, the comparisons, starts with, is unknown, !, &&
-- # and || (General Rules, 12). The result of each is True, False or Unknown.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('[{"n": "a", "p": 5}, {"n": "b", "p": 15}, {"n": "c"}, {"n": "d", "p": "x"}]'));
SELECT JSON_QUERY(j, 'lax $[*] ? (exists (@.p)).n' WITH WRAPPER), JSON_QUERY(j, 'lax $[*] ? (@.p < 10 || @.p == "x").n' WITH WRAPPER), JSON_QUERY(j, 'lax $[*] ? (!(@.p > 10)).n' WITH WRAPPER), JSON_QUERY(j, 'lax $[*] ? ((@.p > 10) is unknown).n' WITH WRAPPER) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: ["a","b","d"] COL2: ["a","d"] COL3: ["a","c"] COL4: ["d"]

CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('[{"n": "a", "p": 5}, {"n": "b", "p": 15}, {"n": "c"}, {"n": "d", "p": "x"}]'));
SELECT JSON_QUERY(j, 'lax $[*] ? (@.p > 1 && @.p < 10).n' WITH WRAPPER), JSON_QUERY(j, 'lax $[*] ? ((@.p > 1 && @.n == "d") is unknown).n' WITH WRAPPER), JSON_QUERY(j, 'lax $[*] ? ((@.p > 1 || @.n == "z") is unknown).n' WITH WRAPPER), JSON_QUERY(j, 'lax $[*] ? (!(@.n == "a") && !(@.n == "b") || @.n == "a").n' WITH WRAPPER) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: ["a"] COL2: ["d"] COL3: ["d"] COL4: ["a","c","d"]

-- # exists is False for an empty sequence, and Unknown for an error.
VALUES (JSON_EXISTS(JSON('[{"p": 1}]'), 'lax $ ? (exists (@.p.q))'), JSON_EXISTS(JSON('[{"p": 1}]'), 'strict $[*] ? ((exists (@.p.q)) is unknown)'), JSON_EXISTS(JSON('[{"p": 1}]'), 'lax $[*] ? (exists (@.p))'));
-- COL1: FALSE COL2: TRUE COL3: TRUE

-- # A comparison compares each item on the left with each item on the right.
-- # In lax mode, an array is unwrapped. The SQL/JSON null is only equal to
-- # itself. Numbers, strings and Booleans can each be compared, and strings
-- # are compared by their code points. <> is the same as !=.
VALUES (JSON_QUERY(JSON('[null, 1]'), 'lax $ ? (@ == null)' WITH WRAPPER), JSON_QUERY(JSON('[null, 1]'), 'lax $ ? (@ != null)' WITH WRAPPER), JSON_QUERY(JSON('[null, 1]'), 'lax $ ? (@ <= null)' WITH WRAPPER), JSON_QUERY(JSON('[null, 1]'), 'lax $ ? (null >= @)' WITH WRAPPER), JSON_EXISTS(JSON('[null, 1]'), 'lax $ ? (@ < null || @ > null)'));
-- COL1: [null] COL2: [1] COL3: [null] COL4: [null] COL5: FALSE

VALUES (JSON_QUERY(JSON('["a", "b", "ab", "B", ""]'), 'lax $ ? (@ < "b")' WITH WRAPPER), JSON_QUERY(JSON('[true, false]'), 'lax $ ? (@ > false)' WITH WRAPPER), JSON_QUERY(JSON('[1, 1.0, 2]'), 'lax $ ? (@ == 1e0)' WITH WRAPPER), JSON_QUERY(JSON('[1, 2, 3, 4]'), 'lax $ ? (@ >= 2 && @ <= 3 && @ <> 3)' WITH WRAPPER));
-- COL1: ["a","ab","B",""] COL2: [true] COL3: [1,1.0] COL4: [2]

-- # Items that can't be compared, such as a number and a string, or an array,
-- # make the comparison Unknown, unless another pair of items makes it True in
-- # lax mode. In strict mode, it's Unknown. An error in an operand makes the
-- # comparison Unknown.
VALUES (JSON_EXISTS(JSON('[1]'), 'lax $ ? (@ == "1")'), JSON_EXISTS(JSON('{"a": [1, "x"]}'), 'lax $ ? (@.a == 1)'), JSON_EXISTS(JSON('{"a": [1, "x"]}'), 'strict $ ? (@.a[*] == 1)'), JSON_EXISTS(JSON('{"a": [1]}'), 'strict $ ? ((@.a == 1) is unknown)'), JSON_EXISTS(JSON('[{}]'), 'lax $ ? ((@ == 1) is unknown)'));
-- COL1: FALSE COL2: TRUE COL3: FALSE COL4: TRUE COL5: TRUE

VALUES (JSON_QUERY(JSON('["a", 1]'), 'lax $ ? (@ + 1 > 1)' WITH WRAPPER), JSON_QUERY(JSON('["a", 1]'), 'lax $ ? (1 < @ * 2)' WITH WRAPPER), JSON_QUERY(JSON('[1, 2]'), 'lax $ ? ((@ + 1) > 2)' WITH WRAPPER), JSON_QUERY(JSON('[1, 2]'), 'lax $ ? (((@)) == 1)' WITH WRAPPER));
-- COL1: [1] COL2: [1] COL3: [2] COL4: [1]

VALUES (JSON_QUERY(JSON('[1, 2, 3]'), 'lax $ ? ((@ > 1) && (@ < 3))' WITH WRAPPER), JSON_QUERY(JSON('[1, 2, 3]'), 'lax $ ? (@ > 1e0 && @ < 3e0)' WITH WRAPPER), JSON_QUERY(JSON('[1, 2, 3]'), 'lax $ ? (@ >= 2e0 && 2.5 > @)' WITH WRAPPER));
-- COL1: [2] COL2: [2] COL3: [2]

-- # starts with is True if a string starts with the string on the right, and
-- # needs Feature T836 (General Rules, 12.e). The right side is a string or a
-- # variable.
/* flags */
VALUES JSON_QUERY(JSON('["abc", "xab", "ab", 1, ""]'), 'lax $ ? (@ starts with "ab")' WITH WRAPPER);
-- #flags F641, F661, T801, T821, T828, T829, T835, T836
-- COL1: ["abc","ab"]

VALUES (JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts with $S)' PASSING 'ab' AS s), JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts with $S && @ starts with $S)' PASSING CAST('x' AS CHAR(1)) AS s), JSON_EXISTS(JSON('"abc"'), 'lax $ ? ((@ + 1 starts with "a") is unknown)'), JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts with "")'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: TRUE

-- # A variable after starts with must be a character string without FORMAT
-- # JSON (Syntax Rules, 8). A JSON has an implicit FORMAT JSON, so it can't be
-- # one. If the variable is NULL, the predicate is Unknown.
VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? ((@ starts with $S) is unknown)' PASSING CAST(NULL AS VARCHAR(10)) AS s);
-- COL1: TRUE

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts with $S)' PASSING 1 AS s);
-- error 42804: data type mismatch for $S after starts with: expected a character string but got INTEGER

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts with $S)' PASSING JSON('"a"') AS s);
-- error 42804: data type mismatch for $S after starts with: expected a character string but got JSON

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts with $S)' PASSING '"a"' FORMAT JSON AS s);
-- error 42601: syntax error: $S after starts with cannot have FORMAT JSON

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ == $S)' PASSING 1 AS s);
-- COL1: FALSE

VALUES (JSON_EXISTS(JSON('{"a": ["xy", 1]}'), 'lax $ ? (@.a starts with "x")'), JSON_EXISTS(JSON('{"a": ["xy", 1]}'), 'strict $ ? ((@.a[*] starts with "x") is unknown)'), JSON_EXISTS(JSON('{"a": ["y", 1]}'), 'lax $ ? ((@.a starts with "x") is unknown)'), JSON_EXISTS(JSON('{"a": ["y"]}'), 'lax $ ? (@.a starts with "x")'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: FALSE

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts "a")');
-- error 42601: syntax error: unexpected "a" at position 19 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts with 1)');
-- error 42601: syntax error: unexpected "1" at position 24 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts with $)');
-- error 42601: syntax error: unexpected "$" at position 24 of SQL/JSON path

-- # like_regex is True if a string matches an XQuery regular expression, as
-- # fn:matches does, and needs Feature T837 (General Rules, 12.d). The match
-- # can be at any position of the string. In lax mode, the arrays are
-- # unwrapped. An item that is not a string makes the result Unknown in strict
-- # mode, or if no other item matches.
/* flags */
VALUES JSON_QUERY(JSON('["abc", "xAbXc", "ab", 1, "ABC"]'), 'lax $ ? (@ like_regex "^ab.*c" flag "i")' WITH WRAPPER);
-- #flags F641, F661, T801, T821, T828, T829, T835, T837
-- COL1: ["abc","ABC"]

VALUES (JSON_EXISTS(JSON('"xaby"'), 'lax $ ? (@ like_regex "ab")'), JSON_EXISTS(JSON('"ab"'), 'lax $ ? (@ like_regex "ba")'), JSON_EXISTS(JSON('["x", 1, "ab"]'), 'lax $ ? (@ like_regex "b")'), JSON_EXISTS(JSON('["x", 1]'), 'lax $ ? ((@ like_regex "b") is unknown)'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: TRUE

VALUES (JSON_EXISTS(JSON('["ab", 1]'), 'strict $ ? ((@[*] like_regex "b") is unknown)'), JSON_EXISTS(JSON('["ab"]'), 'strict $ ? ((@ like_regex "b") is unknown)'), JSON_EXISTS(JSON('["ab"]'), 'strict $ ? (@[*] like_regex "b")'), JSON_EXISTS(JSON('{}'), 'strict $ ? ((@.a like_regex "b") is unknown)'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"ab"'), 'lax $ ? (!(@ like_regex "b") || @ like_regex "^a")'), JSON_EXISTS(JSON('["x", true, null]'), 'lax $ ? ((@ like_regex "y") is unknown)'), JSON_EXISTS(JSON('"ab"'), 'lax $ ? (@ like_regex "")'), JSON_EXISTS(JSON('""'), 'lax $ ? (@ like_regex "a")'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: FALSE

-- # The pattern and the flags are strings. The pattern must be an XQuery
-- # regular expression and the flags must be an XQuery option flag, or the path
-- # is a syntax error (Syntax Rules, 7).
VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ like_regex 1)');
-- error 42601: syntax error: unexpected "1" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ like_regex "a" flag i)');
-- error 42601: syntax error: unexpected "i" at position 32 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ like_regex "a" flags "i")');
-- error 42601: syntax error: unexpected "flags" at position 27 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ like_regex "a" flag "iz")');
-- error 42601: syntax error: invalid XQuery option flag: "z" at position 32 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ like_regex "a)")');
-- error 42601: syntax error: invalid XQuery regular expression: unexpected ")" at position 23 of SQL/JSON path

-- # The flags: "s" lets "." match a line terminator, "m" lets "^" and "$" match
-- # at each line, "i" ignores case, "x" removes the white space (but not in a
-- # character class expression) and "q" makes each character match itself. A
-- # flag can be there more than once.
VALUES (JSON_EXISTS(JSON('"a\nb"'), 'lax $ ? (@ like_regex "a.b")'), JSON_EXISTS(JSON('"a\nb"'), 'lax $ ? (@ like_regex "a.b" flag "s")'), JSON_EXISTS(JSON('"a\nb\nc"'), 'lax $ ? (@ like_regex "^b$")'), JSON_EXISTS(JSON('"a\nb\nc"'), 'lax $ ? (@ like_regex "^b$" flag "m")'));
-- COL1: FALSE COL2: TRUE COL3: FALSE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"a\r\nb"'), 'lax $ ? (@ like_regex "a$" flag "m")'), JSON_EXISTS(JSON('"a\r\nb"'), 'lax $ ? (@ like_regex "\\r^" flag "m")'), JSON_EXISTS(JSON('"a\r\nb"'), 'lax $ ? (@ like_regex "$\\n" flag "m")'), JSON_EXISTS(JSON('"a\r\nb"'), 'lax $ ? (@ like_regex "\\n^b" flag "m")'));
-- COL1: TRUE COL2: FALSE COL3: FALSE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"a\nb"'), 'lax $ ? (@ like_regex "a^")'), JSON_EXISTS(JSON('"ab"'), 'lax $ ? (@ like_regex "a^b" flag "m")'), JSON_EXISTS(JSON('"ab"'), 'lax $ ? (@ like_regex "a$b" flag "m")'), JSON_EXISTS(JSON('"a\u2028b"'), 'lax $ ? (@ like_regex "a$" flag "m")'));
-- COL1: FALSE COL2: FALSE COL3: FALSE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"xABCx"'), 'lax $ ? (@ like_regex "abc" flag "i")'), JSON_EXISTS(JSON('"ABC"'), 'lax $ ? (@ like_regex "^[a-c]+$" flag "ii")'), JSON_EXISTS(JSON('"A"'), 'lax $ ? (@ like_regex "[^a]" flag "i")'), JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "\\p{Lu}" flag "i")'));
-- COL1: TRUE COL2: TRUE COL3: FALSE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"ß"'), 'lax $ ? (@ like_regex "SS" flag "i")'), JSON_EXISTS(JSON('"ſ"'), 'lax $ ? (@ like_regex "S" flag "i")'), JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ like_regex "a b  c" flag "x")'), JSON_EXISTS(JSON('" "'), 'lax $ ? (@ like_regex "[ ]" flag "x")'));
-- COL1: FALSE COL2: TRUE COL3: TRUE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"[a"'), 'lax $ ? (@ like_regex "\\[ a" flag "x")'), JSON_EXISTS(JSON('"axb"'), 'lax $ ? (@ like_regex "a.b" flag "q")'), JSON_EXISTS(JSON('"a.b"'), 'lax $ ? (@ like_regex "A.B" flag "qi")'), JSON_EXISTS(JSON('"ab"'), 'lax $ ? (@ like_regex "a b" flag "qxms")'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: FALSE

-- # Branches, groups and quantifiers. A quantifier can be reluctant (with a
-- # "?" after it), which doesn't change whether a string matches.
VALUES (JSON_EXISTS(JSON('"cd"'), 'lax $ ? (@ like_regex "^(ab|cd|)$")'), JSON_EXISTS(JSON('"abab"'), 'lax $ ? (@ like_regex "^(?:ab)+$")'), JSON_EXISTS(JSON('"bbc"'), 'lax $ ? (@ like_regex "^a?b+c*$")'), JSON_EXISTS(JSON('"aa"'), 'lax $ ? (@ like_regex "^a+?a??a*?$")'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"aa"'), 'lax $ ? (@ like_regex "^a{2}$")'), JSON_EXISTS(JSON('"aaa"'), 'lax $ ? (@ like_regex "^a{2}$")'), JSON_EXISTS(JSON('"aaaa"'), 'lax $ ? (@ like_regex "^a{2,}$")'), JSON_EXISTS(JSON('"aaa"'), 'lax $ ? (@ like_regex "^a{1,2}?$")'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: FALSE

VALUES (JSON_EXISTS(JSON('"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaac"'), 'lax $ ? (@ like_regex "^(a*)*b$")'), JSON_EXISTS(JSON('""'), 'lax $ ? (@ like_regex "^(a?){1000000000}$")'), JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "a{99999999999}")'), JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "a{0}b{0,0}")'));
-- COL1: FALSE COL2: TRUE COL3: FALSE COL4: TRUE

-- # A back-reference matches the same characters as a group. The longest number
-- # that is a group before it is the number of the group. A group that didn't
-- # match matches the empty string.
VALUES (JSON_EXISTS(JSON('"aabaa"'), 'lax $ ? (@ like_regex "^(a+)b\\1$")'), JSON_EXISTS(JSON('"aaba"'), 'lax $ ? (@ like_regex "^(a+)b\\1$")'), JSON_EXISTS(JSON('"aa0"'), 'lax $ ? (@ like_regex "^(a)\\10$")'), JSON_EXISTS(JSON('"abcdefghijj"'), 'lax $ ? (@ like_regex "^(a)(b)(c)(d)(e)(f)(g)(h)(i)(j)\\10$")'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"b"'), 'lax $ ? (@ like_regex "^(a)?b\\1$")'), JSON_EXISTS(JSON('"aba"'), 'lax $ ? (@ like_regex "(ab)\\1")'), JSON_EXISTS(JSON('"aA"'), 'lax $ ? (@ like_regex "^(?:x|)(a)\\1$" flag "i")'), JSON_EXISTS(JSON('"aA"'), 'lax $ ? (@ like_regex "^(a)\\1$")'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: FALSE

VALUES JSON_EXISTS(JSON('"aa"'), 'lax $ ? (@ like_regex "(a\\1)")');
-- error 42601: syntax error: invalid XQuery regular expression: back-reference to group 1 that is not before it at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"aa"'), 'lax $ ? (@ like_regex "(a)\\2")');
-- error 42601: syntax error: invalid XQuery regular expression: back-reference to group 2 that is not before it at position 23 of SQL/JSON path

-- # Character class expressions, with ranges, negation and subtraction. A "-"
-- # is a character only at the start or the end.
VALUES (JSON_EXISTS(JSON('"b"'), 'lax $ ? (@ like_regex "^[a-c]$")'), JSON_EXISTS(JSON('"b"'), 'lax $ ? (@ like_regex "^[^a-c]$")'), JSON_EXISTS(JSON('"b"'), 'lax $ ? (@ like_regex "^[a-z-[aeiou]]$")'), JSON_EXISTS(JSON('"e"'), 'lax $ ? (@ like_regex "^[a-z-[aeiou]]$")'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: FALSE

VALUES (JSON_EXISTS(JSON('"-"'), 'lax $ ? (@ like_regex "^[-a]$")'), JSON_EXISTS(JSON('"-"'), 'lax $ ? (@ like_regex "^[a-]$")'), JSON_EXISTS(JSON('"]"'), 'lax $ ? (@ like_regex "^[\\]\\-]$")'), JSON_EXISTS(JSON('"\r"'), 'lax $ ? (@ like_regex "^[\\n-\\r]$")'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"5"'), 'lax $ ? (@ like_regex "^[x\\d]$")'), JSON_EXISTS(JSON('"$"'), 'lax $ ? (@ like_regex "^[$^.]$")'), JSON_EXISTS(JSON('"^"'), 'lax $ ? (@ like_regex "^[^^]$")'), JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "^[^\\P{Ll}]$")'));
-- COL1: TRUE COL2: TRUE COL3: FALSE COL4: TRUE

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "[]")');
-- error 42601: syntax error: invalid XQuery regular expression: unexpected "]" in a character class expression at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "[a")');
-- error 42601: syntax error: invalid XQuery regular expression: expected "]" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "[a-[b]")');
-- error 42601: syntax error: invalid XQuery regular expression: expected "]" after a subtraction at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "[a[b]]")');
-- error 42601: syntax error: invalid XQuery regular expression: unexpected "[" in a character class expression at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "[z-a]")');
-- error 42601: syntax error: invalid XQuery regular expression: invalid range "z-a" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "[a-b-c]")');
-- error 42601: syntax error: invalid XQuery regular expression: "-" must be escaped in a character class expression at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "[a\\q]")');
-- error 42601: syntax error: invalid XQuery regular expression: invalid escape "\q" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "[a\\")');
-- error 42601: syntax error: invalid XQuery regular expression: "\" at the end at position 23 of SQL/JSON path

-- # Escapes: "\s" is space, tab or a line terminator (where a carriage return
-- # followed by a line feed is one line terminator), "\d" is a decimal digit,
-- # "\w" is a character that isn't a punctuation, a separator or "other", "\i"
-- # and "\c" are the characters of an XML name, and "\p{X}" is a General
-- # Category or a block. The upper case form is each other character.
VALUES (JSON_EXISTS(JSON('"a\r\nb"'), 'lax $ ? (@ like_regex "^a\\sb$")'), JSON_EXISTS(JSON('"a\r\nb"'), 'lax $ ? (@ like_regex "^a\\s\\sb$")'), JSON_EXISTS(JSON('"a\tb"'), 'lax $ ? (@ like_regex "^\\S\\s\\S$")'), JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "a\\s")'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: FALSE

VALUES (JSON_EXISTS(JSON('"\u0663x"'), 'lax $ ? (@ like_regex "^\\d\\D$")'), JSON_EXISTS(JSON('"a1_"'), 'lax $ ? (@ like_regex "^\\w\\w\\W$")'), JSON_EXISTS(JSON('"a-1"'), 'lax $ ? (@ like_regex "^\\i\\c\\c$")'), JSON_EXISTS(JSON('"1 "'), 'lax $ ? (@ like_regex "^\\I\\C$")'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"Ab1"'), 'lax $ ? (@ like_regex "^\\p{Lu}\\p{L}\\P{L}$")'), JSON_EXISTS(JSON('"\u0378"'), 'lax $ ? (@ like_regex "^\\p{Cn}$")'), JSON_EXISTS(JSON('"\u00e9"'), 'lax $ ? (@ like_regex "^\\p{IsLatin-1Supplement}$")'), JSON_EXISTS(JSON('"\u00e9"'), 'lax $ ? (@ like_regex "^\\p{Is latin_1 supplement}\\P{IsBasicLatin}?$")'));
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: TRUE

VALUES (JSON_EXISTS(JSON('"a.b"'), 'lax $ ? (@ like_regex "^a\\.b$")'), JSON_EXISTS(JSON('"a\tb"'), 'lax $ ? (@ like_regex "^a\\tb$")'), JSON_EXISTS(JSON('"\n"'), 'lax $ ? (@ like_regex "^.$")'), JSON_EXISTS(JSON('"\n"'), 'lax $ ? (@ like_regex "^.$" flag "s")'));
-- COL1: TRUE COL2: TRUE COL3: FALSE COL4: TRUE

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "\\q")');
-- error 42601: syntax error: invalid XQuery regular expression: invalid escape "\q" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "a\\")');
-- error 42601: syntax error: invalid XQuery regular expression: "\" at the end at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "\\p")');
-- error 42601: syntax error: invalid XQuery regular expression: expected "{" after "\p" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "\\p{Lu")');
-- error 42601: syntax error: invalid XQuery regular expression: expected "}" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "\\p{Xy}")');
-- error 42601: syntax error: invalid XQuery regular expression: unknown category "Xy" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "\\p{Cs}")');
-- error 42601: syntax error: invalid XQuery regular expression: unknown category "Cs" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "\\p{IsNothing}")');
-- error 42601: syntax error: invalid XQuery regular expression: unknown block "IsNothing" at position 23 of SQL/JSON path

-- # Other errors in the pattern.
VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "(a")');
-- error 42601: syntax error: invalid XQuery regular expression: expected ")" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "(?a)")');
-- error 42601: syntax error: invalid XQuery regular expression: expected ":" after "(?" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "*a")');
-- error 42601: syntax error: invalid XQuery regular expression: unexpected "*" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "a**")');
-- error 42601: syntax error: invalid XQuery regular expression: unexpected "*" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "a}")');
-- error 42601: syntax error: invalid XQuery regular expression: unexpected "}" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "a{2")');
-- error 42601: syntax error: invalid XQuery regular expression: expected "}" at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "a{,2}")');
-- error 42601: syntax error: invalid XQuery regular expression: expected a number in a quantifier at position 23 of SQL/JSON path

VALUES JSON_EXISTS(JSON('"a"'), 'lax $ ? (@ like_regex "a{3,2}")');
-- error 42601: syntax error: invalid XQuery regular expression: 3 is more than 2 in a quantifier at position 23 of SQL/JSON path

-- # A filter can be in a filter, and @ is the item of the innermost filter.
VALUES JSON_QUERY(JSON('[{"a": [1, 2]}, {"a": [0]}]'), 'lax $[*] ? (exists (@.a ? (@ > 1)))' WITH WRAPPER);
-- COL1: [{"a":[1,2]}]

-- # A predicate can only be in a filter, and the comparison operators aren't
-- # associative. Only a predicate in parentheses or exists can be after "!",
-- # and only a predicate in parentheses can be before "is unknown".
VALUES JSON_EXISTS(JSON('1'), 'lax $ ? (');
-- error 42601: syntax error: unexpected end at position 10 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? @ > 1');
-- error 42601: syntax error: unexpected "@" at position 9 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? (@)');
-- error 42601: syntax error: unexpected ")" at position 11 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? (1 < 2 < 3)');
-- error 42601: syntax error: unexpected "<" at position 16 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? (!@ > 1)');
-- error 42601: syntax error: unexpected "@" at position 11 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? ((@ > 1) is known)');
-- error 42601: syntax error: unexpected "known" at position 21 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? ((@ > 1) == 1)');
-- error 42601: syntax error: unexpected ">" at position 13 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? ((@ > 1) starts with "a")');
-- error 42601: syntax error: unexpected ">" at position 13 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? (exists (@)');
-- error 42601: syntax error: unexpected end at position 20 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? (exists == 1)');
-- error 42601: syntax error: unexpected "exists" at position 10 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? (@ > 1) + @');
-- error 42601: syntax error: @ must be in a filter expression at position 19 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? (@ > 1');
-- error 42601: syntax error: unexpected end at position 15 of SQL/JSON path

VALUES JSON_EXISTS(JSON('1'), 'lax $ ? (@ = 1)');
-- error 42601: syntax error: unexpected "=" at position 12 of SQL/JSON path

-- # An item method needs Feature T832 (General Rules, 11.g.ii.6). In lax mode,
-- # an array is unwrapped, except by type() and size().
/* flags */
VALUES JSON_VALUE(JSON('[1, 2]'), 'lax $.size()');
-- #flags F641, F661, T801, T821, T832
-- COL1: 2

VALUES JSON_VALUE(JSON('1'), 'lax $.foo()');
-- error 42601: syntax error: unknown item method foo() at position 7 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax $.size(1)');
-- error 42601: syntax error: unexpected "1" at position 12 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax $.size(');
-- error 42601: syntax error: unexpected end at position 12 of SQL/JSON path

-- # type() is the type of each item.
VALUES (JSON_QUERY(JSON('[null, true, 1, 1e0, "", "a", [], [1], {}, {"a": 1}]'), 'lax $[*].type()' WITH WRAPPER), JSON_VALUE(JSON('[1]'), 'lax $.type()'));
-- COL1: ["null","boolean","number","number","string","string","array","array","object","object"] COL2: array

-- # size() is the number of elements of an array. In lax mode, it's 1 for
-- # another item. In strict mode, it's an error. The error is 22039 (SQL/JSON
-- # array not found).
VALUES (JSON_VALUE(JSON('[1, 2, 3]'), 'lax $.size()'), JSON_VALUE(JSON('[]'), 'strict $.size()'), JSON_VALUE(JSON('{"a": 1}'), 'lax $.size()'), JSON_QUERY(JSON('[[1, 2], 3]'), 'lax $[*].size()' WITH WRAPPER));
-- COL1: 3 COL2: 0 COL3: 1 COL4: [2,1]

VALUES JSON_VALUE(JSON('5'), 'strict $.size()' ERROR ON ERROR);
-- error 22039: SQL/JSON array not found

-- # double() casts a number or a string to DOUBLE PRECISION. Another item is
-- # an error. The error is 22036 (non-numeric SQL/JSON item). An error of the
-- # cast is the error of the path.
VALUES (JSON_VALUE(JSON('"1.5"'), 'lax $.double()'), JSON_VALUE(JSON('2'), 'lax $.double()'), JSON_VALUE(JSON('[1, "2"]'), 'lax $[1].double() * 2'), JSON_QUERY(JSON('[1, "2e0"]'), 'lax $.double()' WITH WRAPPER));
-- COL1: 1.5E0 COL2: 2.0E0 COL3: 4.0E0 COL4: [1.0e0,2.0e0]

VALUES JSON_VALUE(JSON('true'), 'lax $.double()' ERROR ON ERROR);
-- error 22036: non-numeric SQL/JSON item

VALUES JSON_VALUE(JSON('[1]'), 'strict $.double()' ERROR ON ERROR);
-- error 22036: non-numeric SQL/JSON item

VALUES JSON_VALUE(JSON('"abc"'), 'lax $.double()' ERROR ON ERROR);
-- error 22018: invalid character value for cast

-- # ceiling(), floor() and abs() are the same as the SQL functions. The item
-- # must be a number.
VALUES (JSON_VALUE(JSON('1.5'), 'lax $.ceiling()'), JSON_VALUE(JSON('-1.5'), 'lax $.ceiling()'), JSON_VALUE(JSON('1.5'), 'lax $.floor()'), JSON_VALUE(JSON('-1.5'), 'lax $.floor()'), JSON_VALUE(JSON('-1.5'), 'lax $.abs()'), JSON_VALUE(JSON('2'), 'lax $.abs()'));
-- COL1: 2 COL2: -1 COL3: 1 COL4: -2 COL5: 1.5 COL6: 2

VALUES (JSON_VALUE(JSON('-1.5e0'), 'lax $.ceiling()'), JSON_VALUE(JSON('1.5e0'), 'lax $.floor()'), JSON_VALUE(JSON('-2e0'), 'lax $.abs()'), JSON_QUERY(JSON('[-1, 2]'), 'lax $.abs()' WITH WRAPPER));
-- COL1: -1.0E0 COL2: 1.0E0 COL3: 2.0E0 COL4: [1,2]

VALUES JSON_VALUE(JSON('"1"'), 'lax $.abs()' ERROR ON ERROR);
-- error 22036: non-numeric SQL/JSON item

VALUES JSON_VALUE(JSON('null'), 'lax $.floor()' ERROR ON ERROR);
-- error 22036: non-numeric SQL/JSON item

-- # datetime() converts a string to a datetime (General Rules,
-- # 11.g.ii.6.C.VII). Without a template, the string must be a date, a time or
-- # a timestamp, as in a literal. Its type is the type of that literal.
VALUES JSON_QUERY(JSON('["2024-01-02", "12:00:00", "12:00:00+01:00", "2024-01-02 03:04:05", "2024-01-02 03:04:05.5-05:00"]'), 'lax $.datetime().type()' WITH WRAPPER);
-- COL1: ["date","time without time zone","time with time zone","timestamp without time zone","timestamp with time zone"]

VALUES (JSON_VALUE(JSON('"2024-01-02"'), 'lax $.datetime()' RETURNING DATE), JSON_VALUE(JSON('"2024-01-02"'), 'lax $.datetime()'), JSON_VALUE(JSON('"2024-01-02 03:04:05.5-05:00"'), 'lax $.datetime()' RETURNING TIMESTAMP(1) WITH TIME ZONE), JSON_VALUE(JSON('"12:00:00"'), 'lax $.datetime()' RETURNING TIME));
-- COL1: 2024-01-02 COL2: DATE '2024-01-02' COL3: 2024-01-02T03:04:05.5-0500 COL4: 12:00:00

-- # A string that isn't a datetime, or an item that isn't a string, is an
-- # error. The error is 22031 (invalid argument for SQL/JSON datetime
-- # function).
VALUES JSON_VALUE(JSON('"2024-02-30"'), 'lax $.datetime()' ERROR ON ERROR);
-- error 22031: invalid argument for SQL/JSON datetime function

VALUES JSON_VALUE(JSON('"2024-01-02T03:04:05"'), 'lax $.datetime()' ERROR ON ERROR);
-- error 22031: invalid argument for SQL/JSON datetime function

VALUES JSON_VALUE(JSON('20240102'), 'lax $.datetime()' ERROR ON ERROR);
-- error 22031: invalid argument for SQL/JSON datetime function

-- # With a template, the string is converted like a CAST with a FORMAT. The
-- # type is the implicit datetime type of the template (Syntax Rules, 10): a
-- # TIMESTAMP if it has a date and a time, WITH TIME ZONE if it has a time
-- # zone, and the precision is the number of digits of the fraction.
VALUES (JSON_VALUE(JSON('"02/01/2024"'), 'lax $.datetime("DD/MM/YYYY")' RETURNING DATE), JSON_VALUE(JSON('"2024-01-02 03:04:05.123"'), 'lax $.datetime("YYYY-MM-DD HH24:MI:SS.FF3")' RETURNING TIMESTAMP(3)), JSON_VALUE(JSON('"03:04"'), 'lax $.datetime("HH24:MI").type()'), JSON_VALUE(JSON('"03:04 +05:30"'), 'lax $.datetime("HH24:MI TZH:TZM").type()'), JSON_VALUE(JSON('"2024 03 +05"'), 'lax $.datetime("YYYY HH24 TZH").type()'));
-- COL1: 2024-01-02 COL2: 2024-01-02T03:04:05.123 COL3: time without time zone COL4: time with time zone COL5: timestamp with time zone

/* flags */
VALUES JSON_VALUE(JSON('"03:04 +05:30"'), 'lax $.datetime("HH24:MI TZH:TZM")' RETURNING TIME WITH TIME ZONE);
-- #flags F411, F641, F661, T801, T821, T832
-- COL1: 03:04:00+0530

VALUES JSON_VALUE(JSON('"2024-01-02"'), 'lax $.datetime("DD/MM/YYYY")' ERROR ON ERROR);
-- error 22031: invalid argument for SQL/JSON datetime function

VALUES JSON_VALUE(JSON('"x"'), 'lax $.datetime("TZH:TZM")');
-- error 42601: syntax error: invalid datetime template 'TZH:TZM': a template with a time zone must have a time

VALUES JSON_VALUE(JSON('"x"'), 'lax $.datetime("-")');
-- error 42601: syntax error: invalid datetime template '-': a template of datetime() must have a date or a time

VALUES JSON_VALUE(JSON('"x"'), 'lax $.datetime("YYYY-MM-DD HH24:MI:SS.FF9")');
-- error 42601: syntax error: TIMESTAMP(9): cannot have precision greater than 6

-- # Two datetimes can be compared if they have the same fields. Thus a DATE
-- # can't be compared with a TIMESTAMP. A datetime with a time zone is
-- # compared in UTC.
VALUES (JSON_QUERY(JSON('["2024-01-02", "2023-05-06"]'), 'lax $[*] ? (@.datetime() > "2024-01-01".datetime())' WITH WRAPPER), JSON_EXISTS(JSON('"2024-01-02"'), 'lax $ ? ((@.datetime() == "2024-01-02 00:00:00".datetime()) is unknown)'), JSON_EXISTS(JSON('"12:00:00+01:00"'), 'lax $ ? (@.datetime() == "11:00:00+00:00".datetime())'), JSON_EXISTS(JSON('"2024-01-02"'), 'lax $ ? ((@.datetime() == "2024-01-02") is unknown)'));
-- COL1: ["2024-01-02"] COL2: TRUE COL3: TRUE COL4: TRUE

-- # A datetime in PASSING is an SQL/JSON datetime (General Rules, 11.b.i.2.A).
-- # An interval is still cast to a character string.
VALUES (JSON_VALUE(JSON('1'), 'lax $D.type()' PASSING DATE '2024-01-02' AS d), JSON_EXISTS(JSON('"2024-01-03"'), 'lax $ ? (@.datetime() > $D)' PASSING DATE '2024-01-02' AS d), JSON_VALUE(JSON('1'), 'lax $T' PASSING TIMESTAMP '2024-01-02 03:04:05' AS t RETURNING TIMESTAMP(0)), JSON_VALUE(JSON('1'), 'lax $I.type()' PASSING INTERVAL '1' DAY AS i));
-- COL1: date COL2: TRUE COL3: 2024-01-02T03:04:05 COL4: string

-- # A datetime can be in a JSON value (9.44, General Rules, 4.c). It's shown
-- # as a string, and is still a datetime in a path.
VALUES (JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()'), JSON_QUERY(JSON('["2024-01-02", "12:00:00+01:00", "2024-01-02 03:04:05.5"]'), 'lax $[*].datetime()' WITH WRAPPER), JSON_VALUE(JSON_QUERY(JSON('"2024-01-02 03:04:05"'), 'lax $.datetime()'), 'lax $.type()'), JSON_VALUE(JSON_QUERY(JSON('["x", "12:00:00+01:00"]'), 'lax $[1].datetime()' WITH WRAPPER), 'lax $[0]' RETURNING TIME WITH TIME ZONE));
-- COL1: "2024-01-02" COL2: ["2024-01-02","12:00:00+0100","2024-01-02T03:04:05.5"] COL3: timestamp without time zone COL4: 12:00:00+0100

-- # The example of a datetime in a JSON value in docs/json.rst.
VALUES JSON_VALUE(JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()'), 'lax $.type()');
-- COL1: date

-- # A datetime can't be serialized as JSON text (9.43, General Rules,
-- # 2.a.ii.2), also when it's in an array. The error is 22032 (invalid JSON
-- # text).
VALUES JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()' RETURNING VARCHAR(20) ERROR ON ERROR);
-- error 22032: invalid JSON text: an SQL/JSON datetime cannot be in JSON text

VALUES JSON_QUERY(JSON_QUERY(JSON('["2024-01-02"]'), 'lax $[*].datetime()' WITH WRAPPER), 'lax $' RETURNING VARCHAR(20) ERROR ON ERROR);
-- error 22032: invalid JSON text: an SQL/JSON datetime cannot be in JSON text

VALUES JSON_QUERY(JSON_QUERY(JSON('["2024-01-02"]'), 'lax $[*].datetime()' WITH WRAPPER), 'lax $' RETURNING VARCHAR(20) NULL ON ERROR);
-- COL1: NULL

-- # A JSON value with a datetime is kept in a table, also when it's a large
-- # value. The first one changes the file format (see docs/file-format.rst).
CREATE TABLE json_datetimes (id INT, j JSON);
INSERT INTO json_datetimes (id, j) VALUES (1, JSON('[1]'));
INSERT INTO json_datetimes (id, j) VALUES (2, NULL);
INSERT INTO json_datetimes (id, j) VALUES (3, JSON_QUERY(JSON('["2024-01-02", "12:00:00+01:00", "x"]'), 'lax $[0 to 1].datetime()' WITH WRAPPER));
INSERT INTO json_datetimes (id, j) VALUES (4, JSON_QUERY(JSON('"2024-01-02 03:04:05.123-05:00"'), 'lax $.datetime()'));
INSERT INTO json_datetimes (id, j) VALUES (5, JSON_QUERY(JSON('["2024-01-02"]'), 'lax $[0].datetime()' WITH WRAPPER));
UPDATE json_datetimes SET j = JSON_QUERY(j, 'lax $[*]' WITH WRAPPER) WHERE id = 3;
SELECT id, j, JSON_VALUE(j, 'lax $[0].type()') AS t FROM json_datetimes;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: UPDATE 1
-- ID: 1 J: [1] T: number
-- ID: 2 J: NULL T: NULL
-- ID: 3 J: ["2024-01-02","12:00:00+0100"] T: date
-- ID: 4 J: "2024-01-02T03:04:05.123-0500" T: timestamp with time zone
-- ID: 5 J: ["2024-01-02"] T: date

CREATE TABLE json_datetimes (id INT, j JSON);
INSERT INTO json_datetimes (id, j) VALUES (1, JSON_QUERY(JSON('[' || REPEAT('"2024-01-02", ', 200) || '"2024-01-03"]'), 'lax $[*].datetime()' WITH WRAPPER));
UPDATE json_datetimes SET id = 2;
SELECT id, JSON_VALUE(j, 'lax $.size()') AS n, JSON_VALUE(j, 'lax $[200]' RETURNING DATE) AS d FROM json_datetimes;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: UPDATE 1
-- ID: 2 N: 201 D: 2024-01-03

VALUES JSON_VALUE(JSON('"2024-01-02"'), 'lax $.datetime()' RETURNING INTEGER ERROR ON ERROR);
-- error 2203G: SQL/JSON item cannot be cast to target type

-- # keyvalue() is an object for each member of an object, with the key, the
-- # value and an id of the object (General Rules, 11.g.ii.6.C.VIII). The
-- # members are in the order of the text, and a key can be more than once.
VALUES (JSON_QUERY(JSON('{"a": 1, "b": [2], "a": null}'), 'lax $.keyvalue()' WITH WRAPPER), JSON_QUERY(JSON('[{"x": 1}, {"y": 2}]'), 'lax $.keyvalue().key' WITH WRAPPER), JSON_EXISTS(JSON('{}'), 'lax $.keyvalue()'));
-- COL1: [{"key":"a","value":1,"id":0},{"key":"b","value":[2],"id":0},{"key":"a","value":null,"id":0}] COL2: ["x","y"] COL3: FALSE

-- # id is the position of the object in the context item. For an object in a
-- # variable, it's 10000000000 times the position of the variable in PASSING,
-- # plus the position in the variable. For an object that keyvalue() made,
-- # it's after the ids of the variables.
VALUES (JSON_QUERY(JSON('[{"x": 1}, {"y": 2}]'), 'lax $.keyvalue().id' WITH WRAPPER), JSON_QUERY(JSON('1'), 'lax $W.keyvalue().id' PASSING 1 AS v, JSON('{"c": {"d": 1}}') AS w WITH WRAPPER), JSON_QUERY(JSON('1'), 'lax $W.c.keyvalue().id' PASSING JSON('{"c": {"d": 1}}') AS w WITH WRAPPER), JSON_QUERY(JSON('[{"a": 1}, {"b": 2}]'), 'lax $.keyvalue().keyvalue().id' WITH WRAPPER));
-- COL1: [17,36] COL2: [20000000000] COL3: [10000000018] COL4: [10000000000,10000000000,10000000000,10000000001,10000000001,10000000001]

-- # keyvalue() of an item that isn't an object is an error. The error is 2203C
-- # (SQL/JSON object not found).
VALUES JSON_QUERY(JSON('[1]'), 'lax $.keyvalue()' ERROR ON ERROR);
-- error 2203C: SQL/JSON object not found

-- # The example of datetime() with a template and a variable in docs/json.rst.
VALUES JSON_QUERY(JSON('["02/01/2024", "06/05/2023"]'), 'lax $[*] ? (@.datetime("DD/MM/YYYY") > $D)' PASSING DATE '2024-01-01' AS d WITH WRAPPER);
-- COL1: ["02/01/2024"]

-- # bigint(), integer(), decimal() and number() cast a number or a string to
-- # BIGINT, INTEGER, DECIMAL or NUMERIC (General Rules, 11.g.ii.6.C.IX and
-- # 11.g.ii.6.C.XII to 11.g.ii.6.C.XIV). The type of number() is
-- # implementation-defined, and is DECFLOAT(34). A DECIMAL without a precision
-- # has a scale of 0, as in a CAST.
VALUES (JSON_VALUE(JSON('"123"'), 'lax $.bigint()'), JSON_VALUE(JSON('1.6'), 'lax $.integer()'), JSON_VALUE(JSON('" 12.345 "'), 'lax $.decimal(4, 2)'), JSON_VALUE(JSON('"1.25"'), 'lax $.decimal()'), JSON_QUERY(JSON('[1.5, "2"]'), 'lax $.integer()' WITH WRAPPER), JSON_VALUE(JSON('"1.5"'), 'lax $.number().type()'));
-- COL1: 123 COL2: 1 COL3: 12.34 COL4: 1 COL5: [1,2] COL6: number

VALUES JSON_QUERY(JSON('[1.5e0, "1.25", 7, "1e40"]'), 'lax $.number()' WITH WRAPPER);
-- COL1: [1.5,1.25,7,1e+40]

/* flags */
VALUES (JSON_VALUE(JSON('1'), 'lax $.bigint()'), JSON_VALUE(JSON('1'), 'lax $.integer()'), JSON_VALUE(JSON('1'), 'lax $.number()'), JSON_VALUE(JSON('1'), 'lax $.decimal()'));
-- #flags F641, F661, T071, T801, T821, T832, T865, T868, T870, T871
-- COL1: 1 COL2: 1 COL3: 1 COL4: 1

/* flags */
VALUES JSON_VALUE(JSON('1'), 'lax $.decimal(5)');
-- #flags F641, F661, T801, T821, T832, T868, T869
-- COL1: 1

VALUES JSON_VALUE(JSON('true'), 'lax $.bigint()' ERROR ON ERROR);
-- error 22036: non-numeric SQL/JSON item

VALUES JSON_VALUE(JSON('"abc"'), 'lax $.integer()' ERROR ON ERROR);
-- error 22018: invalid character value for cast

VALUES JSON_VALUE(JSON('1e20'), 'lax $.bigint()' ERROR ON ERROR);
-- error 22003: numeric value out of range

VALUES JSON_VALUE(JSON('123.4'), 'lax $.decimal(3, 1)' ERROR ON ERROR);
-- error 22003: numeric value out of range

VALUES JSON_VALUE(JSON('1'), 'lax $.decimal(0)');
-- error 42601: syntax error: DECIMAL precision must be greater than 0

VALUES JSON_VALUE(JSON('1'), 'lax $.decimal(2, 3)');
-- error 42601: syntax error: DECIMAL scale (3) must not be greater than precision (2)

VALUES JSON_VALUE(JSON('1'), 'lax $.decimal(1001)');
-- error 42601: syntax error: DECIMAL precision must not be greater than 1000

VALUES JSON_VALUE(JSON('1'), 'lax $.decimal(1.5)');
-- error 42601: syntax error: unexpected "1.5" at position 15 of SQL/JSON path

VALUES JSON_VALUE(JSON('1'), 'lax $.decimal(1, )');
-- error 42601: syntax error: unexpected ")" at position 18 of SQL/JSON path

-- # boolean() casts a Boolean or a string to BOOLEAN (General Rules,
-- # 11.g.ii.6.C.X). Another item is an error. The error is 2202V (non-Boolean
-- # SQL/JSON item).
VALUES (JSON_VALUE(JSON('true'), 'lax $.boolean()'), JSON_VALUE(JSON('"false"'), 'lax $.boolean()'), JSON_VALUE(JSON('"true"'), 'lax $.boolean().type()'));
-- COL1: TRUE COL2: FALSE COL3: boolean

/* flags */
VALUES JSON_VALUE(JSON('true'), 'lax $.boolean()');
-- #flags F641, F661, T031, T801, T821, T832, T866
-- COL1: TRUE

VALUES JSON_VALUE(JSON('1'), 'lax $.boolean()' ERROR ON ERROR);
-- error 2202V: non-boolean SQL/JSON item

VALUES JSON_VALUE(JSON('"yes"'), 'lax $.boolean()' ERROR ON ERROR);
-- error 22018: invalid character value for cast

-- # string() casts a string, a number or a Boolean to a character string
-- # (General Rules, 11.g.ii.6.C.XV). The maximum length is
-- # implementation-defined, and is the same as JSON_VALUE. Another item is an
-- # error. The error is 2202X (non-string SQL/JSON item).
VALUES (JSON_VALUE(JSON('1.5'), 'lax $.string()'), JSON_VALUE(JSON('true'), 'lax $.string()'), JSON_VALUE(JSON('2e0'), 'lax $.string()'), JSON_QUERY(JSON('[1, "a", false]'), 'lax $.string()' WITH WRAPPER));
-- COL1: 1.5 COL2: TRUE COL3: 2.0E0 COL4: ["1","a","FALSE"]

/* flags */
VALUES JSON_VALUE(JSON('1'), 'lax $.string()');
-- #flags F641, F661, T801, T821, T832, T872
-- COL1: 1

VALUES JSON_VALUE(JSON('[1]'), 'strict $.string()' ERROR ON ERROR);
-- error 2202X: non-string SQL/JSON item

VALUES JSON_VALUE(JSON('null'), 'lax $.string()' ERROR ON ERROR);
-- error 2202X: non-string SQL/JSON item

-- # date(), time(), time_tz(), timestamp() and timestamp_tz() cast a string to
-- # a datetime (General Rules, 11.g.ii.6.C.XI and 11.g.ii.6.C.XVI to
-- # 11.g.ii.6.C.XIX). Without a precision, a time has a precision of 0 and a
-- # timestamp has a precision of 6, as in a CAST.
VALUES (JSON_VALUE(JSON('"2024-01-02"'), 'lax $.date()' RETURNING DATE), JSON_VALUE(JSON('"12:34:56.789"'), 'lax $.time()' RETURNING TIME(3)), JSON_VALUE(JSON('"12:34:56.789"'), 'lax $.time(2)' RETURNING TIME(3)), JSON_VALUE(JSON('"12:34:56+05:30"'), 'lax $.time_tz()' RETURNING TIME WITH TIME ZONE), JSON_VALUE(JSON('"2024-01-02 03:04:05.123456"'), 'lax $.timestamp()' RETURNING TIMESTAMP(6)), JSON_VALUE(JSON('"2024-01-02 03:04:05.5"'), 'lax $.timestamp(0)' RETURNING TIMESTAMP(6)), JSON_VALUE(JSON('"2024-01-02 03:04:05-05:00"'), 'lax $.timestamp_tz(0)' RETURNING TIMESTAMP(0) WITH TIME ZONE));
-- COL1: 2024-01-02 COL2: 12:34:56.000 COL3: 12:34:56.780 COL4: 12:34:56+0530 COL5: 2024-01-02T03:04:05.123456 COL6: 2024-01-02T03:04:05.000000 COL7: 2024-01-02T03:04:05-0500

VALUES (JSON_VALUE(JSON('"2024-01-02"'), 'lax $.date().type()'), JSON_VALUE(JSON('"12:00:00"'), 'lax $.time().type()'), JSON_VALUE(JSON('"12:00:00+01:00"'), 'lax $.time_tz().type()'), JSON_VALUE(JSON('"2024-01-02 03:04:05"'), 'lax $.timestamp().type()'), JSON_VALUE(JSON('"2024-01-02 03:04:05+01:00"'), 'lax $.timestamp_tz().type()'));
-- COL1: date COL2: time without time zone COL3: time with time zone COL4: timestamp without time zone COL5: timestamp with time zone

-- # A datetime that a method makes can be compared.
VALUES JSON_QUERY(JSON('["2024-01-02", "2023-05-06"]'), 'lax $[*] ? (@.date() > $D)' PASSING DATE '2024-01-01' AS d WITH WRAPPER);
-- COL1: ["2024-01-02"]

/* flags */
VALUES JSON_VALUE(JSON('"2024-01-02"'), 'lax $.date()' RETURNING DATE);
-- #flags F641, F661, T801, T821, T832, T867
-- COL1: 2024-01-02

/* flags */
VALUES JSON_VALUE(JSON('"12:00:00"'), 'lax $.time(0)' RETURNING TIME);
-- #flags F641, F661, T801, T821, T832, T873, T875
-- COL1: 12:00:00

/* flags */
VALUES JSON_VALUE(JSON('"12:00:00"'), 'lax $.time(3)' RETURNING TIME);
-- #flags F555, F641, F661, T801, T821, T832, T873, T875
-- COL1: 12:00:00

/* flags */
VALUES JSON_VALUE(JSON('"12:00:00+01:00"'), 'lax $.time_tz()' RETURNING TIME WITH TIME ZONE);
-- #flags F411, F641, F661, T801, T821, T832, T874
-- COL1: 12:00:00+0100

/* flags */
VALUES JSON_VALUE(JSON('"2024-01-02 03:04:05"'), 'lax $.timestamp(6)' RETURNING TIMESTAMP);
-- #flags F641, F661, T801, T821, T832, T876, T878
-- COL1: 2024-01-02T03:04:05.000000

/* flags */
VALUES JSON_VALUE(JSON('"2024-01-02 03:04:05"'), 'lax $.timestamp(3)' RETURNING TIMESTAMP);
-- #flags F555, F641, F661, T801, T821, T832, T876, T878
-- COL1: 2024-01-02T03:04:05.000000

/* flags */
VALUES JSON_VALUE(JSON('"2024-01-02 03:04:05+01:00"'), 'lax $.timestamp_tz()' RETURNING TIMESTAMP WITH TIME ZONE);
-- #flags F411, F641, F661, T801, T821, T832, T877
-- COL1: 2024-01-02T03:04:05.000000+0100

VALUES JSON_VALUE(JSON('1'), 'lax $.date()' ERROR ON ERROR);
-- error 2202W: non-date SQL/JSON item

VALUES JSON_VALUE(JSON('"2024-01-02"'), 'lax $.datetime().date()' ERROR ON ERROR);
-- error 2202W: non-date SQL/JSON item

VALUES JSON_VALUE(JSON('"2024-02-30"'), 'lax $.date()' ERROR ON ERROR);
-- error 22007: invalid datetime format

VALUES JSON_VALUE(JSON('1'), 'lax $.time()' ERROR ON ERROR);
-- error 2202Y: non-time SQL/JSON item

VALUES JSON_VALUE(JSON('true'), 'lax $.time_tz()' ERROR ON ERROR);
-- error 2202Y: non-time SQL/JSON item

-- # time_tz() and timestamp_tz() accept a number, but a number can't be cast
-- # to a datetime.
VALUES JSON_VALUE(JSON('1'), 'lax $.time_tz()' ERROR ON ERROR);
-- error 42846: cannot coerce NUMERIC(1) to TIME(0) WITH TIME ZONE

VALUES JSON_VALUE(JSON('1'), 'lax $.timestamp()' ERROR ON ERROR);
-- error 2202Z: non-timestamp SQL/JSON item

VALUES JSON_VALUE(JSON('true'), 'lax $.timestamp_tz()' ERROR ON ERROR);
-- error 2202Z: non-timestamp SQL/JSON item

VALUES JSON_VALUE(JSON('1'), 'lax $.timestamp_tz()' ERROR ON ERROR);
-- error 42846: cannot coerce NUMERIC(1) to TIMESTAMP(6) WITH TIME ZONE

VALUES JSON_VALUE(JSON('"x"'), 'lax $.time(7)');
-- error 42601: syntax error: TIME(7): cannot have precision greater than 6

VALUES JSON_VALUE(JSON('"x"'), 'lax $.timestamp_tz(7)');
-- error 42601: syntax error: TIMESTAMP(7): cannot have precision greater than 6

-- # The example of a method that casts an item in docs/json.rst.
VALUES JSON_VALUE(JSON('{"n": "12.345"}'), 'lax $.n.decimal(4, 2) * 2');
-- COL1: 24.68
