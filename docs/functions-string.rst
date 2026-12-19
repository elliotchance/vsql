String Functions
================

.. contents::
   :local:
   :depth: 1

String functions accept a ``CHARACTER`` or ``CHARACTER VARYING`` (see
:doc:`text`), or a binary string (see :doc:`binary`) when the function says
so. A ``CHARACTER(n)`` value always has ``n`` characters, so its
padding spaces are counted and searched like any other character.

Lengths and positions are counted in characters, where a multibyte character
(such as ``😊``) counts as one, unless the function says otherwise. The first
character is at position 1.

BTRIM
^^^^^

.. code-block:: text

  BTRIM(STRING [, CHARACTERS ])

.. code-block:: sql

   BTRIM(CHARACTER VARYING(n), CHARACTER VARYING) CHARACTER VARYING(n)

Removes any of the ``CHARACTERS`` from both ends of ``STRING``. Unlike ``TRIM``,
``CHARACTERS`` can be any number of characters, and each one is removed
wherever it is in that part of the string. If it isn't provided, it's a space.
The result is a ``CHARACTER VARYING`` with the maximum length of ``STRING``.

`LTRIM`_ and `RTRIM`_ work the same way, but only remove characters from the
start or the end.

**Examples**

.. code-block:: sql

  VALUES BTRIM('  hello  ') || '|';
  -- COL1: hello|

  VALUES BTRIM('xyxhelloyx', 'xy');
  -- COL1: hello

**Compatibility**

- **SQL standard:** T056 (multi-character TRIM functions).
- **Other databases:** ``BTRIM`` in PostgreSQL.

CHAR_LENGTH
^^^^^^^^^^^

.. code-block:: text

   CHAR_LENGTH(STRING [ USING { CHARACTERS | OCTETS } ])

.. code-block:: sql

   CHAR_LENGTH(CHARACTER VARYING) INTEGER
   CHAR_LENGTH(CHARACTER LARGE OBJECT) INTEGER

Returns the number of characters (a multibyte character is counted as a single
character). The length of an empty string is 0, and the length of a
``CHARACTER(n)`` is ``n``, including the padding.

``USING CHARACTERS`` is the default. ``USING OCTETS`` counts the bytes of the
UTF-8 instead, like ``OCTET_LENGTH``.

**Examples**

.. code-block:: sql

  VALUES CHAR_LENGTH('😊£');
  -- COL1: 2

  VALUES CHAR_LENGTH(CAST('ab' AS CHARACTER(5)));
  -- COL1: 5

  VALUES CHAR_LENGTH('😊£' USING OCTETS);
  -- COL1: 6

**Compatibility**

- **SQL standard:** Core SQL (E021-04), including ``USING``.
- **Other databases:**

  - PostgreSQL: ``CHAR_LENGTH``, ``CHARACTER_LENGTH`` or ``LENGTH``, which don't
    count the padding of a ``CHARACTER``. None of them have ``USING``.
  - MySQL: ``CHAR_LENGTH`` or ``CHARACTER_LENGTH`` (``LENGTH`` is in bytes).
  - SQLite and Oracle: ``LENGTH``. vsql has ``LENGTH`` too, see `LENGTH`_.
  - SQL Server: ``LEN``, which doesn't count spaces at the end.

CHARACTER_LENGTH
^^^^^^^^^^^^^^^^

.. code-block:: sql

   CHARACTER_LENGTH(CHARACTER VARYING) INTEGER

``CHARACTER_LENGTH`` is another name for ``CHAR_LENGTH`` (including
``USING``), see ``CHAR_LENGTH``.

**Compatibility**

- **SQL standard:** Core SQL (E021-04).
- **Other databases:** see ``CHAR_LENGTH``.

CONCAT
^^^^^^

.. code-block:: sql

   CONCAT(variadic ...) CHARACTER VARYING

Joins one or more character strings, in order, leaving out any that are
``NULL``. Unlike ``||``, a ``NULL`` doesn't make the result ``NULL``. If every
argument is ``NULL`` the result is an empty string.

The result is a ``CHARACTER VARYING`` as long as all of the arguments together,
or a ``CHARACTER LARGE OBJECT`` if any argument is one. A ``CHARACTER``
argument keeps its padding, like it does with ``||``. Every argument must be a
character string, so a number has to be ``CAST`` first, and a ``NULL`` has to
be ``CAST`` (such as ``CAST(NULL AS VARCHAR(10))``) as with any function. A
result that's longer than the maximum length of a ``CHARACTER VARYING`` is a
``22001`` error, unless only spaces would be cut from the end.

``CONCAT`` is a vsql extension flagged by ``V404-08`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES CONCAT('My', 'S', 'QL');
  -- COL1: MySQL

  VALUES CONCAT('abc', CAST(NULL AS VARCHAR(10)), 'xy');
  -- COL1: abcxy

  VALUES CONCAT('Total: ', CAST(42 AS VARCHAR(10)));
  -- COL1: Total: 42

**Compatibility**

- **SQL standard:** not standard. The standard ``||`` is ``NULL`` when either
  side is ``NULL``.
- **Other databases:** most have a ``CONCAT``, but they treat ``NULL``
  differently, and some convert other types to text:

  - PostgreSQL, SQL Server and SQLite: the same, a ``NULL`` is left out.
  - MySQL and MariaDB: the result is ``NULL`` if any argument is.
  - Oracle and Db2: only two arguments.

CONCAT_WS
^^^^^^^^^

.. code-block:: sql

   CONCAT_WS(separator CHARACTER VARYING, variadic ...) CHARACTER VARYING

Joins one or more character strings with the separator between them, leaving
out any that are ``NULL`` (and their separator), so there are never two
separators next to each other. If every value is ``NULL`` the result is an
empty string. If the separator is ``NULL``, the result is ``NULL``.

The type of the result, and the arguments it accepts, are the same as
``CONCAT``.

``CONCAT_WS`` is a vsql extension flagged by ``V404-09`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES CONCAT_WS(', ', 'a', 'b', 'c');
  -- COL1: a, b, c

  VALUES CONCAT_WS('-', 'a', CAST(NULL AS VARCHAR(10)), 'c');
  -- COL1: a-c

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - MySQL, MariaDB, PostgreSQL, SQL Server and SQLite: the same.
  - Snowflake: the result is ``NULL`` if any argument is.
  - Oracle, Db2 and BigQuery: no ``CONCAT_WS``.

CONVERT
^^^^^^^

.. code-block:: sql

   CONVERT(string CHARACTER VARYING USING transcoding) CHARACTER VARYING

``CONVERT(STRING USING TRANSCODING)`` converts the encoding (form of use) of
``STRING``. Every character set has the UTF-8 encoding (see
:doc:`create-character-set`), so ``UTF8`` is the only transcoding, and it
doesn't change the string. A transcoding is in the ``INFORMATION_SCHEMA``, so
``INFORMATION_SCHEMA.UTF8`` is the same, and any other schema is an error.

The result is a ``CHARACTER VARYING`` of the maximum length (a ``CHARACTER
LARGE OBJECT`` for one) in ``UTF8``. A ``NULL`` is ``NULL``.

``CONVERT`` is flagged by ``F695`` (see :doc:`sql-flagging`). The SQL standard
only permits it in the select list of a query, but vsql permits it in any
expression.

**Examples**

.. code-block:: sql

  VALUES CONVERT('héllo' USING utf8);
  -- COL1: héllo

**Compatibility**

- **SQL standard:** ``F695``.
- **Other databases:**

  - MySQL and MariaDB: ``CONVERT(x USING utf8mb4)``, and also ``CONVERT(x, type)``
    (see :doc:`compatibility-mysql`).
  - PostgreSQL: ``CONVERT(bytes, from, to)`` converts a ``BYTEA``.
  - SQL Server: ``CONVERT(type, x)`` is a ``CAST``.

ENDS_WITH
^^^^^^^^^

.. code-block:: sql

   ENDS_WITH(string CHARACTER VARYING, suffix CHARACTER VARYING) BOOLEAN
   ENDS_WITH(string BINARY VARYING, suffix BINARY VARYING) BOOLEAN

``TRUE`` if ``STRING`` ends with ``SUFFIX``. It works the same way as
`STARTS_WITH`_, but compares the end of the string.

