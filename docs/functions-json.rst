JSON Functions
==============

.. contents::
   :local:
   :depth: 1

JSON functions make a ``JSON`` value from JSON text, and find items in a
``JSON`` with an SQL/JSON path, such as ``'lax $.items[0].price'``. See
:doc:`json` for the ``JSON`` type and the SQL/JSON paths.

Their arguments aren't only values, so they have the syntax of the SQL
standard rather than the usual syntax of a function. The order of the members
of an object is implementation-dependent, so they're ``NOT DETERMINISTIC`` and
can't be in a ``CHECK`` constraint or a generated column.

JSON
^^^^

.. code-block:: sql

   JSON(text CHARACTER VARYING [FORMAT JSON]) JSON

Parses JSON text (RFC 8259) into a ``JSON`` value. The text must be one JSON
value, with only white space around it. Otherwise it's a ``22032`` error, with
the position of the first character that isn't valid. ``JSON(NULL)`` is
``NULL``, but ``JSON('null')`` is the JSON ``null``.

A character string can't be cast or assigned to a ``JSON``, so this is the way
to make a ``JSON`` from text. See :doc:`json` for the numbers, strings and
limits.

**Examples**

.. code-block:: sql

  VALUES JSON(' [1, "two", {"three": 3}] ');
  -- COL1: [1,"two",{"three":3}]

  VALUES JSON('{"a": 1,}');
  -- error 22032: invalid JSON text: expected a string for the key at position 9

**Compatibility**

- **SQL standard:** T801 (JSON data type). An explicit ``FORMAT JSON`` is T851.
- **Other databases:**

  - PostgreSQL: ``'...'::jsonb`` (``JSON()`` since PostgreSQL 16).
  - MySQL: ``CAST('...' AS JSON)``.
  - SQLite: ``json('...')`` or ``jsonb('...')``.
  - SQL Server: ``JSON`` is only text in an ``NVARCHAR`` (``ISJSON`` checks
    it). SQL Server 2025 has a ``json`` type.
  - Oracle: ``JSON('...')`` (Oracle 21c).

JSON_EXISTS
^^^^^^^^^^^

.. code-block:: sql

   JSON_EXISTS(context JSON or CHARACTER VARYING [FORMAT JSON], path [PASSING value [FORMAT JSON] AS name, ...]) BOOLEAN
   JSON_EXISTS(context, path ... { TRUE | FALSE | UNKNOWN | ERROR } ON ERROR) BOOLEAN

``TRUE`` if the SQL/JSON path finds at least one item in the ``JSON``, and
``FALSE`` if it finds none. It's ``UNKNOWN`` if the ``JSON`` is ``NULL``.

An error of the path (such as ``'lax $ * 2'`` of a string) is ``FALSE``, unless
``ON ERROR`` is ``TRUE``, ``FALSE``, ``UNKNOWN`` or ``ERROR``. The path must be
a character string literal, and ``PASSING`` gives the values of its variables.
See :doc:`json` for the paths.

**Examples**

.. code-block:: sql

  VALUES JSON_EXISTS(JSON('{"a": [1]}'), 'lax $.a[0]');
  -- COL1: TRUE

  VALUES JSON_EXISTS(JSON('"a"'), 'lax $ * 2' ERROR ON ERROR);
  -- error 22038: singleton SQL/JSON item required

**Compatibility**

- **SQL standard:** T821 (Basic SQL/JSON query operators). ``PASSING`` is T823,
  ``ON ERROR`` is T825, JSON text is T803 and an explicit ``FORMAT JSON`` of a
  ``JSON`` is T851.
- **Other databases:**

  - PostgreSQL: ``JSON_EXISTS`` (PostgreSQL 17).
  - MySQL: ``JSON_CONTAINS_PATH(j, 'one', path)``.
  - SQLite: ``json_type(j, path) IS NOT NULL``.
  - SQL Server: ``JSON_PATH_EXISTS`` (SQL Server 2022).
  - Oracle: ``JSON_EXISTS``.

JSON_QUERY
^^^^^^^^^^

.. code-block:: sql

   JSON_QUERY(context JSON [FORMAT JSON], path [PASSING value [FORMAT JSON] AS name, ...]) JSON
   JSON_QUERY(context CHARACTER VARYING [FORMAT JSON], path ...) CHARACTER VARYING(10485760)
   JSON_QUERY(context, path ... RETURNING type [FORMAT JSON] [wrapper WRAPPER] [quotes QUOTES [ON SCALAR STRING]] [behavior ON EMPTY] [behavior ON ERROR]) type

   type: JSON or a character string type
   quotes: KEEP | OMIT

   wrapper: WITHOUT [ARRAY] | WITH [CONDITIONAL | UNCONDITIONAL] [ARRAY]
   behavior: NULL | ERROR | EMPTY ARRAY | EMPTY OBJECT

