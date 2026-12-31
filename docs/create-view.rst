CREATE VIEW
===========

``CREATE VIEW`` creates a view, which is a query with a name.

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ TEMPORARY ] VIEW <view_name> [ ( <column_name> , ... ) ] AS <query>
    [ WITH [ CASCADED | LOCAL ] CHECK OPTION ]

  CREATE [ TEMPORARY ] RECURSIVE VIEW <view_name> ( <column_name> , ... ) AS <query>

You can read a view in all of the places where you can read a table (such as
a ``SELECT``, a join or a subquery). A view can also read a different view.
vsql does not keep the rows of a view. It runs the query each time that you
read the view, thus the view always has the rows of the tables at that time.

The query can be any query. It can have a ``GROUP BY`` (a grouped view, which
you can read like other tables). It can also join queries with ``UNION``,
``EXCEPT`` or ``INTERSECT``. It can end with an ``ORDER BY``, ``OFFSET`` and
``FETCH FIRST`` (or ``LIMIT``) to select the rows of the view, such as the ten
newest rows. A query that reads the view must have its own ``ORDER BY`` if it
must have the rows in order.

The columns of the view have the names of the columns of the query, unless the
statement has a list of column names. Each column must have its own name, and
the list must have one name for each column of the query. A column of the query
without a name (such as an expression without ``AS``, or a column of
``VALUES``) makes the list necessary:

.. code-block:: sql

  CREATE VIEW v (id, total) AS SELECT id, x * 10 FROM t;

vsql finds the names in the query in the schema of the view. It does this when
it creates the view and when you read the view. Thus, the current schema does
not change the result of a view. vsql keeps the query exactly as you wrote it.

A ``RECURSIVE`` view can read itself. It is the same as a view of a
``WITH RECURSIVE`` query (see :doc:`select`) with the same name and columns.
Thus, it must have a list of column names, and vsql keeps it as that query:

.. code-block:: sql

  CREATE RECURSIVE VIEW countdown (n) AS
    VALUES 3 UNION ALL SELECT n - 1 FROM countdown WHERE n > 1;

  -- Is kept as:
  CREATE VIEW countdown (n) AS
    WITH RECURSIVE countdown (n) AS (VALUES 3 UNION ALL SELECT n - 1 FROM countdown WHERE n > 1)
    SELECT * FROM countdown;

The columns of a view do not change after vsql creates it. If the query reads a
table with ``*`` and you add columns to the table, the view has only its
initial columns.

A :doc:`create-schema` can also create a view.

Temporary Views
^^^^^^^^^^^^^^^

``CREATE TEMPORARY VIEW`` creates a view that only this connection can use. vsql
drops the view when the connection closes, and does not write it to a file.

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(20), price DECIMAL(10, 2));
  INSERT INTO products VALUES ('Bread', 2.50), ('Cheese', 7.00);
  CREATE TEMPORARY VIEW tmp_expensive AS SELECT name FROM products WHERE price > 5;

  SELECT * FROM tmp_expensive;
  -- NAME: Cheese

- The view is in a schema, the same as a different view. The schema cannot have a
  permanent table or view with the same name (``42P07``). No connection can create
  one while the temporary view exists (see
  :ref:`catalogs-and-schemas:Temporary Objects`).
- The query can use temporary objects and permanent objects.
- A ``DROP`` of a temporary table or view with ``CASCADE`` also drops the
  temporary views that use it. A ``DROP`` of a permanent object does not look for
  temporary views. The query of the view is then an error.

``CREATE TEMPORARY VIEW`` is a vsql extension, not standard SQL. The SQL flagger
flags it with ``V123-01`` (see :doc:`sql-flagging`).

Updatable Views
^^^^^^^^^^^^^^^

When a view is updatable, :doc:`insert`, :doc:`update` and :doc:`delete` (and
a cursor, see :doc:`cursors`) can change it. A view is updatable when its
query:

- Reads one table. This is a base table, a different updatable view, or a
  derived table (or ``WITH`` query) whose query is updatable in the same way.
- Has each column of the view as a different column of that table (not an
  expression).
- Does not have ``DISTINCT``, ``GROUP BY``, ``HAVING``, an aggregate function,
  ``UNION``, ``EXCEPT``, ``INTERSECT``, ``OFFSET`` or ``FETCH FIRST``.
- Does not read the same table in a subquery of its ``WHERE`` (also through a
  different view). A subquery that reads other tables is permitted, for
  example:

.. code-block:: sql

   CREATE VIEW unpaid_orders AS
     SELECT * FROM orders
     WHERE id NOT IN (SELECT order_id FROM payments);

   UPDATE unpaid_orders SET status = 'overdue';

