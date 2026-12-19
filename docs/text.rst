Text
====

.. contents::

Text Types
----------

.. list-table::
  :header-rows: 1

  * - Type
    - Size
    - Description

  * - ``CHARACTER VARYING(n)``
    - 4 bytes, plus the bytes of the value. [2]_
    - Can store up to *n* characters.

  * - ``CHAR VARYING(n)``
    - See ``CHARACTER VARYING(n)``.
    - Is an alias for ``CHARACTER VARYING(n)``. [1]_

  * - ``VARCHAR(n)``
    - See ``CHARACTER VARYING(n)``.
    - Is an alias for ``CHARACTER VARYING(n)``. [1]_

  * - ``CHARACTER(n)``
    - 4 bytes, plus the bytes of the value. [2]_
    - A ``CHARACTER(n)`` can store up to *n* characters. ``CHARACTER(n)`` differs from ``CHARACTER VARYING(n)`` in that a ``CHARACTER(n)`` will always be a length of *n*. For values that have a lesser length, the value will be padded with spaces.

  * - ``CHAR(n)``
    - See ``CHARACTER(n)``.
    - Is an alias for ``CHARACTER(n)``. [1]_

  * - ``CHARACTER``
    - See ``CHARACTER(n)``.
    - Is an alias for ``CHARACTER(1)``.

  * - ``CHARACTER LARGE OBJECT(n)``
    - 4 bytes, plus the bytes of the value. [2]_
    - Can store up to *n* characters, like ``CHARACTER VARYING(n)``. Without a
      length, it can store a value of any length that fits in a row.

  * - ``CHAR LARGE OBJECT(n)``, ``CLOB(n)``
    - See ``CHARACTER LARGE OBJECT(n)``.
    - Is an alias for ``CHARACTER LARGE OBJECT(n)``. [1]_

The length *n* must be from 1 to 10485760 (or 2147483647 for a ``CHARACTER
LARGE OBJECT``). It's the number of characters, but it can also be the number
of octets (bytes of UTF-8), such as ``VARCHAR(10 OCTETS)`` or
``CLOB(1K OCTETS)``. ``VARCHAR(10 CHARACTERS)`` is the same as
``VARCHAR(10)``. A string that has more octets than that is the same as one
that's too long. A ``CHARACTER(n OCTETS)`` is padded with spaces to *n* octets,
and a cast to it never cuts a character in half. A ``CHARACTER VARYING`` (or
``CHAR VARYING`` or ``VARCHAR``) without a length is a
``CHARACTER VARYING(10485760)``, the maximum length. The length of a
``CHARACTER LARGE OBJECT`` can have a multiplier: ``K`` (1024), ``M``
(1048576) or ``G`` (1073741824), such as ``CLOB(2M)``. ``T`` and ``P`` are also
multipliers, but they're always longer than the maximum.

A string of any type that's longer than a quarter of a page (1024 bytes, with
the default page size) is stored outside of its row, so that reading the row
doesn't read it. A long ``CHARACTER LARGE OBJECT`` is only read when it's used,
such as when the result is read, and an application can read part of it at a
time instead (see :ref:`language-v:Large Objects`). Other
string types are read with the row.

A ``CHARACTER LARGE OBJECT`` can't be in a ``PRIMARY KEY``, a ``UNIQUE`` or
``FOREIGN KEY`` constraint, or an index. It can be used with ``||`` and the
string functions (such as ``SUBSTRING``, ``TRIM``, ``UPPER``, ``LOWER``,
``POSITION``, ``CHAR_LENGTH`` and ``OCTET_LENGTH``), and the result of
``||``, ``SUBSTRING`` and ``TRIM`` is also a ``CHARACTER LARGE OBJECT``.
``CHAR_LENGTH`` and ``OCTET_LENGTH`` of a long value don't read it, and
``SUBSTRING`` only reads the part that's in the result when every character
is one byte (or with ``USING OCTETS``).

A ``CHARACTER LARGE OBJECT`` can only be compared for equality (such as with
``=``, ``<>``, ``IN`` or ``LIKE``), not with ``<``, ``BETWEEN``, ``GREATEST``
or ``LEAST``.

The only character set is UTF-8, which is also the national character set. So
each national character string type is the same as the character string type:
``NATIONAL CHARACTER(n)``, ``NATIONAL CHAR(n)`` and ``NCHAR(n)`` are
``CHARACTER(n)``, ``NATIONAL CHARACTER VARYING(n)``, ``NATIONAL CHAR
VARYING(n)`` and ``NCHAR VARYING(n)`` are ``CHARACTER VARYING(n)``, and
``NATIONAL CHARACTER LARGE OBJECT(n)``, ``NCHAR LARGE OBJECT(n)`` and
``NCLOB(n)`` are ``CHARACTER LARGE OBJECT(n)``. A national character string
literal (such as ``N'hello'``) is the same as a character string literal.

