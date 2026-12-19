.. vernacular: checked

CREATE INDEX
============

``CREATE INDEX`` creates an index on one or more columns of a table.

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ UNIQUE ] INDEX [ IF NOT EXISTS ] <index_name> ON <table_name> ( <column> [ ASC | DESC ] , ... )

An index keeps a copy of the values of the columns in order, with a reference
to each row. vsql updates the index when it inserts, updates and deletes rows.

vsql uses an index in these cases:

- A ``SELECT``, ``UPDATE`` or ``DELETE`` reads only the rows for which its
  ``WHERE`` clause can be true. For this, the ``WHERE`` clause must compare the
  first columns of the index with a value (such as ``=``, ``<``, ``>=`` or
  ``BETWEEN``). ``AND`` must join the comparisons.
- A join uses an index of a table in the same way, to find the rows that match
  each row of the other side. It uses the join condition for this (such as
  ``ON t2.x = t1.y``).
- A query with an ``ORDER BY`` on the columns of an index can read the rows in
  the order of the index. Then it does not sort them.

See :doc:`explain` for how vsql selects the index (or the ``PRIMARY KEY``).

The index is always in the schema of the table, thus its name cannot have a
schema. The name must be unique among the indexes of the schema (``42P07``).
But it can be the same as the name of a table, sequence or constraint. A column
can be in the index only one time (``42601``). ``ASC`` (the default) or
``DESC`` is the order of the values of the column in the index. ``NULL`` is
before all other values, like ``ORDER BY`` (or after them for ``DESC``).

``CREATE INDEX`` cannot include the rows that a different transaction inserted,
updated or deleted, but did not commit. Thus, it waits for those transactions
to finish. It waits for a maximum of 60 seconds (``create_index_timeout`` in
the connection options), and then fails with ``55P03``. Until a transaction
that creates or drops an index commits, other transactions cannot change the
table (``40001``).

With ``UNIQUE``, no two rows can have the same values in the columns of the
index, unless one of the values is ``NULL`` (like a ``UNIQUE`` constraint). An
``INSERT`` or ``UPDATE`` that makes two rows the same fails with ``23505``.
vsql checks this after it changes all of the rows of the statement, thus
``UPDATE t SET u = u + 1`` works. ``CREATE UNIQUE INDEX`` fails in the same
way if two rows are already the same.

``CREATE INDEX`` is a vsql extension, not standard SQL. The SQL flagger flags
it with ``V002-01``, ``UNIQUE`` with ``V002-02`` and ``IF NOT EXISTS`` with
``V002-03`` (see :doc:`sql-flagging`).

Constraints
-----------

A ``UNIQUE`` constraint (see :doc:`create-table` and :doc:`alter-table`) always
has its own ``UNIQUE`` index on the columns of the constraint. The index has
the same name as the constraint. vsql creates and drops it with the
constraint, and you cannot drop it with ``DROP INDEX``. vsql checks the
constraint with the index, and does not read all of the rows of the table.
vsql also uses these indexes to find rows, like other indexes.

Thus, a new ``UNIQUE`` constraint cannot have the same name as an index in the
schema (``42P07``). A constraint without a name gets a name that is not the
name of an index. A table from an older version of vsql gets the indexes of its
constraints the first time that vsql needs them. This increases the
*Write Version* of the file (see `File Format`_).

A ``FOREIGN KEY`` does not have its own index. To find the rows that reference
a row (when you delete the row, or update its key), it uses an index that has
its columns as its first columns, in any order. This can be:

- An index with more columns.
- The index of a ``UNIQUE`` constraint.
- An index that you created after the ``FOREIGN KEY``.

You can drop this index, the same as other indexes. Without such an index, vsql
reads all of the rows of the table. For example:

.. code-block:: sql

   CREATE TABLE orders (id INT PRIMARY KEY, customer_id INT REFERENCES customers);
   CREATE INDEX orders_customer ON orders (customer_id, id);

An insert or update of a row with a ``FOREIGN KEY`` does not need an index.
vsql finds the referenced row with its ``PRIMARY KEY``, or with the index of
its ``UNIQUE`` constraint.

Limits
------

The values of the columns of each row must fit in half a page (see
:doc:`limitations`). If not, the statement that creates the index, or that
inserts or updates the row, fails with ``54000``.

IF NOT EXISTS
-------------

With ``IF NOT EXISTS``, an index with the same name in the schema of the table
does not cause an error. Nothing changes, and the result is
``CREATE INDEX 0``. The index that exists keeps its columns. vsql does not
compare or check the new definition (also ``UNIQUE``). The table must still
exist.

If the index does not exist, the statement is the same as
``CREATE INDEX``, and it also waits for other transactions. Then the result is
``CREATE INDEX 1``.

File Format
-----------

The first index in a database file increases the *Write Version* of the file
(see :doc:`file-format`). Older versions of vsql do not update the index. Thus,
they can read the file, but they cannot change it.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``23505``
    - Two rows have the same values in a ``UNIQUE`` index.

  * - ``40001``
    - A different transaction changes the table before the index commits.

  * - ``42601``
    - A column is in the index more than one time.

  * - ``42703``
    - A column does not exist.

  * - ``42P01``
    - The table does not exist.

  * - ``42P07``
    - An index with the same name is in the schema (without
      ``IF NOT EXISTS``).

  * - ``54000``
    - The values of a row do not fit in half a page.

  * - ``55P03``
    - A different transaction that changed the table did not finish in time.

Examples
--------

.. code-block:: sql

   CREATE TABLE products (id INT PRIMARY KEY, name VARCHAR(50), price NUMERIC(10, 2));
   CREATE INDEX products_name ON products (name);
   CREATE INDEX products_price ON products (price DESC, name);
   CREATE UNIQUE INDEX products_name_unique ON products (name);
   CREATE INDEX IF NOT EXISTS products_name ON products (name);
   INSERT INTO products (id, name, price) VALUES (1, 'Pen', 1.5), (2, 'Pen', 2);
   -- msg: CREATE TABLE 1
   -- msg: CREATE INDEX 1
   -- msg: CREATE INDEX 1
   -- msg: CREATE INDEX 1
   -- msg: CREATE INDEX 0
   -- error 23505: violates unique constraint: UNIQUE INDEX PRODUCTS_NAME_UNIQUE on ":memory:".PUBLIC.PRODUCTS

See Also
--------

- :doc:`drop-index`
