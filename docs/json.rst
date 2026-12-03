JSON
====

.. contents::

JSON Type
---------

A ``JSON`` column (or value) holds a JSON value: an object, an array, a string,
a number, ``true``, ``false`` or ``null``. It's the ``JSON`` type of SQL:2023
(Feature T801):

.. code-block:: sql

  CREATE TABLE events (id INT, payload JSON);
  -- msg: CREATE TABLE 1

  INSERT INTO events VALUES (1, JSON('{"type": "click", "at": [10, 20]}'));
  -- msg: INSERT 1

  SELECT * FROM events;
  -- ID: 1 PAYLOAD: {"type":"click","at":[10,20]}

A ``JSON`` value is shown as JSON text without any white space. The JSON
``null`` is a value, which is different from ``NULL``: a ``JSON`` column can be
``NULL``, or it can be the JSON ``null``.

A ``JSON`` is stored in a binary encoding (see :ref:`file-format:JSON Values`),
so it isn't parsed again when it's read.

Parsing JSON Text
-----------------

``JSON(text)`` parses a character string into a ``JSON``. The text must be one
JSON value (RFC 8259), with only white space around it. Otherwise it's a
``22032`` error, with the position of the first character that isn't valid:

.. code-block:: sql

  VALUES JSON(' [1, "two", {"three": 3}] ');
  -- COL1: [1,"two",{"three":3}]

  VALUES JSON('{"a": 1,}');
  -- error 22032: invalid JSON text: expected a string for the key at position 9

  VALUES JSON(CAST(NULL AS VARCHAR(10)));
  -- COL1: NULL

``JSON(NULL)`` is ``NULL``, but ``JSON('null')`` is the JSON ``null``.

A character string isn't a ``JSON``, so it must be parsed with ``JSON``. It
can't be stored in a ``JSON`` column, and it can't be cast to a ``JSON``. A
``JSON`` can only be cast to a ``JSON``, and can't be stored in any other kind
of column (see :doc:`type-conversion`).

Numbers
^^^^^^^

A number has the type of an SQL literal with the same characters (see
:doc:`numbers`):

- A number without an exponent is exact, and keeps all of its digits, so
  ``1.50`` stays ``1.50``.
- A number with an exponent (such as ``1e2``) is approximate (a
  ``DOUBLE PRECISION``), so it's always shown with an exponent. One that's too
  large for a ``DOUBLE PRECISION`` is a ``22003`` error.

.. code-block:: sql

  VALUES JSON('[12, 1.50, 123456789012345678901234567890, 1e2]');
  -- COL1: [12,1.50,123456789012345678901234567890,100.0e0]

Strings
^^^^^^^

A string is stored without its escapes, and is shown with only a quote, a
backslash and the control characters escaped. A ``\u`` escape outside of the
Basic Multilingual Plane must be a surrogate pair:

.. code-block:: sql

  VALUES JSON('"caf\u00e9 \ud83d\ude00 \/ \t"');
  -- COL1: "café 😀 / \t"

Objects
^^^^^^^

The members of an object stay in the order of the text. An object can have
more than one member with the same key, and they're all kept:

.. code-block:: sql

  VALUES JSON('{"b": 1, "a": 2, "b": 3}');
  -- COL1: {"b":1,"a":2,"b":3}

Limits
^^^^^^

Arrays and objects can be nested up to 1000 deep. Deeper text is a ``54000``
error. An exact number can have up to 1000 digits (not counting a 0 before
the point), like a ``NUMERIC``. More is a ``22003`` error.

JSON Text and SQL/JSON Values
-----------------------------

JSON text (RFC 8259) and a ``JSON`` value aren't the same thing, which can be
confusing. RFC 8259 only describes text: which characters make a valid
document. The SQL standard has its own data model, the *SQL/JSON data model*,
and ``JSON(text)`` converts the text into it. A ``JSON`` value is an
*SQL/JSON item*, which is one of:

