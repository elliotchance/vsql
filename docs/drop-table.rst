DROP TABLE
==========

``DROP TABLE`` deletes a table and all of its rows.

.. contents::

Syntax
------

.. code-block:: text

  DROP TABLE [ IF EXISTS ] <table_name> [ CASCADE | RESTRICT ]

Some objects can depend on a table:

- The ``FOREIGN KEY`` constraints of other tables that reference it (see
  :doc:`create-table`).
- The views that read it (see :doc:`create-view`).
- The procedures that use it (see :doc:`create-procedure`).

.. list-table::
  :header-rows: 1

  * - Option
    - When other objects depend on the table

  * - ``RESTRICT`` (the default)
    - The error is ``2BP01``, and nothing changes.

  * - ``CASCADE``
    - vsql also drops the ``FOREIGN KEY`` constraints (but not the other
      tables or their rows), the views and the procedures. It also drops the
      views and procedures that use those views.

The SQL standard must have ``CASCADE`` or ``RESTRICT``. vsql also accepts a
statement without them, which is the same as ``RESTRICT``. The SQL flagger
flags this with ``V104-01``.

With ``IF EXISTS``, a table that does not exist does not cause an error.
Nothing changes, and the result is ``DROP TABLE 0``. This includes a table in a
schema that does not exist. But a catalog that does not exist is still an
error. If the table exists, the statement is the same as ``DROP TABLE``, with
the same ``CASCADE``, ``RESTRICT`` and errors.

``IF EXISTS`` is a vsql extension, not standard SQL. The SQL flagger flags it
with ``V104-02`` (see :doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - A different object depends on the table, and the statement does not have
      ``CASCADE``.

  * - ``3D000``
    - The catalog does not exist.

  * - ``42P01``
    - The table does not exist (without ``IF EXISTS``).

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50));
  DROP TABLE products;
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: DROP TABLE 1
  -- error 42P01: no such table: ":memory:".PUBLIC.PRODUCTS

See Also
--------

- :doc:`alter-table`
- :doc:`create-table`
