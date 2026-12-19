.. vernacular: checked

Quoting and Escaping Functions
==============================

.. contents::
   :local:
   :depth: 1

Quoting and escaping functions make a string safe to use in SQL or in a pattern.
``QUOTE`` and ``QUOTE_IDENT`` make a literal or an identifier, and
``UNQUOTE_IDENT`` gives the name of an identifier again. ``LIKE_ESCAPE`` and
``SIMILAR_ESCAPE`` make a pattern that matches only the string itself (see
:doc:`expressions`). They are vsql extensions (see :doc:`sql-flagging`).

LIKE_ESCAPE
^^^^^^^^^^^

.. code-block:: sql

   LIKE_ESCAPE(string CHARACTER VARYING) CHARACTER VARYING
   LIKE_ESCAPE(string CHARACTER VARYING, escape_character CHARACTER VARYING) CHARACTER VARYING

Returns ``STRING`` with an escape character before each ``%``, ``_`` and
escape character. Thus, the result is a ``LIKE`` pattern that matches only
``STRING`` itself, when the ``LIKE`` has the same ``ESCAPE``. Use it for a
pattern that is made from a column or a parameter, which could have a ``%`` or
a ``_`` that would match too much.

``ESCAPE_CHARACTER`` is a backslash (``\``) if it is not given. It must be
exactly one character, otherwise it is a ``22019`` invalid escape character
error, the same as for ``ESCAPE``. A ``LIKE`` has no escape character without
``ESCAPE``, so remember to add ``ESCAPE '\'``. If an argument is ``NULL``, the
result is ``NULL``.

Each character is escaped only once, which is the same as escaping the escape
character first. The result is a ``CHARACTER VARYING``. See also
`SIMILAR_ESCAPE`_.

``LIKE_ESCAPE`` is a vsql extension flagged by ``V404-24`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES LIKE_ESCAPE('100%_x');
  -- COL1: 100\%\_x

  VALUES LIKE_ESCAPE('50%!', '!');
  -- COL1: 50!%!!

  VALUES '100% sure' LIKE LIKE_ESCAPE('100%') || '%' ESCAPE '\';
  -- COL1: TRUE

  VALUES '1000 sure' LIKE LIKE_ESCAPE('100%') || '%' ESCAPE '\';
  -- COL1: FALSE

**Compatibility**

- **SQL standard:** not standard, and there is no standard way. ``REPLACE``
  (also not standard) can escape the escape character, and then ``%`` and
  ``_``.
- **Other databases:** no equivalent in PostgreSQL, MySQL, SQLite, Oracle, SQL
  Server or DuckDB. DuckDB's ``like_escape(string, pattern, escape)`` is
  different: it is ``string LIKE pattern ESCAPE escape``.

QUOTE
^^^^^

.. code-block:: sql

   QUOTE(value) CHARACTER VARYING

Returns an SQL literal that results in the same value, and the same kind of
type, when it is used in a statement. It is for building SQL, such as an
``INSERT`` for each row of a table:

.. list-table::
  :header-rows: 1

  * - Value
    - Result

  * - Character string
    - ``'O''Reilly'``: in single quotes, with each ``'`` doubled. The padding
      of a ``CHARACTER(n)`` is kept, and other characters are kept as they are.

  * - Exact number
    - ``42``, ``-7`` or ``1.50``, with the scale of the value.

  * - ``REAL`` or ``DOUBLE PRECISION``
    - ``1.5e0``, the shortest form that results in the same number, with an
      exponent so that it is approximate.

  * - ``DECFLOAT``
    - ``CAST('1.5' AS DECFLOAT(34))``, since there is no ``DECFLOAT`` literal.

  * - ``BOOLEAN``
    - ``TRUE`` or ``FALSE``.

  * - Date, time or timestamp
    - ``DATE '2026-11-17'``, ``TIME '12:30:00'`` or
      ``TIMESTAMP '2026-11-17 12:30:00.123456+10:00'``.

  * - Interval
    - ``INTERVAL '1-02' YEAR(2) TO MONTH``.

  * - Binary string
    - ``X'DEADBEEF'``.

  * - ``NULL`` of any type
    - ``NULL``, the word, not a ``NULL`` value.

The result is a ``CHARACTER VARYING``, or a ``CHARACTER LARGE OBJECT`` for a
``CHARACTER LARGE OBJECT`` or ``BINARY LARGE OBJECT``.

The value is the same, but the declared type might not be: ``QUOTE`` of a
``SMALLINT`` is an ``INTEGER`` literal, and ``NULL`` has no type. That does not
matter in an ``INSERT`` or ``UPDATE``, because the value is stored as the type
of the column.

``QUOTE`` is a vsql extension flagged by ``V404-14`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES QUOTE('O''Reilly');
  -- COL1: 'O''Reilly'

  VALUES QUOTE(42);
  -- COL1: 42

  VALUES QUOTE(DATE '2026-11-17');
  -- COL1: DATE '2026-11-17'

  VALUES QUOTE(CAST(NULL AS INTEGER));
  -- COL1: NULL

  VALUES 'INSERT INTO t VALUES (' || QUOTE(1) || ', ' || QUOTE('a''b') || ');';
  -- COL1: INSERT INTO t VALUES (1, 'a''b');

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - SQLite: ``quote``, the same for the types that SQLite has.
  - MySQL: ``QUOTE``, which escapes with a backslash, and only for strings.
  - PostgreSQL: ``quote_nullable``, which is always a string literal (such as
    ``'42'``), and ``quote_literal``, which is ``NULL`` for ``NULL``.