A character string type can also have a ``CHARACTER SET`` clause (Feature F461
"Named character sets"), such as ``VARCHAR(10) CHARACTER SET UTF8``, and so can
a literal, such as ``_UTF8'abc'``. It can name UTF8, SQL_TEXT, SQL_IDENTIFIER or
SQL_CHARACTER, which can have its schema, ``INFORMATION_SCHEMA``. Every one of
them uses UTF-8, so the clause does not change a value. SQL_CHARACTER only has
the letters ``a`` to ``z`` and ``A`` to ``Z``, the digits, and the special
characters of SQL, so a ``CAST`` to it or a literal of it with any other
character is a ``22021`` error, and so is a value with any other character
that is stored in a column of SQL_CHARACTER. A literal without an introducer
has the character set of :doc:`set-names` (or of the module, see
:doc:`sql-client-modules`).

A column has the character set of its type (the ``DEFAULT CHARACTER SET`` of
its schema if it doesn't have a ``CHARACTER SET``, see :doc:`create-schema`,
which is ``UTF8`` by default), which the ``COLUMNS`` view shows. ``ALTER COLUMN ... SET
DATA TYPE`` keeps the character set of the column if the new type doesn't have
one. A column can't change to SQL_CHARACTER from another character set
(``42601``), because its values can have other characters.

The name is not case sensitive (``CHARACTER SET utf8`` is UTF8), and it cannot
be a delimited identifier (``42601``). Any other name is a ``2C000`` error.

:doc:`create-character-set` creates a copy of UTF8, SQL_TEXT or SQL_IDENTIFIER
with a new name in a schema. Its name needs the schema where it's used, such as
``VARCHAR(10) CHARACTER SET public.latin`` or ``_public.latin'abc'``, because a
name without a schema is in the ``INFORMATION_SCHEMA``.

Literals
--------

A string is written in single quotes, such as ``'hello'``. A single quote in
the string is written twice: ``'it''s'``.

A string can be written in more than one part (a compound literal). Parts that
only have white space and comments between them are one string, if the space
between them has a new line or a comment:

.. code-block:: sql

  VALUES 'Hello, '
    'World';
  -- COL1: Hello, World

  VALUES 'Hello, ' -- a comment
    'World';
  -- COL1: Hello, World

Two parts on the same line without a comment between them are a syntax error,
such as ``'Hello, ' 'World'``. A national (``N'...'``) or Unicode (``U&'...'``)
string can also have more than one part, but only the first part has the
``N`` or ``U&``. The value is normalized (NFC) after the parts are joined.

A Unicode string starts with ``U&`` and can contain escapes for any character:
a backslash followed by 4 hex digits, or a backslash, a plus and 6 hex digits.
Two backslashes are one backslash. Another escape character can be chosen with
``UESCAPE``:

.. code-block:: sql

  VALUES U&'caf\00e9 \+01F600';
  -- COL1: café 😀

  VALUES U&'caf!00e9 \' UESCAPE '!';
  -- COL1: café \

Casting
-------

.. list-table::

  * - ↓ From / To →
    - ``CHARACTER VARYING(n)``
    - ``CHARACTER(n)``

  * - ``CHARACTER VARYING(n)``
    - ✅
    - ✅

  * - ``CHARACTER(n)``
    - ✅
    - ✅

Text is stored as UTF-8, and lengths (such as the *n* in ``VARCHAR(n)``) are
counted in characters, not bytes. A string that's too long for a column is an
error ``22001``, but a ``CAST`` to a shorter type only truncates it (with a
``01004`` warning). The conversions between text and the other types are in
:doc:`type-conversion`.

By default, comparisons are case-sensitive and compare the Unicode code points
of the characters (see `Collations`_). When two strings are compared with ``=`` (or ``<``, and so on), the
shorter one is padded with spaces, so ``'a' = 'a  '`` is ``TRUE``. ``LIKE``,
``STARTS_WITH`` and ``ENDS_WITH`` don't pad, so the spaces at the end (and the
padding of a ``CHARACTER(n)``) count: ``ENDS_WITH(CAST('ab' AS CHARACTER(5)),
'b')`` is ``FALSE``.

A string literal is normalized to Unicode Normalization Form C (NFC), so
``U&'\0065\0301'`` and ``U&'\00E9'`` are the same string with one character.
Other strings, such as the value of a parameter, are kept as they are.

The result of ``||``, ``UPPER`` and ``LOWER`` is also in NFC if each string
that they use is in NFC, so ``'e' || U&'\0301'`` is ``U&'\00E9'``. If one of
the strings is not in NFC, the result is kept as it is.

``x IS [ NOT ] [ NFC | NFD | NFKC | NFKD ] NORMALIZED`` is ``TRUE`` when ``x``
is in the normalization form, which is NFC if there's no form. It's ``UNKNOWN``
for ``NULL``:

.. code-block:: sql

  VALUES ('é' IS NORMALIZED, 'é' IS NFD NORMALIZED,
    REPLACE('ex', 'x', U&'\0301') IS NORMALIZED);
  -- COL1: TRUE COL2: FALSE COL3: FALSE

  VALUES ('ﬁ' IS NFKC NORMALIZED, 'fi' IS NFKC NORMALIZED);
  -- COL1: FALSE COL2: TRUE

