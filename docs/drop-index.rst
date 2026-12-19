.. vernacular: checked

DROP INDEX
==========

``DROP INDEX`` deletes an index.

.. contents::

Syntax
------

.. code-block:: text

  DROP INDEX [ IF EXISTS ] <index_name>

The name can have the schema (and the catalog) of the index before it. The
schema of an index is the schema of its table.

vsql also drops an index when it drops its table (also with
``DROP SCHEMA ... CASCADE``). You can drop a column that is in an index only
with ``ALTER TABLE ... DROP COLUMN ... CASCADE``, which drops the index.

You cannot drop the index of a ``UNIQUE`` constraint (``2BP01``). vsql drops it
when it drops the constraint. You can drop an index that a ``FOREIGN KEY``
uses. Then the ``FOREIGN KEY`` reads all of the rows of the table (see
:doc:`create-index`).

With ``IF EXISTS``, an index that does not exist does not cause an error.
Nothing changes, and the result is ``DROP INDEX 0``. This includes an index in a
schema that does not exist. But a catalog that does not exist is still an
error.

``DROP INDEX`` is a vsql extension, not standard SQL. The SQL flagger flags it
with ``V003-01``, and ``IF EXISTS`` with ``V003-02`` (see
:doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - The index is the index of a ``UNIQUE`` constraint.

  * - ``3D000``
    - The catalog does not exist.

  * - ``42704``
    - The index does not exist (without ``IF EXISTS``).

Examples
--------

.. code-block:: sql

   CREATE TABLE products (id INT PRIMARY KEY, name VARCHAR(50));
   CREATE INDEX products_name ON products (name);
   DROP INDEX products_name;
   DROP INDEX IF EXISTS products_name;
   -- msg: CREATE TABLE 1
   -- msg: CREATE INDEX 1
   -- msg: DROP INDEX 1
   -- msg: DROP INDEX 0

See Also
--------

- :doc:`create-index`
