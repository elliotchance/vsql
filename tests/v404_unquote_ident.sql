-- # UNQUOTE_IDENT is a vsql extension (V404-29) that is the opposite of
-- # QUOTE_IDENT: it's the name of one part of an identifier, without the quotes.

-- # A name in double quotes keeps its case, and each "" is one ". A name
-- # without quotes is in upper case, as in SQL.
VALUES ROW(UNQUOTE_IDENT('"Order Details"'), UNQUOTE_IDENT('"a""b"'), UNQUOTE_IDENT('foo'), UNQUOTE_IDENT('Straße'));
-- COL1: Order Details COL2: a"b COL3: FOO COL4: STRASSE

-- # It gives back the name that QUOTE_IDENT quoted.
VALUES UNQUOTE_IDENT(QUOTE_IDENT('a "b".c'));
-- COL1: a "b".c

-- # An identifier chain has a period between its parts. The default is the
-- # first part, and the second argument is the position of the part, from 1.
VALUES ROW(UNQUOTE_IDENT('"PUBLIC"."my table".x'), UNQUOTE_IDENT('"PUBLIC"."my table".x', 1), UNQUOTE_IDENT('"PUBLIC"."my table".x', 2), UNQUOTE_IDENT('"PUBLIC"."my table".x', 3));
-- COL1: PUBLIC COL2: PUBLIC COL3: my table COL4: X

-- # A negative position is from the end.
VALUES ROW(UNQUOTE_IDENT('"PUBLIC"."my table".x', -1), UNQUOTE_IDENT('"PUBLIC"."my table".x', -2), UNQUOTE_IDENT('"PUBLIC"."my table".x', -3));
-- COL1: X COL2: my table COL3: PUBLIC

-- # A period in double quotes doesn't split the name.
VALUES ROW(UNQUOTE_IDENT('"a.b"."c.d"'), UNQUOTE_IDENT('"a.b"."c.d"', 2), UNQUOTE_IDENT('"a.b"."c.d"', 3) IS NULL);
-- COL1: a.b COL2: c.d COL3: TRUE

-- # A part that doesn't exist is NULL, and so is a NULL argument.
VALUES ROW(UNQUOTE_IDENT('a.b', 3), UNQUOTE_IDENT('a.b', -3), UNQUOTE_IDENT(CAST(NULL AS VARCHAR(10))), UNQUOTE_IDENT('a.b', CAST(NULL AS INT)));
-- COL1: NULL COL2: NULL COL3: NULL COL4: NULL

-- # The position can't be 0.
VALUES UNQUOTE_IDENT('a.b', 0);
-- error 22023: invalid parameter value: UNQUOTE_IDENT: position must not be zero

-- # Text that isn't an identifier is an error.
VALUES UNQUOTE_IDENT('');
VALUES UNQUOTE_IDENT('a..b');
VALUES UNQUOTE_IDENT('a.');
VALUES UNQUOTE_IDENT('""');
VALUES UNQUOTE_IDENT('"a');
VALUES UNQUOTE_IDENT('"a"b');
VALUES UNQUOTE_IDENT('my table');
VALUES UNQUOTE_IDENT('a"b');
-- error 22023: invalid parameter value: UNQUOTE_IDENT: an identifier can't be empty
-- error 22023: invalid parameter value: UNQUOTE_IDENT: an identifier can't be empty
-- error 22023: invalid parameter value: UNQUOTE_IDENT: an identifier can't be empty
-- error 22023: invalid parameter value: UNQUOTE_IDENT: an identifier can't be empty
-- error 22023: invalid parameter value: UNQUOTE_IDENT: a double quote is not closed: "a
-- error 22023: invalid parameter value: UNQUOTE_IDENT: there must be a period between two identifiers: "a"b
-- error 22023: invalid parameter value: UNQUOTE_IDENT: a name with a space or a double quote must be in double quotes: my table
-- error 22023: invalid parameter value: UNQUOTE_IDENT: a name with a space or a double quote must be in double quotes: a"b

-- # It's a routine of the VSQL schema.
VALUES VSQL.UNQUOTE_IDENT('"a"."b"', 2);
-- COL1: b

-- # The flagger.
/* flags */
VALUES UNQUOTE_IDENT('"a"."b"', -1);
-- #flags F641, F661, V404-29
-- COL1: b
