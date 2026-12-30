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
    - When a different object uses the cast

  * - ``RESTRICT`` (the default)
    - The error is ``2BP01``, and nothing changes.

  * - ``CASCADE``
    - vsql also drops the objects that use the cast.

``CASCADE`` drops these objects:

- Each view, SQL function and procedure that uses the cast.
- Each different cast whose function uses the cast.
- Each **table** that has a ``CHECK`` constraint that uses the cast, with all of its
  rows. This is the rule of the SQL standard. To keep the table, drop the constraint
  first.
- Each domain that has a ``CHECK`` constraint that uses the cast.
- Each object that uses one of these objects, and each ``FOREIGN KEY`` that references
  one of the tables.

You cannot drop a cast that a generated column uses, also with ``CASCADE``. This also
applies to a ``CHECK`` or a generated column that calls one of the functions. Drop the
constraint or the column first.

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
    - A different object uses the cast, and the statement does not have
      ``CASCADE``. Or, ``CASCADE`` cannot drop the object.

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