See :doc:`functions-string` for the string functions, such as ``UPPER`` and
``SUBSTRING``, and ``||`` to concatenate strings. There are also
:doc:`functions-encoding`, :doc:`functions-fuzzy-matching` and
:doc:`functions-quoting-and-escaping`.

Collations
----------

A collation is how strings are compared and ordered. It is used by ``=``,
``<`` (and the other comparisons), ``LIKE``, ``IN``, ``ORDER BY``,
``GROUP BY``, ``DISTINCT``, ``UNION`` (and the other set operations), ``MIN``,
``MAX``, a ``PRIMARY KEY``, ``UNIQUE`` and an index. There are three
collations, in ``INFORMATION_SCHEMA``:

.. list-table::
  :header-rows: 1

  * - Collation
    - Description

  * - ``UCS_BASIC``
    - The order of the Unicode code points, with ``PAD SPACE``: a shorter
      string is padded with spaces, so ``'a' = 'a '``. This is the default.
      The name is from the SQL standard.

  * - ``UCS_BASIC_NO_PAD``
    - The same, but with ``NO PAD``: spaces at the end are characters, so
      ``'a' < 'a '``.

  * - ``UCS_BASIC_CI``
    - Case-insensitive, with ``PAD SPACE``. Each character is compared after
      the simple case folding of Unicode 16.0 (``CaseFolding.txt``), so
      ``'ÄB' = 'äb'``. Characters with the same folding are in the order of
      the code points of the folding.

A column can have a collation, after its data type. The ``COLLATE`` can also
be after the default and the constraints of the column, such as
``x VARCHAR(10) NOT NULL COLLATE ucs_basic_ci``, but not in both places. A
generated column needs a data type for it. So can a ``CAST``, which is a vsql
extension (``V303-02``, see :doc:`sql-flagging`). A ``COLLATE`` after an
expression chooses the collation of a comparison:

.. code-block:: sql

  CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
  INSERT INTO t (x) VALUES ('a'), ('B'), ('A');
  SELECT x FROM t WHERE x = 'a';
  SELECT x FROM t WHERE x COLLATE ucs_basic = 'a';
  VALUES CAST('a' AS VARCHAR(5) COLLATE ucs_basic_ci) = 'A';
  -- msg: CREATE TABLE 1
  -- msg: INSERT 3
  -- X: a
  -- X: A
  -- X: a
  -- COL1: TRUE

A collation name without a schema is in ``INFORMATION_SCHEMA``. A collation
that doesn't exist is an error ``42704``. :doc:`create-collation` makes a new
collation in a schema, which a column or a ``CAST`` (or a ``COLLATE`` after an
expression) uses with its schema, such as ``COLLATE public.ci``. A
``COLLATE`` of a value that isn't a string is an error ``42804``.

The collation of a comparison is chosen like this (see the SQL standard,
9.15, "Collation determination"):

1. A ``COLLATE`` after an expression (an explicit collation). Two different
   explicit collations are an error ``42601``.
2. The collation of the connection, if :doc:`set-collation` set one.
3. The collation of a column, or of a ``CAST`` (an implicit collation). The
   result of a function (such as ``UPPER``) or of ``||`` has the collation of
   its string. Two different implicit collations, such as two columns, are an
   error ``42601``. A ``CASE`` (or ``UNION``) of two different implicit
   collations has no collation, and comparing it is an error ``42601`` unless
   a ``COLLATE`` chooses one.
4. Otherwise, the default collation, ``UCS_BASIC``.

``COLLATION FOR (expr)`` is the name of the collation of a character string,
such as ``INFORMATION_SCHEMA.UCS_BASIC``. It's the collation of the
expression, so the collation of the connection doesn't change it, and it's
never ``NULL``:

.. code-block:: sql

  CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic_ci);
  INSERT INTO t (x) VALUES ('a');
  SELECT COLLATION FOR (x) AS c FROM t;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- C: INFORMATION_SCHEMA.UCS_BASIC_CI

Each key of a ``PRIMARY KEY``, ``UNIQUE`` constraint or index has the
collation of its column, so ``'a'`` and ``'A'`` are duplicates for
``UCS_BASIC_CI``. The row keeps the value as it was inserted. A comparison
with a different collation (such as a ``COLLATE``) can't use the key, so it
reads all of the rows (see :doc:`explain`).

A ``COLLATE`` on an expression is not stored in the database file, but the
collation of a column is. The first collation of a database file (made by
:doc:`create-collation`) raises its Write Version to 9 (see
:doc:`file-format`).

Notes
-----

.. [1] When an alias is used, the type will always show as the original type.

.. [2] A character uses 1 to 4 bytes in UTF-8. A type that allows for ``NULL``
   uses 1 extra byte, and a ``NULL`` value only uses that byte.