vsql makes the change to the base table that the view reads (through all of
the other views). ``INSERT`` adds the rows to the table. The columns of the
table that are not in the view get their default. ``UPDATE`` and ``DELETE``
change only the rows that you can see through the view. A :doc:`merge` can make all
of these changes. For example:

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(20), price DECIMAL(10, 2), stock INT DEFAULT 0);
  CREATE VIEW cheap (product, price) AS SELECT name, price FROM products WHERE price < 5;
  INSERT INTO cheap VALUES ('Bread', 2.50), ('Caviar', 99.00);
  UPDATE cheap SET price = price * 2;
  DELETE FROM cheap WHERE product = 'Caviar';
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: CREATE VIEW 1
  -- msg: INSERT 2
  -- msg: UPDATE 1
  -- warning 02000: no data
  -- msg: DELETE 0
  -- NAME: Bread PRICE: 5.00 STOCK: 0
  -- NAME: Caviar PRICE: 99.00 STOCK: 0

A new row does not have to be visible through the view (``Caviar`` above),
unless the view has a ``WITH CHECK OPTION``.

WITH CHECK OPTION
^^^^^^^^^^^^^^^^^

With ``WITH CHECK OPTION``, an ``INSERT``, ``UPDATE`` or ``MERGE`` on the view can
make only rows that are visible through the view. If not, the statement fails with a
with check option violation (``44000``), and nothing changes. vsql does not
check a ``DELETE``, or the changes that you make to the table directly.

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(20), price DECIMAL(10, 2));
  CREATE VIEW cheap AS SELECT * FROM products WHERE price < 5 WITH CHECK OPTION;
  INSERT INTO cheap VALUES ('Bread', 2.50);
  INSERT INTO cheap VALUES ('Caviar', 99.00);
  UPDATE cheap SET price = price * 10;
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: CREATE VIEW 1
  -- msg: INSERT 1
  -- error 44000: with check option violation: ":memory:".PUBLIC.CHEAP
  -- error 44000: with check option violation: ":memory:".PUBLIC.CHEAP
  -- NAME: Bread PRICE: 2.50

The view must be updatable. ``WITH CHECK OPTION`` is the same as
``WITH CASCADED CHECK OPTION``. The rows must also be visible through all of the
views that the view reads, also the views that do not have a
``WITH CHECK OPTION``. ``WITH LOCAL CHECK OPTION`` checks only the ``WHERE`` of
the view itself. It operates as if the views that it reads (also in a subquery)
have no ``WHERE``:

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(20), price DECIMAL(10, 2));
  CREATE VIEW cheap AS SELECT * FROM products WHERE price < 5;
  CREATE VIEW priced AS SELECT * FROM cheap WHERE price > 0
    WITH LOCAL CHECK OPTION;
  INSERT INTO priced VALUES ('Caviar', 99.00);
  INSERT INTO priced VALUES ('Water', 0);
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: CREATE VIEW 1
  -- msg: CREATE VIEW 1
  -- msg: INSERT 1
  -- error 44000: with check option violation: ":memory:".PUBLIC.PRICED
  -- NAME: Caviar PRICE: 99.00

A change through a view that reads a view with a ``WITH CHECK OPTION`` also
gets a check from that view, with its own ``CASCADED`` or ``LOCAL``.

A row that is visible through the view when it changes must also be visible
later. Thus, the query of a view with a ``CHECK OPTION`` cannot use an item
that can give a different result for the same rows. These items are:

- The current date, time, user or schema.
- A comparison of a datetime with a time zone and a datetime without a time
  zone.
- ``OFFSET`` and ``FETCH FIRST``.
- ``SELECT DISTINCT``, ``UNION``, ``EXCEPT`` or ``INTERSECT`` of character
  strings or of datetimes with a time zone (``UNION ALL`` is permitted).
- A select list or ``HAVING`` that uses a ``GROUP BY`` column of those types.

This also applies to a subquery and the views that it reads. But the view in
the ``FROM`` of a view ``WITH LOCAL CHECK OPTION`` can use all of these items.

Limitations
-----------

- A view of a join or a ``UNION`` is not updatable (Feature T111).
- You can drop the tables, views and columns that a view uses only with
  ``CASCADE``, which also drops the view. A column that a view uses cannot
  change its type.
- A view that vsql cannot read does not use these objects, thus you can drop
  them. An example is a view with a column that becomes ambiguous, because a
  different table that it reads gets a column with the same name. Then the
  view causes an error when you read it.
- The query cannot have a ``?`` parameter or ``NEXT VALUE FOR``.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``42601``
    - The column names are not correct, the query has an item that a view
      cannot have, or a view ``WITH CHECK OPTION`` is not updatable.

  * - ``42P07``
    - A table or view with the same name is in the schema.

  * - ``44000``
    - An ``INSERT``, ``UPDATE`` or ``MERGE`` makes a row that is not visible through a view
      ``WITH CHECK OPTION``.

Examples
--------

.. code-block:: sql

   CREATE TABLE products (name VARCHAR(20), price DECIMAL(10, 2));
   INSERT INTO products (name, price) VALUES ('Bread', 2.50), ('Cheese', 7.00);
   CREATE VIEW expensive (product) AS SELECT name FROM products WHERE price > 5;
   SELECT * FROM expensive;
   -- msg: CREATE TABLE 1
   -- msg: INSERT 2
   -- msg: CREATE VIEW 1
   -- PRODUCT: Cheese

See Also
--------

- :doc:`drop-view`
- :doc:`select`
