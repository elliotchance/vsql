.. vernacular: checked

VALUES
======

A ``VALUES`` statement makes one or more rows. You can use them as a virtual
table.

.. contents::

Syntax
------

.. code-block:: text

  VALUES <expression>, ...
  VALUES ( <expression> , <expression>, ... ), ...
  VALUES ROW(<expression>, ...), ...
  [ ORDER BY <expr> [ ASC | DESC ] [ NULLS { FIRST | LAST } ] , ... ]
  [ OFFSET <integer> { ROW | ROWS } ]
  [ FETCH { FIRST | NEXT } [ <integer> | <number> PERCENT ] { ROW | ROWS } { ONLY | WITH TIES } ]

``VALUES 1, 2`` is two rows of one column. For more than one column in a row,
use parentheses or ``ROW``. ``VALUES (1, 2)`` and ``VALUES ROW(1, 2)`` are the
same, and the rows of a ``VALUES`` can use the two forms. ``(1)`` is only an
expression in parentheses. Thus, ``VALUES (1)`` is one column.

``ORDER BY``, ``OFFSET`` and ``FETCH`` are the same as for :doc:`select`.

In :doc:`insert`, a value can be ``NULL`` or ``DEFAULT``. But in a ``VALUES``
query, these values cause a ``42601`` error, because there is no column to get a
type from. Use ``CAST(NULL AS INT)`` instead.

Columns
-------

The names of the columns are ``COL1``, ``COL2``, and so on. You cannot change
the names in the ``VALUES`` statement. To change them, put the ``VALUES`` in a
``SELECT``:

.. code-block:: sql

  SELECT * FROM (VALUES ROW(1, 2, 3)) AS t1 (foo, bar, baz);

Each row must have the same number of columns (otherwise, the result is a
``42601`` error). The values in each column must have compatible types
(otherwise, the result is a ``42804`` error). Compatible types are all
character strings, all numbers, all ``BOOLEAN``, or the same type of date or
time. The column has a type that can hold all of the values, such as
``INTEGER`` for ``VALUES 1, 200000``
(see :ref:`type-conversion:Combined Types`).

EXPLAIN
-------

The query planner uses a plan step for the ``VALUES``, and ``EXPLAIN`` shows
it (see :doc:`explain`):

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