``ENDS_WITH`` is a vsql extension flagged by ``V404-13`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES ENDS_WITH('report.csv', '.csv');
  -- COL1: TRUE

  VALUES ENDS_WITH(CAST('ab' AS CHARACTER(5)), 'b');
  -- COL1: FALSE

**Compatibility**

- **SQL standard:** not standard. ``LIKE`` works for a constant, but a suffix
  from a column or parameter needs its ``%``, ``_`` and escape characters to be
  escaped, such as with :ref:`LIKE_ESCAPE <functions-quoting-and-escaping:LIKE_ESCAPE>`:
  ``string LIKE '%' || LIKE_ESCAPE(suffix) ESCAPE '\'``.
- **Other databases:**

  - BigQuery and DuckDB: ``ENDS_WITH``.
  - PostgreSQL: no equivalent.
  - Snowflake: ``ENDSWITH``, ClickHouse: ``endsWith``, Spark: ``endswith``.
  - MySQL, SQL Server, Oracle, SQLite and Db2: no equivalent.

FORMAT
^^^^^^

.. code-block:: sql

   FORMAT(template CHARACTER VARYING, variadic ...) CHARACTER VARYING

Returns ``TEMPLATE`` with each specifier replaced by an argument, like
``format()`` in PostgreSQL. The arguments can be of any type. Each specifier
is:

.. code-block:: text

  % [ position $ ] [ - ] [ width | * | * position $ ] type

The ``type`` is one of:

- ``s``: the value as text, the same as vsql shows it. A datetime or interval
  has no keyword (``2026-12-14``, not ``DATE '2026-12-14'``), a binary string
  is its hexadecimal digits and a ``JSON`` is JSON text. ``NULL`` is an empty
  string.
- ``I``: the text of the value as a delimited identifier, like
  ``QUOTE_IDENT``. ``NULL`` is a ``22004`` error (null value not allowed), and
  an empty string is a ``22023`` error.
- ``L``: the value as a literal, like ``QUOTE``, so ``'it''s'``, ``42`` or
  ``DATE '2026-12-14'``. ``NULL`` is the word ``NULL``.

``%%`` is one ``%``. Each specifier uses the next argument, which is the one
after the last argument that was used. A ``position`` (from 1, followed by
``$``) picks an argument instead, so ``%2$s %1$s`` swaps two arguments, and
``%1$s %s`` uses the first and then the second. An argument that's never used
isn't an error.

The ``width`` is the least number of characters. Spaces are added on the left,
or on the right with ``-``. A longer value isn't cut. ``*`` takes the width from
the next argument, and ``*n$`` from argument ``n``. A negative width from an
argument is on the right, and a ``NULL`` width is 0. The width argument must be
an integer or a character string that's an integer.

If ``TEMPLATE`` is ``NULL``, the result is ``NULL``. These are ``22023``
errors (invalid parameter value): too few arguments, a type that isn't ``s``,
``I`` or ``L``, a template that ends in a specifier, position 0, and ``*n``
without a ``$``. A number in a specifier that's more than 2147483647 is a
``22003`` error. A result (or width) that's longer than the maximum length of
a ``CHARACTER VARYING`` is a ``22001`` error.

The result is a ``CHARACTER VARYING``. ``TEMPLATE`` must be a character string.

``FORMAT`` is a vsql extension flagged by ``V404-28`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES FORMAT('Hello %s, you have %s messages', 'Bob', 3);
  -- COL1: Hello Bob, you have 3 messages

  VALUES FORMAT('SELECT * FROM %I WHERE x = %L', 'my table', 'it''s');
  -- COL1: SELECT * FROM "my table" WHERE x = 'it''s'

  VALUES FORMAT('%2$s, %1$s', 'Ada', 'Lovelace');
  -- COL1: Lovelace, Ada

  VALUES FORMAT('[%5s] [%-5s] [%*s]', 'ab', 'ab', 4, 'c');
  -- COL1: [   ab] [ab   ] [   c]

  VALUES FORMAT('%s%%', 50);
  -- COL1: 50%

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``format``, which always uses text for ``%L`` (``'42'``), and
    quotes an identifier for ``%I`` only when it needs quotes.
  - SQLite: ``format`` and ``printf`` are C's ``printf``, with ``%d``, ``%f``
    and ``%q`` instead.
  - SQL Server: ``FORMATMESSAGE`` is like C's ``printf``.
  - MySQL: ``FORMAT`` is a different function, for a number with a locale.
  - Oracle and Db2: no equivalent.

INITCAP
^^^^^^^

.. code-block:: sql

   INITCAP(string CHARACTER VARYING) CHARACTER VARYING

