.. vernacular: checked

Conditional Functions
=====================

.. contents::
   :local:
   :depth: 1

Conditional functions choose between values. Unlike other functions, their
result is not always ``NULL`` when an argument is ``NULL``. See also ``CASE`` in
:doc:`expressions`.

COALESCE
^^^^^^^^

.. code-block:: sql

   COALESCE(ANY, ANY, ...) ANY

``COALESCE`` returns the first value that is not ``NULL``. If all values are
``NULL``, the result is ``NULL``.

It needs a minimum of two values. Their types must be compatible (all character
strings, all numbers, all ``BOOLEAN``, or the same type of date or time).
Otherwise, it is a ``42804`` error. The type of the result can hold all of the
values. Thus, ``COALESCE(1, 2.5)`` is a ``NUMERIC``.

vsql examines the values in sequence. It does not calculate the values after
the first value that is not ``NULL``. Thus, ``COALESCE(1, 1 / 0)`` is 1, not an
error.

``COALESCE(x, y)`` is the same as:

.. code-block:: sql

  CASE WHEN x IS NOT NULL THEN x ELSE y END

**Examples**

.. code-block:: sql

  VALUES COALESCE(1, 2);
  -- COL1: 1

  VALUES COALESCE(CAST(NULL AS INTEGER), 2);
  -- COL1: 2

  VALUES COALESCE(1, 2.5);
  -- COL1: 1.0

  VALUES COALESCE(1, 'a');
  -- error 42804: data type mismatch in argument 2 of COALESCE: expected INTEGER but got CHARACTER(1)

**Compatibility**

- **SQL standard:** Core SQL (F261-04).
- **Other databases:** ``COALESCE`` in all of them. There are also versions
  with two arguments: ``IFNULL`` (MySQL, SQLite), ``ISNULL`` (SQL Server) and
  ``NVL`` (Oracle).

GREATEST
^^^^^^^^

.. code-block:: sql

   GREATEST(ANY, ANY, ...) ANY

``GREATEST`` returns the largest of the values. If a value is ``NULL``, the
result is ``NULL``.

It needs a minimum of two values, and vsql must be able to compare them.
Otherwise, it is a ``42883`` error. Like ``COALESCE``, the type of the result
can hold all of the values. Thus, ``GREATEST(1, 2.5)`` is a ``NUMERIC``.

Strings that are different only in the spaces at their end are equal, such as
``'a'`` and ``'a '``. Thus, the result can be either one. For this reason, a
``CHECK`` constraint or a generated column cannot use ``GREATEST`` of strings
(or of times with a time zone).

See also `LEAST`_.

**Examples**

.. code-block:: sql

  VALUES GREATEST(1, 3, 2);
  -- COL1: 3

  VALUES GREATEST(1, CAST(NULL AS INT));
  -- COL1: NULL

**Compatibility**

- **SQL standard:** T054 (GREATEST and LEAST).
- **Other databases:** ``GREATEST`` in MySQL, PostgreSQL and SQL Server, but
  PostgreSQL ignores ``NULL`` values. SQLite uses ``MAX`` with more than one
  argument.

IF
^^

.. code-block:: sql

   IF(BOOLEAN, ANY, ANY) ANY

``IF(condition, then_value, else_value)`` returns ``then_value`` if the
condition is ``TRUE``. Otherwise, it returns ``else_value``. A condition that is
``FALSE`` or ``UNKNOWN`` (``NULL``) returns ``else_value``.

The condition must be a ``BOOLEAN`` (a search condition, such as
``x > 0 AND y IS NOT NULL``). Otherwise, it is a ``42804`` error. The types of
the two values must be compatible. Like ``COALESCE``, the type of the result
can hold the two values. It needs exactly three arguments.

vsql calculates only the value that it selects. Thus, ``IF(x = 0, 0, 1 / x)``
does not divide by zero.

``IF(c, x, y)`` is the same as:

.. code-block:: sql

  CASE WHEN c THEN x ELSE y END

``IF`` is a vsql extension flagged by ``V401-01`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES IF(1 < 2, 'yes', 'no');
  -- COL1: yes

  VALUES IF(CAST(NULL AS BOOLEAN), 1, 0);
  -- COL1: 0

  VALUES IF(TRUE, 1, 2.5);
  -- COL1: 1.0

**Compatibility**

- **SQL standard:** not standard. Use ``CASE``.
- **Other databases:** ``IF`` in MySQL, ``IIF`` in SQL Server and SQLite (where
  ``IF`` is another name for it). PostgreSQL and Oracle use ``CASE``.

LEAST
^^^^^

.. code-block:: sql

   LEAST(ANY, ANY, ...) ANY

``LEAST`` returns the smallest of the values. If a value is ``NULL``, the
result is ``NULL``.

It needs a minimum of two values, and vsql must be able to compare them.
Otherwise, it is a ``42883`` error. Like ``COALESCE``, the type of the result
can hold all of the values. Thus, ``LEAST(1, 2.5)`` is a ``NUMERIC``.

Strings that are different only in the spaces at their end are equal, such as
``'a'`` and ``'a '``. Thus, the result can be either one. For this reason, a
``CHECK`` constraint or a generated column cannot use ``LEAST`` of strings (or
of times with a time zone).

See also `GREATEST`_.

**Examples**

.. code-block:: sql

  VALUES LEAST('b', 'a', 'c');
  -- COL1: a

  VALUES LEAST(1, CAST(NULL AS INT));
  -- COL1: NULL

**Compatibility**

- **SQL standard:** T054 (GREATEST and LEAST).
- **Other databases:** ``LEAST`` in MySQL, PostgreSQL and SQL Server, but
  PostgreSQL ignores ``NULL`` values. SQLite uses ``MIN`` with more
  than one argument.

NULLIF
^^^^^^

.. code-block:: sql

   NULLIF(ANY, ANY) ANY

``NULLIF(VALUE1, VALUE2)`` returns ``NULL`` if ``VALUE1`` and ``VALUE2`` are
equal. Otherwise, it returns ``VALUE1``. The result has the type of ``VALUE1``.

vsql compares the values with ``=``. Thus, ``1`` and ``1.0`` are equal, and
``'a'`` and ``'a '`` are equal. Their types must be compatible. Otherwise, it is
a ``42804`` error. If one of the values is ``NULL``, they are not equal, and
the result is ``VALUE1``.

Use ``NULLIF`` to prevent a division by zero. When ``y`` is 0,
``x / NULLIF(y, 0)`` is ``NULL``, not an error.

``NULLIF(x, y)`` is the same as:

.. code-block:: sql

  CASE WHEN x = y THEN NULL ELSE x END

**Examples**

.. code-block:: sql

  VALUES NULLIF(123, 123);
  -- COL1: NULL

  VALUES NULLIF(123, 456);
  -- COL1: 123

  VALUES NULLIF(1, 1.0);
  -- COL1: NULL

**Compatibility**

- **SQL standard:** Core SQL (F261-03).
- **Other databases:** ``NULLIF`` in all of them.
