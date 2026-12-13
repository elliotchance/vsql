-- # F271 Compound character literals: the parts of a character string literal
-- # that only have a separator with a new line between them are one literal
-- # (Part 2, 5.3, Syntax Rules, 1 and 7). A compound literal needs F271
-- # (Conformance Rules, 6).
/* flags */
VALUES 'Hello, '
  'World';
-- #flags F271, F641, F661
-- COL1: Hello, World

/* types */
VALUES 'ab'
'cd';
-- COL1: abcd (CHARACTER(4))

-- # A literal can have more than two parts, and a part can be empty.
VALUES 'a'
''
  'b'

  'c';
-- COL1: abc

VALUES CHAR_LENGTH(''
'');
-- COL1: 0

-- # A doubled quote is one quote, in any part.
VALUES 'it'''
's';
VALUES 'it'
'''s';
-- COL1: it's
-- COL1: it's

-- # The separator can have other white space and comments. A comment is the
-- # same as a new line (5.2, Syntax Rules, 12).
VALUES 'a'
	'b';
VALUES 'a' -- a comment
'b';
VALUES 'a' /* a comment */ 'b';
-- COL1: ab
-- COL1: ab
-- COL1: ab

-- # A compound literal is one value wherever a literal can be.
VALUES 'a'
'b' = 'ab';
VALUES 'abc' LIKE 'a'
'%';
VALUES 'a'
'b' || 'c';
-- COL1: TRUE
-- COL1: TRUE
-- COL1: abc

-- # A national character string literal can have more than one part. Only the
-- # first part has the N.
VALUES N'a'
'b';
-- COL1: ab

VALUES N'a'
N'b';
-- error 42601: syntax error: unexpected string at line 2, column 1 near "N'b'"; hint: is a "," missing before N'b'?

-- # Without a new line in the separator, the parts are two literals, which is a
-- # syntax error.
VALUES 'a' 'b';
-- error 42601: syntax error: unexpected string at line 1, column 12 near "VALUES 'a' 'b'"; hint: is a "," missing before 'b'?

-- # A binary string literal is not a part of a character string literal.
VALUES 'a'
X'00';
-- error 42601: syntax error: unexpected binary string at line 2, column 1 near "X'00'"
