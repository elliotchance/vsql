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
error.

Comparisons
-----------

``JSON`` values can't be compared yet, so a ``JSON`` can't be used with ``=``,
``<`` or ``IN`` (``42883``), or in ``ORDER BY``, ``GROUP BY``, ``DISTINCT``,
``MIN``, ``MAX`` or a ``UNION`` (``42601``). It also can't be in a
``PRIMARY KEY``, ``UNIQUE`` constraint, ``FOREIGN KEY`` or index. These are
Features T879, T880 and T881.

There's no ``JSON`` literal, so the ``DEFAULT`` of a ``JSON`` column can only
be ``NULL``.