- An *SQL/JSON scalar*, which is an SQL value that isn't ``NULL``: a character
  string, a number, a ``BOOLEAN`` or a datetime.
- The *SQL/JSON null*, which is a value. It isn't the SQL ``NULL``.
- An *SQL/JSON array*, which is an ordered list of items.
- An *SQL/JSON object*, which is a collection of members. Each member is a key
  (a character string) and a value (an item).

So every number, string and literal in the text becomes an SQL value, with an
SQL type, and the rules of SQL apply to it, not only the rules of RFC 8259:

.. list-table::
  :header-rows: 1

  * - Topic
    - RFC 8259
    - SQL:2023 (and vsql)

  * - Numbers
    - A number is only text that matches the grammar. There's no type, no
      integer and no limit, though many programs read every number as a
      64-bit floating point number.
    - A number is the value of the SQL literal with the same characters (see
      `Numbers`_). ``1`` and ``1.50`` are exact, and keep their digits and
      scale. ``1e2`` is a ``DOUBLE PRECISION``. A number that no SQL type can
      hold is an error, such as ``1e309`` or an exact number with more than
      1000 digits.

  * - Integers
    - There are no integers.
    - There are no integers either: ``1`` is an exact number with a scale of
      0. vsql stores small exact numbers in less space, but that doesn't make
      them a different type.

  * - Strings
    - A string can have any escape, also ``\ud800`` without a pair, which
      isn't a character.
    - A string is an SQL character string, so it must be characters: an
      unpaired surrogate is a ``22032`` error, and a Unicode noncharacter
      (such as ``\uFFFF``) is a ``22029`` error.

  * - ``null``
    - One of three literals.
    - The SQL/JSON null, which is a value. A ``JSON`` column can be ``NULL``
      (no value) or the SQL/JSON null.

  * - Duplicate keys
    - The keys of an object should be unique, but what a program does with a
      duplicate is unpredictable.
    - Duplicate keys are allowed, and each implementation decides whether to
      keep them. vsql keeps all of them. ``WITH UNIQUE KEYS`` (which vsql
      doesn't support yet) rejects them.

  * - Order of members
    - An object has no order.
    - An object still has no order, and the order of its members is up to the
      implementation. vsql keeps the order of the text.

  * - Datetimes
    - There are no datetimes, only strings.
    - A scalar can be a datetime, but only from SQL (such as the SQL/JSON path
      language, which vsql doesn't support yet). Parsing text never makes
      one: ``"2024-01-01"`` is a string.

  * - Limits
    - Each program can limit the size, depth and range of what it reads.
    - The limits are implementation-defined: 1000 nested arrays and objects,
      and the limits of the SQL types for numbers.

  * - Text that comes out
    - \-
    - A ``JSON`` is shown as new JSON text, which isn't always the text it was
      parsed from: white space is removed, escapes that aren't needed are
      removed, and an approximate number is shown in its own form (``1E2``
      becomes ``100.0e0``). Parsing that text again gives the same value.

Comparing two ``JSON`` values also uses SQL rules, for each kind of value. Two
scalars that are equal SQL values are equivalent, so ``1``, ``1.0`` and ``1e0``
will be equal once vsql can compare them, even though they have different types
and are stored and shown differently.

Comparisons
-----------

``JSON`` values can't be compared yet, so a ``JSON`` can't be used with ``=``,
``<`` or ``IN`` (``42883``), or in ``ORDER BY``, ``GROUP BY``, ``DISTINCT``,
``MIN``, ``MAX`` or a ``UNION`` (``42601``). It also can't be in a
``PRIMARY KEY``, ``UNIQUE`` constraint, ``FOREIGN KEY`` or index. These are
Features T879, T880 and T881.

There's no ``JSON`` literal, so the ``DEFAULT`` of a ``JSON`` column can only
be ``NULL``.
