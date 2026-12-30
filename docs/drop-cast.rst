DROP CAST
=========

``DROP CAST`` deletes a user-defined cast (see :doc:`create-cast`). An explicit
``CAST`` between the two types then uses the built-in conversion again.

.. contents::

Syntax
------

.. code-block:: text

  DROP CAST ( <source data type> AS <target data type> ) [ CASCADE | RESTRICT ]

The cast can be permanent or temporary (see :ref:`create-cast:Temporary Casts`).

vsql ignores the length and precision of the two data types, but not the qualifier
of an interval.

.. list-table::
  :header-rows: 1

  * - Option
    - When a view, an SQL function or a procedure uses the cast

  * - ``RESTRICT`` (the default)
    - The error is ``2BP01``, and nothing changes.

  * - ``CASCADE``
    - vsql also drops those views, functions and procedures, and the ones that use
      them.

You cannot drop a cast that a ``CHECK`` constraint of a table or domain uses, or a
generated column, also with ``CASCADE``. Drop the constraint or the column first. In
the SQL standard, ``CASCADE`` drops the table.

The SQL standard must have ``CASCADE`` or ``RESTRICT``. vsql also accepts a
statement without them, which is the same as ``RESTRICT``. The SQL flagger flags
this with ``V120-01`` (see :doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - A view, an SQL function or a procedure uses the cast, and the statement
      does not have ``CASCADE``. Or, a table or domain uses the cast.

  * - ``42704``
    - There is no user-defined cast between the two types.

Examples
--------

.. code-block:: sql

  CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
  DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
  -- msg: CREATE CAST 1
  -- msg: DROP CAST 1

  DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
  -- error 42704: no such cast: CHARACTER VARYING AS INTEGER

See Also
--------

- :doc:`create-cast`
- :doc:`type-conversion`