QUOTE_IDENT
^^^^^^^^^^^

.. code-block:: sql

   QUOTE_IDENT(name CHARACTER VARYING) CHARACTER VARYING

Returns a delimited identifier: the name in double quotes, with each ``"``
doubled. It always adds the quotes, so the name keeps its case (a name that
is not quoted is upper case) and can be a reserved word. A qualified name is not
split, so ``QUOTE_IDENT('s.t')`` is ``"s.t"``, which is one name. Use
``QUOTE_IDENT(s) || '.' || QUOTE_IDENT(t)`` instead.

If the name is ``NULL``, the result is ``NULL``. An empty name is a ``22023``
error (invalid parameter value), because an identifier cannot be empty.

``QUOTE_IDENT`` is a vsql extension flagged by ``V404-15`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES QUOTE_IDENT('Order Details');
  -- COL1: "Order Details"

  VALUES QUOTE_IDENT('a"b');
  -- COL1: "a""b"

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``quote_ident``, which only adds the quotes when they are
    needed.
  - SQL Server: ``QUOTENAME``, with ``[ ]``.
  - MySQL: ``sys.quote_identifier``, with backticks.

SIMILAR_ESCAPE
^^^^^^^^^^^^^^

.. code-block:: sql

   SIMILAR_ESCAPE(string CHARACTER VARYING) CHARACTER VARYING
   SIMILAR_ESCAPE(string CHARACTER VARYING, escape_character CHARACTER VARYING) CHARACTER VARYING

Returns ``STRING`` with an escape character before each special character of a
``SIMILAR TO`` pattern (``%``, ``_``, ``|``, ``*``, ``+``, ``?``, ``{``,
``(``, ``)``, ``[``, ``]``, ``^`` and ``-``) and before each escape character.
Thus, the result is a ``SIMILAR TO`` pattern that matches only ``STRING``
itself, when the ``SIMILAR TO`` has the same ``ESCAPE``. Use it for a pattern
from a column or a parameter, such as ``C++``. Without it, such a pattern can be
an invalid regular expression (``2201B``), or match too much.

No other character is escaped, such as ``}``, ``.`` or ``:``, because an escape
character before them is an invalid regular expression (``2201B``).

``ESCAPE_CHARACTER`` is a backslash (``\``) if it is not given, and must be
exactly one character (``22019``), the same as for `LIKE_ESCAPE`_. Each
character is escaped only once. If an argument is ``NULL``, the result is
``NULL``. The result is a ``CHARACTER VARYING``.

``SIMILAR_ESCAPE`` is a vsql extension flagged by ``V404-25`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES SIMILAR_ESCAPE('Guns (N) Roses');
  -- COL1: Guns \(N\) Roses

  VALUES SIMILAR_ESCAPE('C++ {1}.', '!');
  -- COL1: C!+!+ !{1}.

  VALUES ' C++ ' SIMILAR TO '% ' || SIMILAR_ESCAPE('C++') || ' %' ESCAPE '\';
  -- COL1: TRUE

  VALUES 'Guns N Roses' SIMILAR TO '%[^a-zA-Z0-9]' || SIMILAR_ESCAPE('(N)') || '[^a-zA-Z0-9]%' ESCAPE '\';
  -- COL1: FALSE

**Compatibility**

- **SQL standard:** not standard, and there is no standard way. ``REPLACE``
  (also not standard) can escape the escape character, and then each special
  character.
- **Other databases:** no equivalent in PostgreSQL, MySQL, SQLite, Oracle, SQL
  Server or DuckDB.

UNQUOTE_IDENT
^^^^^^^^^^^^^

.. code-block:: sql

   UNQUOTE_IDENT(name CHARACTER VARYING) CHARACTER VARYING
   UNQUOTE_IDENT(name CHARACTER VARYING, n BIGINT) CHARACTER VARYING

Returns the name of one part of an identifier, without the quotes. It is the
opposite of ``QUOTE_IDENT``. The identifier can be a chain of parts with a
``.`` between them, such as ``"PUBLIC"."PRODUCTS"."NAME"``. ``n`` is the
position of the part, from 1, and the default is 1. When ``n`` is negative,
the position is from the end, so -1 is the last part.

A part in double quotes keeps its case, each ``""`` in it is one ``"``, and a
``.`` in it does not split the name. A part without quotes is in upper case, as
in SQL, so ``UNQUOTE_IDENT('foo')`` is ``FOO``.

If a part with that position does not exist, or an argument is ``NULL``, the
result is ``NULL``. A position of 0 is a ``22023`` error (invalid parameter
value). Text that is not an identifier is the same error. Examples are an empty
part, a double quote that is not closed, or a space that is not in double
quotes.

``UNQUOTE_IDENT`` is a vsql extension flagged by ``V404-29`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES UNQUOTE_IDENT('"Order Details"');
  -- COL1: Order Details

  VALUES UNQUOTE_IDENT('"PUBLIC"."my table"."a.b"', 2);
  -- COL1: my table

  VALUES UNQUOTE_IDENT('"PUBLIC"."my table"."a.b"', -1);
  -- COL1: a.b

  VALUES UNQUOTE_IDENT('foo.bar', 2);
  -- COL1: BAR

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``parse_ident``, which returns all of the parts as an array.
  - SQL Server: ``PARSENAME``, which counts the parts from the end and has a
    maximum of four parts.
