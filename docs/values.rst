VALUES
======

A ``VALUES`` statement is used to create one or more rows that can be used as a
virtual table.

.. contents::

Syntax
------

.. code-block:: text

  VALUES <expression>, ...
  VALUES ( <expression> , <expression>, ... ), ...
  VALUES ROW(<expression>, ...), ...
  [ OFFSET <integer> { ROW | ROWS } ]
  [ FETCH { FIRST | NEXT } [ <integer> | <number> PERCENT ] { ROW | ROWS } { ONLY | WITH TIES } ]

``VALUES 1, 2`` is two rows of one column. Use parentheses or ``ROW`` for more
than one column in a row: ``VALUES (1, 2)`` and ``VALUES ROW(1, 2)`` are the
same, and the rows of a ``VALUES`` can use either. ``(1)`` is only an expression
in parentheses, so ``VALUES (1)`` is one column.

Unlike in :doc:`insert`, ``NULL`` and ``DEFAULT`` can't be a value in a row
because there's no column to get a type from, which is an error ``42601``. Use
``CAST(NULL AS INT)`` instead.

Columns
-------

For each *expression*, the names ``COL1``, ``COL2``, etc. will be used. The
names of the columns cannot be overridden directly in the ``VALUES`` statement,
but rather need to be wrapped in a ``SELECT``:

.. code-block:: sql

  SELECT * FROM (VALUES ROW(1, 2, 3)) AS t1 (foo, bar, baz);

Every row must have the same number of columns, and the values in each column
must have compatible types (all character strings, all numbers, all ``BOOLEAN``
or the same kind of date or time). The column has a type that can hold all of
them, such as ``INTEGER`` for ``VALUES 1, 200000`` (see
:ref:`type-conversion:Combined Types`).

EXPLAIN
-------

The query planner uses a plan operation for the ``VALUES`` and it can be
explained:

.. code-block:: sql

  EXPLAIN VALUES ROW('hello', 1.22);
  -- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER(5), COL2 NUMERIC(3, 2)) = ROW('hello', 1.22)

  EXPLAIN SELECT *
  FROM (VALUES ROW(123, 'hi'), ROW(456, 'there')) AS foo (bar, baz);
  -- STEP: 1 DESCRIPTION: VALUES (BAR INTEGER, BAZ CHARACTER(5)) = ROW(123, 'hi'), ROW(456, 'there')
  -- STEP: 2 DESCRIPTION: Use the rows of step 1 as FOO
  -- STEP: 3 DESCRIPTION: Calculate BAR, BAZ from step 2

Examples
--------

.. code-block:: sql

  VALUES ROW('cool', 12.3);
  -- COL1: cool COL2: 12.3

  VALUES (1, 'a'), (2, 'b');
  -- COL1: 1 COL2: a
  -- COL1: 2 COL2: b

  SELECT * FROM (VALUES ROW(1, 'foo', TRUE));
  -- COL1: 1 COL2: foo COL3: TRUE

  SELECT * FROM (VALUES ROW(1, 'foo', TRUE)) AS t1 (abc, col2, "f");
  -- ABC: 1 COL2: foo f: TRUE

  SELECT * FROM (VALUES ROW(123, 'hi'), ROW(456, 'there'));
  -- COL1: 123 COL2: hi
  -- COL1: 456 COL2: there

See Also
--------

- :doc:`insert`
- :doc:`select`