Returns the string with the first letter of each word in upper case and the
rest in lower case. A word is a run of letters and digits, any other character
(such as a space, ``'`` or ``-``) starts a new word. The result has the same
type as the input, like ``UPPER`` and ``LOWER``, and uses the same full Unicode
case mappings, so it can also be truncated with a ``01004`` warning.

``INITCAP`` is a vsql extension flagged by ``V404-04`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES INITCAP('hELLO wORLD');
  -- COL1: Hello World

  VALUES INITCAP('o''neil mc-donald');
  -- COL1: O'Neil Mc-Donald

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL and Oracle: ``INITCAP``.
  - MySQL, SQLite and SQL Server: no equivalent.

LEFT
^^^^

.. code-block:: sql

   LEFT(string CHARACTER VARYING, n BIGINT) CHARACTER VARYING
   LEFT(string CHARACTER LARGE OBJECT, n BIGINT) CHARACTER LARGE OBJECT
   LEFT(string BINARY VARYING, n BIGINT) BINARY VARYING
   LEFT(string BINARY LARGE OBJECT, n BIGINT) BINARY LARGE OBJECT

Returns the first ``n`` characters of a string, or the whole string if it's
shorter. A negative ``n`` returns all but the last ``-n`` characters, which is
an empty string when the string isn't longer than ``-n``. A binary string (see
:doc:`binary`) is counted in octets.

The result is a varying string with the length of the argument, like
``SUBSTRING``, so a ``CHARACTER(5)`` is a ``CHARACTER VARYING(5)``. Its padding
is kept. A large object stays a large object. See also ``RIGHT``.

``LEFT`` is a vsql extension flagged by ``V404-16`` (see :doc:`sql-flagging`).
``LEFT`` is still a join (as in ``LEFT JOIN``), since a join is never followed
by ``(``.

**Examples**

.. code-block:: sql

  VALUES LEFT('hello', 2);
  -- COL1: he

  VALUES LEFT('hello', -2);
  -- COL1: hel

  VALUES LEFT('😊£ab', 10);
  -- COL1: 😊£ab

  VALUES LEFT(X'010203', 1);
  -- COL1: 01

**Compatibility**

- **SQL standard:** not standard. Use ``SUBSTRING``.
- **Other databases:**

  - PostgreSQL and DuckDB: ``LEFT`` and ``RIGHT``, with the same negative
    ``n``.
  - MySQL, MariaDB, SQL Server and Snowflake: ``LEFT`` and ``RIGHT``, where a
    negative ``n`` is an empty string (or an error in SQL Server).
  - SQLite and Oracle: no equivalent, use ``SUBSTR``.

LENGTH
^^^^^^

.. code-block:: sql

   LENGTH(string CHARACTER VARYING) INTEGER
   LENGTH(string BINARY VARYING) INTEGER
   LENGTH(string BINARY LARGE OBJECT) INTEGER

``LENGTH`` of a character string is the same as ``CHAR_LENGTH``: the number of
characters, where a multibyte character counts as one. Spaces at the end are counted, and so is
the padding of a ``CHARACTER(n)``. The length of an empty string is 0.

The length of a binary string (see :doc:`binary`) is its number of octets, the
same as ``OCTET_LENGTH``.

``LENGTH`` is a vsql extension flagged by ``V404-10`` (see
:doc:`sql-flagging`). The standard name is ``CHAR_LENGTH``.

**Examples**

.. code-block:: sql

  VALUES LENGTH('hello');
  -- COL1: 5

  VALUES LENGTH('😊£');
  -- COL1: 2

  VALUES LENGTH(X'010203');
  -- COL1: 3

**Compatibility**

- **SQL standard:** not standard, use ``CHAR_LENGTH`` (or ``OCTET_LENGTH`` for
  a binary string).
- **Other databases:**

  - PostgreSQL, SQLite, Oracle, Db2 and DuckDB: the same, but PostgreSQL
    doesn't count the padding of a ``CHARACTER``.
  - MySQL and MariaDB: ``LENGTH`` is the number of bytes, which is
    ``OCTET_LENGTH`` in vsql.
  - SQL Server: ``LEN``, which doesn't count spaces at the end.

LOWER
^^^^^

.. code-block:: sql

   LOWER(CHARACTER VARYING) CHARACTER VARYING
   LOWER(CHARACTER LARGE OBJECT) CHARACTER LARGE OBJECT

Returns the input string converted to lower-case. The result has the same type
as the input, such as ``CHARACTER(5)`` for ``LOWER('Hello')``.

The full Unicode case mappings are used, so a character may become several
characters. A result that's longer than the maximum length of the type is
truncated, with a warning (``01004``) if any of the removed characters aren't
spaces. See ``UPPER`` for an example.

**Examples**

.. code-block:: sql

  VALUES LOWER('Hello');
  -- COL1: hello

  VALUES LOWER('ÀÉ');
  -- COL1: àé

**Compatibility**

- **SQL standard:** Core SQL (E021-08).
- **Other databases:** ``LOWER`` in all of them, and ``LCASE`` in MySQL. SQLite
  only converts ASCII letters (unless it's built with ICU).

LPAD
^^^^

.. code-block:: text

  LPAD(STRING, LENGTH [, PADDING ])

.. code-block:: sql

   LPAD(CHARACTER VARYING, INTEGER, CHARACTER VARYING) CHARACTER VARYING

Pads the start of ``STRING`` to ``LENGTH`` characters. ``PADDING`` is repeated
as many times as it fits, and the last one is cut short. If it isn't provided,
it's a space, and if it's empty, nothing is added.

If ``STRING`` is already longer, it's cut to ``LENGTH`` characters by removing
characters from the end. A ``LENGTH`` of less than 1 is an empty string.
``LENGTH`` must be an exact number without a scale, such as an ``INTEGER``.

`RPAD`_ works the same way, but pads the end.

**Examples**

.. code-block:: sql

  VALUES LPAD('42', 5, '0');
  -- COL1: 00042

  VALUES LPAD('abcdef', 3);
  -- COL1: abc

**Compatibility**

- **SQL standard:** T055 (string padding functions).
- **Other databases:** ``LPAD`` in PostgreSQL, MySQL and Oracle.

LTRIM
^^^^^

.. code-block:: text

  LTRIM(STRING [, CHARACTERS ])

.. code-block:: sql

   LTRIM(CHARACTER VARYING(n), CHARACTER VARYING) CHARACTER VARYING(n)

Works like `BTRIM`_, but only removes the ``CHARACTERS`` from the start of
``STRING``.

**Examples**

.. code-block:: sql

  VALUES LTRIM('  hello  ') || '|';
  -- COL1: hello  |

  VALUES LTRIM('xyxhelloyx', 'xy');
  -- COL1: helloyx

**Compatibility**

- **SQL standard:** T056 (multi-character TRIM functions).
- **Other databases:** ``LTRIM`` in PostgreSQL, SQLite and Oracle. MySQL and
  SQL Server only remove spaces.

NORMALIZE
^^^^^^^^^

.. code-block:: text

  NORMALIZE(
    STRING
    [ , { NFC | NFD | NFKC | NFKD } [ , LENGTH [ OCTETS ] ] ]
  )

.. code-block:: sql

   NORMALIZE(CHARACTER VARYING(n)) CHARACTER VARYING
   NORMALIZE(CHARACTER LARGE OBJECT) CHARACTER LARGE OBJECT

Returns ``STRING`` in a Unicode normalization form (Unicode Standard Annex
#15). ``NFC`` is canonical composition, ``NFD`` is canonical decomposition,
``NFKC`` is compatibility composition and ``NFKD`` is compatibility
decomposition. The second argument selects the form, and without it the form
is ``NFC``.

Normalization makes strings that are the same text equal. For example, ``é`` is
one character in ``NFC`` and ``e`` followed by a combining acute accent in
``NFD``. ``NFKC`` and ``NFKD`` also replace compatibility characters, such as
the ligature ``ﬁ`` with ``fi`` and ``½`` with ``1⁄2``.

The result is a ``CHARACTER VARYING`` of the maximum length, because a
decomposition can be longer than ``STRING``, or a ``CHARACTER LARGE OBJECT``
of the maximum length for one. The third argument is the length of the result
(in characters, or in ``OCTETS``), and a longer result is an error ``22001``.
A ``NULL`` argument is ``NULL``.

**Examples**

.. code-block:: sql

  VALUES NORMALIZE(U&'\FB01', NFKC);
  -- COL1: fi

  VALUES CHAR_LENGTH(NORMALIZE(U&'\00E9', NFD));
  -- COL1: 2

**Compatibility**

- **SQL standard:** NORMALIZE is T061 (UCS support), and the normal form is
  F394 (optional normal form specification).
- **Other databases:**

  - PostgreSQL: ``NORMALIZE(string, form)`` and ``IS NORMALIZED``, with the
    forms as keywords (``NFC``, ``NFD``, ``NFKC`` or ``NFKD``), not strings.
  - Db2: ``NORMALIZE(string, form)``.
  - Oracle, MySQL, SQLite and SQL Server: no equivalent.

OCCURRENCES_REGEX
^^^^^^^^^^^^^^^^^

.. code-block:: text

   OCCURRENCES_REGEX(PATTERN [ FLAG FLAGS ] IN STRING [ FROM START ]
     [ USING { CHARACTERS | OCTETS } ])

.. code-block:: sql

   OCCURRENCES_REGEX(CHARACTER VARYING IN CHARACTER VARYING) INTEGER

Returns how many times ``PATTERN`` matches ``STRING``. The matches don't
overlap: each match starts at or after the end of the one before it. A match
can be empty (such as ``x*``), and then the next match starts one character
later.

``PATTERN`` is an XQuery regular expression (the same as ``like_regex`` in a
JSON path, see :doc:`regular-expressions`): ``.``, ``*``, ``+``, ``?``, ``{n,m}``,
``|``, ``(...)``, ``(?:...)``, back-references such as ``\1``, character
classes such as ``[a-z]``, and escapes such as ``\d``, ``\s``, ``\w`` and
``\p{Lu}``. ``^`` and ``$`` match at the start and the end of ``STRING``. At
each position, the match is the one a backtracking matcher finds first, so an
alternation tries its branches from the left, and ``*?`` (a reluctant
quantifier) matches as little as it can.

``FLAGS`` is a string of the XQuery flags, each of which can be in any order:

- ``i``: matching is case-insensitive.
- ``s``: ``.`` also matches a line terminator.
- ``m``: ``^`` and ``$`` also match at the start and the end of each line.
- ``x``: white space in the pattern is ignored (except in ``[...]``).
- ``q``: the pattern is matched as it is, without any special characters.

The matches start at or after ``START`` (1 when it's not given), counted in
characters, or in bytes of the UTF-8 with ``USING OCTETS``. ``^`` still only
matches at the start of ``STRING``. A ``START`` that's before the first or
after the last character returns ``-1``, even for an empty string. A ``START``
in the middle of a multibyte character starts at the next character.

The result is ``NULL`` if ``PATTERN``, ``FLAGS``, ``STRING`` or ``START`` is
``NULL``. A pattern that isn't an XQuery regular expression is an error
(``2201S``), and so is a flag other than the ones above (``2201T``).

**Examples**

.. code-block:: sql

  VALUES OCCURRENCES_REGEX('a' IN 'banana');
  -- COL1: 3

  VALUES OCCURRENCES_REGEX('[a-z]+' IN 'one two  three');
  -- COL1: 3

  VALUES OCCURRENCES_REGEX('A' FLAG 'i' IN 'banana' FROM 3);
  -- COL1: 2

  VALUES OCCURRENCES_REGEX('a+?' IN 'aaa');
  -- COL1: 3

**Compatibility**

- **SQL standard:** Feature F842 (OCCURRENCES_REGEX function). ``USING`` is
  F846 (Octet support in regular expression operators), and a ``PATTERN`` or
  ``FLAGS`` that isn't a literal or a parameter is F847 (Nonconstant regular
  expressions).
- **Other databases:** they use other kinds of regular expressions (POSIX or
  PCRE), which are mostly the same for simple patterns, but have other flags.

  - PostgreSQL and Oracle: ``REGEXP_COUNT(string, pattern, start, flags)``.
  - MySQL, SQLite and SQL Server: no equivalent.

OCTET_LENGTH
^^^^^^^^^^^^

.. code-block:: sql

   OCTET_LENGTH(CHARACTER VARYING) INTEGER
   OCTET_LENGTH(BINARY VARYING) INTEGER
   OCTET_LENGTH(BINARY LARGE OBJECT) INTEGER
   OCTET_LENGTH(CHARACTER LARGE OBJECT) INTEGER

Returns the length in bytes, which is the length of the string encoded as
UTF-8. A character can be 1 to 4 bytes. For a binary string (see
:doc:`binary`), it's the number of octets. The length of a large value is known
without reading it.

**Examples**

.. code-block:: sql

  VALUES OCTET_LENGTH('😊£');
  -- COL1: 6

  VALUES OCTET_LENGTH('abc');
  -- COL1: 3

**Compatibility**

- **SQL standard:** Core SQL (E021-05).
- **Other databases:**

  - PostgreSQL and SQLite: ``OCTET_LENGTH``.
  - MySQL: ``OCTET_LENGTH`` or ``LENGTH``.
  - SQL Server: ``DATALENGTH``, which is the length in the encoding of the
    value.
  - Oracle: ``LENGTHB``.

OVERLAY
^^^^^^^

.. code-block:: text

   OVERLAY(
     STRING
     PLACING REPLACEMENT
     FROM START
     [ FOR LENGTH ]
     [ USING { CHARACTERS | OCTETS } ]
   )

.. code-block:: sql

   OVERLAY(CHARACTER VARYING(n) PLACING CHARACTER VARYING(m) FROM INTEGER) CHARACTER VARYING(2n + m)
   OVERLAY(CHARACTER VARYING(n) PLACING CHARACTER VARYING(m) FROM INTEGER FOR INTEGER) CHARACTER VARYING(2n + m)

Replaces ``LENGTH`` characters of ``STRING``, starting at ``START``, with
``REPLACEMENT``. ``REPLACEMENT`` can be shorter or longer than the part it
replaces, so the string can shrink or grow. If ``LENGTH`` is not provided, it's
the length of ``REPLACEMENT``, so the same number of characters are
overwritten.

``OVERLAY`` is defined by the SQL standard as:

.. code-block:: sql

  SUBSTRING(STRING FROM 1 FOR START - 1)
    || REPLACEMENT
    || SUBSTRING(STRING FROM START + LENGTH)

So it follows the same rules as ``SUBSTRING`` and ``||``:

- A ``LENGTH`` of 0 inserts ``REPLACEMENT`` before ``START``, and an empty
  ``REPLACEMENT`` deletes the characters.
- A ``START`` after the end of ``STRING`` appends ``REPLACEMENT``, and a
  ``LENGTH`` that goes past the end replaces the rest of ``STRING``.
- A ``START`` before 1 is a ``22011`` error (substring error), because the first
  ``SUBSTRING`` has a negative length.
- A negative ``LENGTH`` isn't an error, the rest of ``STRING`` starts earlier
  and repeats some characters. So ``OVERLAY('abcdef' PLACING 'X' FROM 3 FOR -1)``
  is ``'abXbcdef'``.
- ``START`` and ``LENGTH`` must be integers (or a ``NUMERIC`` or ``DECIMAL``
  with a scale of 0), otherwise it's a ``42601`` error.
- The result is a ``CHARACTER VARYING`` that's long enough for both
  ``SUBSTRING`` results and ``REPLACEMENT``, even though the value can never be
  that long.

``USING CHARACTERS`` (the default) counts ``START`` and ``LENGTH`` in
characters, and ``USING OCTETS`` counts them in bytes, like ``SUBSTRING``.
Without ``FOR``, ``USING OCTETS`` replaces as many bytes as there are in
``REPLACEMENT``.

``STRING`` and ``REPLACEMENT`` can also both be binary strings (see
:doc:`binary`), which are counted in octets and can't have ``USING``. The
result is a ``BINARY VARYING`` (or a ``BINARY LARGE OBJECT`` if either one is).

**Examples**

.. code-block:: sql

  VALUES OVERLAY('Hello World' PLACING 'There' FROM 7);
  -- COL1: Hello There

  VALUES OVERLAY('Hello World' PLACING 'Big ' FROM 7 FOR 0);
  -- COL1: Hello Big World

  VALUES OVERLAY('Hello World' PLACING '' FROM 6 FOR 6);
  -- COL1: Hello

  VALUES OVERLAY('abc' PLACING 'XYZ' FROM 2);
  -- COL1: aXYZ

  VALUES OVERLAY('abc' PLACING 'X' FROM 10);
  -- COL1: abcX

  VALUES OVERLAY('abc' PLACING 'X' FROM 0);
  -- error 22011: substring error

**Compatibility**

- **SQL standard:** T312 (OVERLAY function). ``USING`` is part of T061 (UCS
  support).
- **Other databases:**

  - PostgreSQL: ``OVERLAY``, with the same syntax (without ``USING``).
  - MySQL: ``INSERT(string, start, length, replacement)``. The ``LENGTH`` is
    required, and a ``START`` outside of the string returns ``STRING``
    unchanged.
  - SQL Server: ``STUFF(string, start, length, replacement)``. The ``LENGTH``
    is required, and a ``START`` outside of the string returns ``NULL``.
  - SQLite and Oracle: ``SUBSTR(...) || replacement || SUBSTR(...)``.

POSITION
^^^^^^^^

.. code-block:: text

   POSITION(SEARCH IN STRING [ USING { CHARACTERS | OCTETS } ])

.. code-block:: sql

   POSITION(CHARACTER VARYING IN CHARACTER VARYING) INTEGER
   POSITION(BINARY VARYING IN BINARY VARYING) INTEGER

``POSITION(SEARCH IN STRING)`` returns the start of the left most (first)
match of ``SEARCH`` within ``STRING``. 1 will be the smallest index on a match and 0 is returned if
``SEARCH`` does not exist in ``STRING``. The position is counted in characters
(a multibyte character counts as one), unless it's ``USING OCTETS``, which
counts the bytes of the UTF-8.

Matching is case-sensitive. An empty ``SEARCH`` is found at the start of any
``STRING`` (even an empty one), so the result is 1.

``SEARCH`` and ``STRING`` can also both be binary strings (see :doc:`binary`),
including a ``BINARY LARGE OBJECT``, and then the position is counted in
octets and can't have ``USING``.

**Examples**

.. code-block:: sql

  VALUES POSITION('He' IN 'hello Hello');
  -- COL1: 7

  VALUES POSITION('xx' IN 'hello Hello');
  -- COL1: 0

  VALUES POSITION('£' IN '😊£');
  -- COL1: 2

  VALUES POSITION('£' IN '😊£' USING OCTETS);
  -- COL1: 5

**Compatibility**

- **SQL standard:** Core SQL (E021-11), including ``USING``.
- **Other databases:**

  - PostgreSQL: ``POSITION(search IN string)`` or ``STRPOS(string, search)``.
  - MySQL: ``POSITION(search IN string)``, ``LOCATE(search, string)`` or
    ``INSTR(string, search)``.
  - SQLite and Oracle: ``INSTR(string, search)``.
  - SQL Server: ``CHARINDEX(search, string)``.

POSITION_REGEX
^^^^^^^^^^^^^^

.. code-block:: text

   POSITION_REGEX([ START | AFTER ] PATTERN [ FLAG FLAGS ] IN STRING
     [ FROM START ] [ USING { CHARACTERS | OCTETS } ]
     [ OCCURRENCE OCCURRENCE ] [ GROUP GROUP ])

.. code-block:: sql

   POSITION_REGEX(CHARACTER VARYING IN CHARACTER VARYING) INTEGER

Returns the position of a match of ``PATTERN`` in ``STRING``, counted from 1,
or 0 when there's no such match. ``PATTERN`` and ``FLAGS`` are the same as
`OCCURRENCES_REGEX`_, and so are the matches: they don't overlap, and they
start at or after ``START`` (1 when it's not given).

``OCCURRENCE`` is the number of the match (1 when it's not given), and
``GROUP`` is the number of a capture group in it, counting each ``(`` from the
left (0, when it's not given, is the whole match). A group in a quantifier is
its last match. The position is the first character of the match (or group),
or the character after it with ``AFTER``.

The result is 0 when ``OCCURRENCE`` is less than 1, ``GROUP`` is less than 0 or
more than the number of groups, the group isn't in the match (such as the
second group of ``(a)|(b)`` matching ``a``), or ``START`` is before the first
or after the last character. The positions are counted in characters, or in
bytes of the UTF-8 with ``USING OCTETS``.

The result is ``NULL`` if any of the arguments is ``NULL``. A pattern that
isn't an XQuery regular expression is an error (``2201S``), and so is an
invalid flag (``2201T``).

**Examples**

.. code-block:: sql

  VALUES POSITION_REGEX('[0-9]+' IN 'abc 123 45');
  -- COL1: 5

  VALUES POSITION_REGEX(AFTER '[0-9]+' IN 'abc 123 45' OCCURRENCE 2);
  -- COL1: 11

  VALUES POSITION_REGEX('(\w+)@(\w+)' IN 'mail bob@example' GROUP 2);
  -- COL1: 10

**Compatibility**

- **SQL standard:** Feature F843 (POSITION_REGEX function). ``USING`` is F846
  (Octet support in regular expression operators), and a ``PATTERN`` or
  ``FLAGS`` that isn't a literal or a parameter is F847 (Nonconstant regular
  expressions).
- **Other databases:** they use other kinds of regular expressions (POSIX or
  PCRE), which are mostly the same for simple patterns, but have other flags.

  - PostgreSQL and Oracle: ``REGEXP_INSTR(string, pattern, start, occurrence,
    return_option, flags, group)``, where a return option of 1 is ``AFTER``.
  - MySQL: ``REGEXP_INSTR(string, pattern, start, occurrence, return_option,
    match_type)``, without a group.
  - SQLite and SQL Server: no equivalent.

REPEAT
^^^^^^

.. code-block:: sql

   REPEAT(string CHARACTER VARYING, n BIGINT) CHARACTER VARYING

Returns the string repeated ``n`` times, or an empty string if ``n`` is 0 or
less. The padding of a ``CHARACTER(n)`` is repeated too. The result is a
``CHARACTER VARYING`` without a maximum length, but one that would be longer
than 10485760 characters is a ``22001`` error.

``REPEAT`` is a vsql extension flagged by ``V404-03`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES REPEAT('ab', 3);
  -- COL1: ababab

  VALUES REPEAT('ab', 0);
  -- COL1:

**Compatibility**

- **SQL standard:** not standard. When the length of the result is known, a
  string of one repeated character can be made with `RPAD`_ (T055).
- **Other databases:**

  - PostgreSQL and MySQL: ``REPEAT``.
  - SQL Server: ``REPLICATE``.
  - Oracle: ``RPAD('', n * LENGTH(s), s)``.
  - SQLite: no equivalent.

REPLACE
^^^^^^^

.. code-block:: sql

   REPLACE(string CHARACTER VARYING, target CHARACTER VARYING, replacement CHARACTER VARYING) CHARACTER VARYING

``REPLACE(STRING, FROM, TO)`` replaces every occurrence of ``FROM`` in
``STRING`` with ``TO``. The occurrences are found from left to right and don't
overlap, so ``REPLACE('aaa', 'aa', 'b')`` is ``'ba'``. Matching is
case-sensitive and compares characters, not bytes.

An empty ``FROM`` returns ``STRING`` unchanged, and an empty ``TO`` removes
each occurrence. The result is ``NULL`` if any argument is ``NULL``.

The padding of a ``CHARACTER(n)`` is searched like any other character. The
result is a ``CHARACTER VARYING`` without a maximum length, because it can be
longer than ``STRING``.

``REPLACE`` is a vsql extension flagged by ``V404-02`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES REPLACE('a.b.c', '.', '::');
  -- COL1: a::b::c

  VALUES REPLACE('aaa', 'aa', 'b');
  -- COL1: ba

  VALUES REPLACE('Hello hello', 'hello', 'bye');
  -- COL1: Hello bye

  VALUES REPLACE('banana', 'an', '');
  -- COL1: ba

**Compatibility**

- **SQL standard:** not standard. The standard way is `TRANSLATE_REGEX`_
  (F845). Its search is a regular expression, so any special characters in
  ``FROM`` (such as ``.`` or ``*``) have to be escaped, or use the ``q`` flag.
- **Other databases:** ``REPLACE`` in all of them. SQL Server's matching
  follows the collation, so it's usually case-insensitive. In Oracle a ``NULL``
  (or empty) ``FROM`` or ``TO`` isn't ``NULL``, it's treated like an empty
  string.

REVERSE
^^^^^^^

.. code-block:: sql

   REVERSE(string CHARACTER VARYING) CHARACTER VARYING
   REVERSE(string BINARY VARYING) BINARY VARYING
   REVERSE(string BINARY LARGE OBJECT) BINARY LARGE OBJECT

Returns the characters of a string in the opposite order. A binary string (see
:doc:`binary`) is reversed by octet. The result has the same type as the
argument, so the padding of a ``CHARACTER(n)`` ends up at the start.

A character string is reversed by Unicode code point, not by what's seen as a
single character (a grapheme cluster). A character that's made of more than
one code point doesn't survive the reversal: an ``e`` followed by a combining
accent (U+0301) ends up with the accent on the wrong letter, and emoji that are
joined (with U+200D) or flags (two regional indicators) are split up.

``REVERSE`` is a vsql extension flagged by ``V404-11`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES REVERSE('hello');
  -- COL1: olleh

  VALUES REVERSE('😊£');
  -- COL1: £😊

  VALUES REVERSE(X'010203');
  -- COL1: 030201

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL, MySQL, MariaDB, SQL Server, Snowflake and DuckDB: ``REVERSE``
    of a character string, by code point.
  - BigQuery and ClickHouse: also for a binary string, by byte.
  - SQLite and Db2: no equivalent.

RIGHT
^^^^^

.. code-block:: sql

   RIGHT(string CHARACTER VARYING, n BIGINT) CHARACTER VARYING
   RIGHT(string CHARACTER LARGE OBJECT, n BIGINT) CHARACTER LARGE OBJECT
   RIGHT(string BINARY VARYING, n BIGINT) BINARY VARYING
   RIGHT(string BINARY LARGE OBJECT, n BIGINT) BINARY LARGE OBJECT

Returns the last ``n`` characters of a string, or the whole string if it's
shorter. A negative ``n`` returns all but the first ``-n`` characters. It has
the same types as ``LEFT``.

``RIGHT`` is a vsql extension flagged by ``V404-17`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES RIGHT('hello', 3);
  -- COL1: llo

  VALUES RIGHT('hello', -2);
  -- COL1: llo

  VALUES RIGHT(X'010203', 1);
  -- COL1: 03

**Compatibility**

- **SQL standard:** not standard. Use ``SUBSTRING``.
- **Other databases:**

  - PostgreSQL and DuckDB: ``LEFT`` and ``RIGHT``, with the same negative
    ``n``.
  - MySQL, MariaDB, SQL Server and Snowflake: ``LEFT`` and ``RIGHT``, where a
    negative ``n`` is an empty string (or an error in SQL Server).
  - SQLite and Oracle: no equivalent, use ``SUBSTR``.

RPAD
^^^^

.. code-block:: text

  RPAD(STRING, LENGTH [, PADDING ])

.. code-block:: sql

   RPAD(CHARACTER VARYING, INTEGER, CHARACTER VARYING) CHARACTER VARYING

Works like `LPAD`_, but pads the end of ``STRING``. A ``STRING`` that is
already longer is still cut by removing characters from the end.

**Examples**

.. code-block:: sql

  VALUES RPAD('abc', 8, 'xy');
  -- COL1: abcxyxyx

  VALUES RPAD('abcdef', 3);
  -- COL1: abc

**Compatibility**

- **SQL standard:** T055 (string padding functions).
- **Other databases:** ``RPAD`` in PostgreSQL, MySQL and Oracle.

RTRIM
^^^^^

.. code-block:: text

  RTRIM(STRING [, CHARACTERS ])

.. code-block:: sql

   RTRIM(CHARACTER VARYING(n), CHARACTER VARYING) CHARACTER VARYING(n)

Works like `BTRIM`_, but only removes the ``CHARACTERS`` from the end of
``STRING``.

**Examples**

.. code-block:: sql

  VALUES '|' || RTRIM('  hello  ');
  -- COL1: |  hello

  VALUES RTRIM('hello!?!', '?!');
  -- COL1: hello

**Compatibility**

- **SQL standard:** T056 (multi-character TRIM functions).
- **Other databases:** ``RTRIM`` in PostgreSQL, SQLite and Oracle. MySQL and
  SQL Server only remove spaces.

SPLIT_PART
^^^^^^^^^^

.. code-block:: sql

   SPLIT_PART(string CHARACTER VARYING, delimiter CHARACTER VARYING, n BIGINT) CHARACTER VARYING

``SPLIT_PART(STRING, DELIMITER, N)`` splits ``STRING`` on every ``DELIMITER``
and returns field ``N``, where the first field is 1. A negative ``N`` counts
from the end, so -1 is the last field. A field that doesn't exist is an empty
string, and ``N`` = 0 is a ``22023`` error.

The delimiter is matched as plain text, case-sensitive. An empty delimiter
doesn't split the string, so it's the only field. The result is a
``CHARACTER VARYING`` with the length of ``STRING``, like ``SUBSTRING``.

``SPLIT_PART`` is a vsql extension flagged by ``V404-07`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES SPLIT_PART('a,b,c', ',', 2);
  -- COL1: b

  VALUES SPLIT_PART('a,b,c', ',', -1);
  -- COL1: c

  VALUES SPLIT_PART('a,b,c', ',', 4);
  -- COL1:

**Compatibility**

- **SQL standard:** not standard. The standard way is `SUBSTRING_REGEX`_ with
  ``OCCURRENCE`` (F844).
- **Other databases:**

  - PostgreSQL: ``SPLIT_PART``.
  - MySQL: ``SUBSTRING_INDEX(SUBSTRING_INDEX(s, d, n), d, -1)``.
  - Oracle: ``REGEXP_SUBSTR``.
  - SQL Server: ``STRING_SPLIT``, which returns a table.
  - SQLite: no equivalent.

STARTS_WITH
^^^^^^^^^^^

.. code-block:: sql

   STARTS_WITH(string CHARACTER VARYING, prefix CHARACTER VARYING) BOOLEAN
   STARTS_WITH(string BINARY VARYING, prefix BINARY VARYING) BOOLEAN

``TRUE`` if ``STRING`` starts with ``PREFIX``. Unlike ``LIKE``, no character is
special, so ``%`` and ``_`` are only themselves. An empty prefix is always
``TRUE``, and a prefix that's longer than the string is ``FALSE``. If either
argument is ``NULL``, the result is ``NULL``.

The comparison is exact, by code point, and case-sensitive. Unlike ``=``,
nothing is padded with spaces, so spaces at the end, and the padding of a
``CHARACTER(n)``, count (see :doc:`text`). Both arguments can also be binary
strings (see :doc:`binary`), which are compared by octet.

``STARTS_WITH`` is a vsql extension flagged by ``V404-12`` (see
:doc:`sql-flagging`). It can't use an index yet.

**Examples**

.. code-block:: sql

  VALUES STARTS_WITH('hello world', 'hello');
  -- COL1: TRUE

  VALUES STARTS_WITH('100%', '100%');
  -- COL1: TRUE

  VALUES STARTS_WITH('1000', '10%');
  -- COL1: FALSE

  VALUES STARTS_WITH(X'010203', X'0102');
  -- COL1: TRUE

**Compatibility**

- **SQL standard:** not standard. ``LIKE`` works for a constant, but a prefix
  from a column or parameter needs its ``%``, ``_`` and escape characters to be
  escaped, such as with :ref:`LIKE_ESCAPE <functions-quoting-and-escaping:LIKE_ESCAPE>`:
  ``string LIKE LIKE_ESCAPE(prefix) || '%' ESCAPE '\'``.
- **Other databases:**

  - BigQuery and DuckDB: ``STARTS_WITH``.
  - PostgreSQL: ``starts_with`` or the ``^@`` operator.
  - Snowflake: ``STARTSWITH``, ClickHouse: ``startsWith``, Spark: ``startswith``.
  - MySQL, SQL Server, Oracle, SQLite and Db2: no equivalent.

SUBSTRING
^^^^^^^^^

.. code-block:: text

   SUBSTRING(
     STRING
     FROM START
     [ FOR LENGTH ]
     [ USING { CHARACTERS | OCTETS } ]
   )

   SUBSTRING(STRING, START [, LENGTH ])

   SUBSTRING(STRING SIMILAR PATTERN ESCAPE ESCAPE_CHARACTER)

.. code-block:: sql

   SUBSTRING(CHARACTER VARYING(n) FROM INTEGER) CHARACTER VARYING(n)
   SUBSTRING(CHARACTER VARYING(n) FROM INTEGER FOR INTEGER) CHARACTER VARYING(n)
   SUBSTRING(CHARACTER VARYING(n) SIMILAR CHARACTER VARYING ESCAPE CHARACTER) CHARACTER VARYING(n)
   SUBSTRING(BINARY VARYING(n) FROM INTEGER [ FOR INTEGER ]) BINARY VARYING(n)
   SUBSTRING(BINARY LARGE OBJECT(n) FROM INTEGER [ FOR INTEGER ]) BINARY LARGE OBJECT(n)

Returns part of ``STRING``. The result is a ``CHARACTER VARYING`` with the
maximum length of ``STRING``.

``START`` starts at 1 for the first character or byte. If ``START`` is after
the end the returned value will be empty.

If ``LENGTH`` is not provided, all characters or bytes until the end will be
included. Otherwise, only ``LENGTH`` will be included. If ``LENGTH`` goes
beyond the end of the string it will only be used until the end. ``LENGTH``
must not be negative, otherwise a ``22011`` error (substring error) is raised.

``START`` and ``LENGTH`` must be integers (or a ``NUMERIC`` or ``DECIMAL`` with
a scale of 0), so ``SUBSTRING('hello' FROM 2.5)`` is an error. A dynamic
parameter (``?``) can be any number that's a whole number.

A ``START`` before 1 is allowed, but the positions before the first character
still count towards ``LENGTH``. So ``SUBSTRING('hello' FROM 0 FOR 3)`` is
``'he'``, and ``SUBSTRING('hello' FROM -5 FOR 3)`` is empty.

If ``CHARACTERS`` is specified ``START`` and ``LENGTH`` will count in characters
(this works with multibyte characters) whereas ``OCTETS`` will strictly count
in bytes. If ``USING`` is not provided, ``CHARACTERS`` will be used.

``STRING`` can also be a binary string (see :doc:`binary`), which is counted in
octets and can't have ``USING``. The result is a ``BINARY VARYING`` with the
maximum length of ``STRING``, or a ``BINARY LARGE OBJECT`` for one, which only
reads the octets of a large value that are in the result.

With ``SIMILAR``, the part of ``STRING`` that is returned is found with a
pattern instead. ``PATTERN`` must have exactly two of ``ESCAPE_CHARACTER``
followed by a double quote (``"``), otherwise a ``2200C`` error (invalid use of
escape character) is raised. They split it into three patterns, and the whole
of ``STRING`` must match all three together, the same as ``SIMILAR TO`` (see
:doc:`expressions`). The result is the part that matches the middle pattern,
or ``NULL`` if ``STRING`` doesn't match.

The first pattern matches as little as it can from the start, and the last
pattern matches as little as it can from the end, so the middle pattern gets
the rest. Each pattern can be empty, otherwise it must be a valid pattern on
its own (a ``2201B`` error).

``SUBSTRING(STRING, START, LENGTH)``, with commas, is the same as
``SUBSTRING(STRING FROM START FOR LENGTH)``, and ``LENGTH`` is optional. It is
a vsql extension flagged by ``V404-20`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES SUBSTRING('hello' FROM 2);
  -- COL1: ello

  VALUES SUBSTRING('hello' FROM 20);
  -- COL1:

  VALUES SUBSTRING('hello world' FROM 3 FOR 5);
  -- COL1: llo w

  VALUES SUBSTRING('hello world', 3, 5);
  -- COL1: llo w

  VALUES SUBSTRING('hello' FROM 0 FOR 3);
  -- COL1: he

  VALUES SUBSTRING('Жabڣc' FROM 4 USING OCTETS);
  -- COL1: bڣc

  VALUES SUBSTRING('hello' FROM 2 FOR -1);
  -- error 22011: substring error

  VALUES SUBSTRING('foobar' SIMILAR '%#"o_b#"%' ESCAPE '#');
  -- COL1: oob

  VALUES SUBSTRING('aaabbb' SIMILAR 'a+#"%#"b*' ESCAPE '#');
  -- COL1: aabbb

  VALUES SUBSTRING('foobar' SIMILAR '#"o_b#"%' ESCAPE '#');
  -- COL1: NULL

  VALUES SUBSTRING('foobar' SIMILAR '%o_b%' ESCAPE '#');
  -- error 2200C: invalid use of escape character

**Compatibility**

- **SQL standard:** Core SQL (E021-06). ``USING`` is part of T061 (UCS
  support), and ``SIMILAR`` is T581 (Regular expression substring function).
  The form with commas is not standard.
- **Other databases:** none of them have ``USING``.

  - PostgreSQL: ``SUBSTRING(string FROM start FOR length)``,
    ``SUBSTRING(string, start, length)`` or ``SUBSTR``.
  - MySQL: ``SUBSTRING(string FROM start FOR length)``,
    ``SUBSTRING(string, start, length)`` or ``SUBSTR``.
  - SQLite: ``SUBSTR(string, start, length)`` or ``SUBSTRING``.
  - SQL Server: ``SUBSTRING(string, start, length)``, the length is required.
  - Oracle: ``SUBSTR(string, start, length)``.

  Only PostgreSQL has ``SIMILAR`` (and also the older
  ``SUBSTRING(string FROM pattern FOR escape)``). The others use a different
  regular expression function, such as ``REGEXP_SUBSTR``.

  A negative ``START`` counts from the end of the string in MySQL, SQLite and
  Oracle, so ``SUBSTR('hello', -3)`` is ``'llo'`` there.

SUBSTRING_REGEX
^^^^^^^^^^^^^^^

.. code-block:: text

   SUBSTRING_REGEX(PATTERN [ FLAG FLAGS ] IN STRING [ FROM START ]
     [ USING { CHARACTERS | OCTETS } ] [ OCCURRENCE OCCURRENCE ]
     [ GROUP GROUP ])

.. code-block:: sql

   SUBSTRING_REGEX(CHARACTER VARYING IN CHARACTER VARYING) CHARACTER VARYING
   SUBSTRING_REGEX(CHARACTER VARYING IN CHARACTER LARGE OBJECT) CHARACTER LARGE OBJECT

Returns the characters of a match of ``PATTERN`` in ``STRING``, or ``NULL``
when there's no such match. ``PATTERN`` and ``FLAGS`` are the same as
`OCCURRENCES_REGEX`_, and the match is the same as `POSITION_REGEX`_:
``OCCURRENCE`` is the number of the match (1 when it's not given), and
``GROUP`` is the number of a capture group in it (0, when it's not given, is
the whole match). The matches start at or after ``START`` (1 when it's not
given), counted in characters, or in bytes of the UTF-8 with ``USING
OCTETS``.

The result is ``NULL`` when ``OCCURRENCE`` is less than 1, ``GROUP`` is less
than 0 or more than the number of groups, the group isn't in the match, or
``START`` is before the first or after the last character. It's also ``NULL``
if any of the arguments is ``NULL``. An empty match is an empty string.

The result is a ``CHARACTER VARYING`` with the maximum length of ``STRING``, or
a ``CHARACTER LARGE OBJECT`` for one. A pattern that isn't an XQuery regular
expression is an error (``2201S``), and so is an invalid flag (``2201T``).

**Examples**

.. code-block:: sql

  VALUES SUBSTRING_REGEX('[0-9]+' IN 'abc 123 45');
  -- COL1: 123

  VALUES SUBSTRING_REGEX('[0-9]+' IN 'abc 123 45' OCCURRENCE 2);
  -- COL1: 45

  VALUES SUBSTRING_REGEX('(\w+)@(\w+)' IN 'mail bob@example' GROUP 2);
  -- COL1: example

**Compatibility**

- **SQL standard:** Feature F844 (SUBSTRING_REGEX). ``USING`` is F846 (Octet
  support in regular expression operators), and a ``PATTERN`` or ``FLAGS``
  that isn't a literal or a parameter is F847 (Nonconstant regular
  expressions).
- **Other databases:** they use other kinds of regular expressions (POSIX or
  PCRE), which are mostly the same for simple patterns, but have other flags.

  - PostgreSQL and Oracle: ``REGEXP_SUBSTR(string, pattern, start,
    occurrence, flags, group)``.
  - MySQL: ``REGEXP_SUBSTR(string, pattern, start, occurrence, match_type)``,
    without a group.
  - SQLite and SQL Server: no equivalent.

TRANSLATE
^^^^^^^^^

.. code-block:: sql

   TRANSLATE(string CHARACTER VARYING, from CHARACTER VARYING, to CHARACTER VARYING) CHARACTER VARYING
   TRANSLATE(string CHARACTER VARYING USING transliteration) CHARACTER VARYING

``TRANSLATE(STRING, FROM, TO)`` replaces each character of ``STRING`` that's in
``FROM`` with the character at the same position in ``TO``. A character of
``FROM`` that has no partner in ``TO`` (because ``TO`` is shorter) is removed,
and extra characters in ``TO`` aren't used. If a character is in ``FROM`` more
than once, its first position is used. Characters are compared exactly, so
it's case-sensitive.

It works on characters, not octets, so a multibyte character (such as ``😊``)
is replaced as one character. The result is a ``CHARACTER VARYING`` with the
length of ``STRING``, because it can't be longer. If any argument is ``NULL``,
the result is ``NULL``.

``TRANSLATE(STRING USING TRANSLITERATION)`` is the standard's transliteration
(F695). It calls the function of the transliteration with ``STRING``. A name
without a schema is in the ``INFORMATION_SCHEMA``, which has:

- ``UPPERCASE`` and ``LOWERCASE``, the same as ``UPPER`` and ``LOWER``.
- ``NFC``, the same as ``NORMALIZE(STRING, NFC)``.

Others can be created with :doc:`create-translation`, and must be used with
their schema (such as ``PUBLIC.MY_TRANSLATION``). The result is a ``CHARACTER
VARYING`` of the maximum length (a ``CHARACTER LARGE OBJECT`` for one) in the
target character set of the transliteration. A ``NULL`` is ``NULL``, and the
function isn't called.

``TRANSLATE`` with three arguments is a vsql extension flagged by ``V404-18``
(see :doc:`sql-flagging`). The two are told apart by ``USING``.

**Examples**

.. code-block:: sql

  VALUES TRANSLATE('12345', '143', 'ax');
  -- COL1: a2x5

  VALUES TRANSLATE('a-b_c', '-_', '  ');
  -- COL1: a b c

  VALUES TRANSLATE('héllo' USING uppercase);
  -- COL1: HÉLLO

**Compatibility**

- **SQL standard:** ``TRANSLATE`` with ``USING`` is ``F695``. With three
  arguments, not standard.
- **Other databases:**

  - PostgreSQL, Oracle and DuckDB: ``TRANSLATE``, the same as vsql.
  - SQL Server: ``TRANSLATE``, but ``FROM`` and ``TO`` must have the same
    length, otherwise it's an error.
  - MySQL and SQLite: no equivalent, nested ``REPLACE`` calls can be used.

TRANSLATE_REGEX
^^^^^^^^^^^^^^^

.. code-block:: text

   TRANSLATE_REGEX(PATTERN [ FLAG FLAGS ] IN STRING [ WITH REPLACEMENT ]
     [ FROM START ] [ USING { CHARACTERS | OCTETS } ]
     [ OCCURRENCE { OCCURRENCE | ALL } ])

.. code-block:: sql

   TRANSLATE_REGEX(CHARACTER VARYING IN CHARACTER VARYING) CHARACTER VARYING
   TRANSLATE_REGEX(CHARACTER VARYING IN CHARACTER LARGE OBJECT) CHARACTER LARGE OBJECT

Returns ``STRING`` with each match of ``PATTERN`` replaced by ``REPLACEMENT``
(``''`` when it's not given, which removes the matches). ``PATTERN`` and ``FLAGS``
are the same as `OCCURRENCES_REGEX`_, and the matches don't overlap. With
``OCCURRENCE``, only the match with that number (from 1) is replaced, and
``OCCURRENCE ALL`` is the same as no ``OCCURRENCE``. The matches start at or
after ``START`` (1 when it's not given), counted in characters, or in bytes of
the UTF-8 with ``USING OCTETS``. The characters before ``START`` don't change.

In ``REPLACEMENT``, ``$N`` is the capture group N, ``$0`` is the whole match,
``\$`` is a ``$`` and ``\\`` is a ``\``. A group that isn't in the match
is an empty string. A digit after the first one is part of ``N`` only if there
are that many groups. With the ``q`` flag, ``REPLACEMENT`` is only text. Any
other ``\`` or ``$`` is an error (``2201V``).

The result is ``STRING`` when there's no match to replace, such as when
``OCCURRENCE`` is less than 1 or more than the number of matches. It's ``NULL``
when ``START`` is before the first or after the last character, or if any of
the arguments is ``NULL``.

A match can't be empty, and ``PATTERN`` can't match an empty string (as in
XQuery's ``fn:replace``). Both are an error (``2201U``) if there's a match to
replace. Thus, use ``a+`` instead of ``a*``.

Without ``REPLACEMENT`` (or with ``''``), the result is a ``CHARACTER VARYING``
with the maximum length of ``STRING``. Otherwise, it has no maximum length,
because it can be longer than ``STRING``. A ``CHARACTER LARGE OBJECT`` gives a
``CHARACTER LARGE OBJECT``. A pattern that isn't an XQuery regular expression
is an error (``2201S``), and so is an invalid flag (``2201T``).

**Examples**

.. code-block:: sql

  VALUES TRANSLATE_REGEX('[0-9]+' IN 'abc 123 45' WITH '#');
  -- COL1: abc # #

  VALUES TRANSLATE_REGEX('a' IN 'banana' WITH 'A' OCCURRENCE 2);
  -- COL1: banAna

  VALUES TRANSLATE_REGEX('(\w+)@(\w+)' IN 'bob@example' WITH '$2 at $1');
  -- COL1: example at bob

  VALUES TRANSLATE_REGEX('\s+' IN 'a  b   c');
  -- COL1: abc

**Compatibility**

- **SQL standard:** Feature F845 (TRANSLATE_REGEX). ``USING`` is F846 (Octet
  support in regular expression operators), and a ``PATTERN``, ``FLAGS`` or
  ``REPLACEMENT`` that isn't a literal or a parameter is F847 (Nonconstant
  regular expressions).
- **Other databases:** they use other kinds of regular expressions (POSIX or
  PCRE), which are mostly the same for simple patterns, but have other flags.
  Most of them use ``\1`` for a group, not ``$1``.

  - PostgreSQL: ``REGEXP_REPLACE(string, pattern, replacement, start, N,
    flags)``, which replaces only the first match without the ``g`` flag.
  - Oracle: ``REGEXP_REPLACE(string, pattern, replacement, start,
    occurrence, flags)``, where an occurrence of 0 replaces each match.
  - MySQL: ``REGEXP_REPLACE(string, pattern, replacement, start, occurrence,
    match_type)``, which uses ``$1`` like vsql.
  - SQLite and SQL Server: no equivalent.

TRIM
^^^^

.. code-block:: text

  TRIM(
    [ [ { LEADING | TRAILING | BOTH } ] [ CHARACTER ] FROM ]
    STRING
  )

.. code-block:: sql

   TRIM(CHARACTER VARYING(n)) CHARACTER VARYING(n)
   TRIM(BINARY VARYING(n)) BINARY VARYING(n)
   TRIM(BINARY LARGE OBJECT(n)) BINARY LARGE OBJECT(n)

Removes ``CHARACTER`` from the start (``LEADING``), the end (``TRAILING``) or
both ends (``BOTH``) of ``STRING``, as many times as it's repeated. The result
is a ``CHARACTER VARYING`` with the maximum length of ``STRING``.

If ``LEADING``, ``TRAILING`` or ``BOTH`` is not provided, ``BOTH`` is used.

If ``CHARACTER`` is not provided, a space (``' '``) is used. Only that
character is removed, not other white space such as tabs or new lines.
``CHARACTER`` must be exactly one character, otherwise it's a ``22027`` error
(trim error).

``STRING`` can also be a binary string (see :doc:`binary`), and then
``CHARACTER`` is a binary string of one octet, which is ``X'00'`` if it's not
provided. The result is a ``BINARY VARYING`` with the maximum length of
``STRING``, or a ``BINARY LARGE OBJECT`` for one.

``TRIM(FROM STRING)``, without ``LEADING``, ``TRAILING``, ``BOTH`` or
``CHARACTER``, is a vsql extension flagged by ``V404-01`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES TRIM('  hello world ');
  -- COL1: hello world

  VALUES TRIM('a' FROM 'aaababccaa');
  -- COL1: babcc

  VALUES TRIM(LEADING 'a' FROM 'aaababccaa');
  -- COL1: babccaa

  VALUES TRIM(TRAILING 'a' FROM 'aaababccaa');
  -- COL1: aaababcc

  VALUES TRIM('ab' FROM 'abxab');
  -- error 22027: trim error

**Compatibility**

- **SQL standard:** Core SQL (E021-09).
- **Other databases:**

  - PostgreSQL: ``TRIM``, ``BTRIM``, ``LTRIM`` and ``RTRIM``. The characters
    can be more than one, any of them is removed.
  - MySQL: ``TRIM``. The characters can be more than one, and they're removed
    as a whole string. ``LTRIM`` and ``RTRIM`` only remove spaces.
  - SQLite: ``TRIM(string, characters)``, ``LTRIM`` and ``RTRIM``, any of the
    characters is removed.
  - SQL Server: ``TRIM(characters FROM string)``, ``LTRIM`` and ``RTRIM``.
  - Oracle: ``TRIM``, which only allows one character like the standard, and
    ``LTRIM`` and ``RTRIM`` with any number of characters.

UPPER
^^^^^

.. code-block:: sql

   UPPER(CHARACTER VARYING) CHARACTER VARYING
   UPPER(CHARACTER LARGE OBJECT) CHARACTER LARGE OBJECT

Returns the input string converted to upper-case. The result has the same type
as the input, such as ``CHARACTER(5)`` for ``UPPER('Hello')``.

The full Unicode case mappings are used, so a character may become several
characters, such as ``ß`` to ``SS``. A result that's longer than the maximum
length of the type is truncated, with a warning (``01004``) if any of the
removed characters aren't spaces.

**Examples**

.. code-block:: sql

  VALUES UPPER('Hello');
  -- COL1: HELLO

  VALUES UPPER(CAST('straße' AS VARCHAR(10)));
  -- COL1: STRASSE

  VALUES UPPER('straße');
  -- warning 01004: string data, right truncation
  -- COL1: STRASS

**Compatibility**

- **SQL standard:** Core SQL (E021-08).
- **Other databases:** ``UPPER`` in all of them, and ``UCASE`` in MySQL. SQLite
  only converts ASCII letters (unless it's built with ICU). The others convert
  ``ß`` to ``SS`` only in some collations or versions.