The ``JSON`` value that the SQL/JSON path finds in the ``JSON``, which can also
be an array or an object. The JSON ``null`` is the JSON ``null``, not ``NULL``.
``RETURNING`` can be ``JSON`` or a character string type, which is the JSON
text of the value. ``OMIT QUOTES`` returns the characters of a string, rather
than its JSON text.

The path must find one item. A wrapper puts the items in an array, so the path
can find any number of them. ``WITHOUT ARRAY WRAPPER`` (the default) doesn't
use an array, ``WITH ARRAY WRAPPER`` (or ``WITH UNCONDITIONAL``) always does,
and ``WITH CONDITIONAL ARRAY WRAPPER`` only does when there's more than one
item.

When the path finds nothing, the result is ``NULL``, even with a wrapper. When
there's an error, the result is also ``NULL``. ``ON EMPTY`` and ``ON ERROR``
change this, and each is ``NULL``, ``ERROR``, ``EMPTY ARRAY`` or
``EMPTY OBJECT``. The path must be a character string literal, and ``PASSING``
gives the values of its variables. See :doc:`json` for the paths.

**Examples**

.. code-block:: sql

  VALUES JSON_QUERY(JSON('{"tags": ["a", "b"]}'), 'lax $.tags');
  -- COL1: ["a","b"]

  VALUES JSON_QUERY(JSON('{"items": [{"id": 1}, {"id": 2}]}'), 'lax $.items[*].id' WITH ARRAY WRAPPER);
  -- COL1: [1,2]

  VALUES JSON_QUERY(JSON('{}'), 'lax $.tags' EMPTY ARRAY ON EMPTY);
  -- COL1: []

  VALUES JSON_QUERY(JSON('"abc"'), 'lax $' RETURNING VARCHAR(20) OMIT QUOTES);
  -- COL1: abc

**Compatibility**

- **SQL standard:** T828 (JSON_QUERY). A wrapper is T829, ``PASSING`` is T823,
  ``ON EMPTY`` and ``ON ERROR`` are T825, JSON text is T803 and an explicit
  ``FORMAT JSON`` of a ``JSON`` is T851.
- **Other databases:**

  - PostgreSQL: ``JSON_QUERY`` (PostgreSQL 17).
  - MySQL: ``JSON_EXTRACT(j, path)`` or ``j -> path``.
  - SQLite: ``json_extract(j, path)`` or ``j -> path``.
  - SQL Server: ``JSON_QUERY``, without ``RETURNING`` or ``PASSING``.
  - Oracle: ``JSON_QUERY``.

JSON_VALUE
^^^^^^^^^^

.. code-block:: sql

   JSON_VALUE(context JSON or CHARACTER VARYING [FORMAT JSON], path [PASSING value [FORMAT JSON] AS name, ...]) CHARACTER VARYING(10485760)
   JSON_VALUE(context, path ... RETURNING type) type
   JSON_VALUE(context, path ... [behavior ON EMPTY] [behavior ON ERROR]) type

   behavior: NULL | ERROR | DEFAULT value

The SQL value of the one scalar (a string, number or boolean) that the SQL/JSON
path finds in the ``JSON``. Without ``RETURNING``, it's a
``CHARACTER VARYING(10485760)``. ``RETURNING`` can be another character string,
number, ``BOOLEAN`` or datetime type, which the scalar is cast to. The JSON
``null`` is ``NULL``.

When the path finds nothing, the result is ``NULL``, unless ``ON EMPTY`` is
``ERROR`` or ``DEFAULT`` with a value. When there's an error (such as the path
finding more than one item, or an array), the result is ``NULL``, unless
``ON ERROR`` is ``ERROR`` or ``DEFAULT``. The path must be a character string
literal, and ``PASSING`` gives the values of its variables. See :doc:`json` for
the paths.

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('{"price": 9.99}'), 'lax $.price' RETURNING NUMERIC(10, 2));
  -- COL1: 9.99

  VALUES JSON_VALUE(JSON('{}'), 'lax $.a' DEFAULT 'none' ON EMPTY);
  -- COL1: none

  VALUES JSON_VALUE(JSON('[1, 2]'), 'lax $[*]' ERROR ON ERROR);
  -- error 22034: more than one SQL/JSON item

**Compatibility**

- **SQL standard:** T821 (Basic SQL/JSON query operators). ``PASSING`` is T823,
  ``ON EMPTY`` and ``ON ERROR`` are T825, a ``DEFAULT`` that isn't a literal is
  T826, JSON text is T803 and an explicit ``FORMAT JSON`` of a ``JSON`` is
  T851.
- **Other databases:**

  - PostgreSQL: ``JSON_VALUE`` (PostgreSQL 17).
  - MySQL: ``JSON_VALUE``, without ``PASSING`` (MySQL 8.0.21).
  - SQLite: ``json_extract(j, path)`` or ``j ->> path``.
  - SQL Server: ``JSON_VALUE``, without ``RETURNING`` or ``PASSING``.
  - Oracle: ``JSON_VALUE``.
