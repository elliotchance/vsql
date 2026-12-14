.. vernacular: checked

UPDATE
======

.. contents::

Syntax
------

.. code-block:: text

  UPDATE <table_name> [ [ AS ] <correlation_name> ]
  SET <column_name> = <value> , ...
  [ WHERE <condition> ]

  UPDATE <table_name> [ [ AS ] <correlation_name> ]
  SET ( <column_name> , ... ) = <row>
  [ WHERE <condition> ]

  UPDATE <table_name>
  SET <column_name> = <value> , ...
  WHERE CURRENT OF <cursor_name>

``UPDATE`` changes the rows of a table that match the ``WHERE`` condition. If
there is no ``WHERE``, it changes all rows.

``AS <correlation_name>`` gives the table a *correlation name*. You must then
use that name for the table (such as ``p.price``). This helps when a subquery
reads the same table.

A value can be ``DEFAULT``, which is the default value of the column (see
:doc:`create-table`).

A ``SET`` clause can also set a row of columns (``T641``): ``SET (a, b) =
(1, 2)``. The row can be a row value such as ``(1, 2)``, ``ROW(1, 2)``, or a
row subquery such as ``(SELECT 1, 2)``. Each value can be ``NULL`` or
``DEFAULT``. A subquery in a row is a scalar subquery, so it must have one
column.

If a changed row does not agree with a ``CHECK`` constraint, the result is a
``23514`` error, and the ``UPDATE`` changes no rows.

The result (such as ``UPDATE 8``) contains the number of rows that match. This
includes rows that already had the new values. If no rows match, the result is
``UPDATE 0`` with the completion condition ``02000`` (no data). See
:doc:`sqlstate`.

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2));
  INSERT INTO products (name, price) VALUES ('Coffee', 4.50), ('Bagel', 2.25);
  UPDATE products SET price = price * 2 WHERE name = 'Bagel';
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: UPDATE 1
  -- NAME: Coffee PRICE: 4.50
  -- NAME: Bagel PRICE: 4.50

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2));
  INSERT INTO products (name, price) VALUES ('Coffee', 4.50);
  UPDATE products SET (name, price) = ('Tea', 3.00);
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: UPDATE 1
  -- NAME: Tea PRICE: 3.00

Positioned UPDATE
-----------------

``UPDATE ... WHERE CURRENT OF`` changes the row that a cursor is on (see
:doc:`cursors`), and the cursor stays on that row.

The SQL standard lets you use a positioned ``UPDATE`` only in an SQL-client
module (see :doc:`sql-client-modules`). To run it directly is a vsql extension,
with the flag ``V113-01`` (see :doc:`sql-flagging`).

The cursor must be updatable. The columns that a positioned ``UPDATE`` can
change are in :ref:`declare-cursor:Updatable Cursors`.

The rows of a cursor are the rows when it opened (see :doc:`open`). A
``WITH HOLD`` cursor must fetch a row in the current transaction before you can
change that row (see :doc:`fetch`).

A positioned ``UPDATE`` gives the warning ``01001`` (see :doc:`sqlstate`) if
another statement changed the current row after the cursor opened:

- If the other statement updated the row, the positioned ``UPDATE`` changes it.
- If the other statement deleted the row, the positioned ``UPDATE`` changes no
  rows.

A searched ``DELETE`` or ``UPDATE`` (or a referential action) also gives the
warning ``01001``, if it changes a row that a positioned ``UPDATE`` of an open
cursor changed. This is only for the cursors of the same connection.

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2));
  INSERT INTO products (name, price) VALUES ('Coffee', 4.50), ('Bagel', 2.25);

  START TRANSACTION;
  DECLARE c CURSOR FOR SELECT * FROM products;
  OPEN c;
  FETCH c;
  UPDATE products SET price = 5.00 WHERE CURRENT OF c;
  CLOSE c;
  COMMIT;

  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: START TRANSACTION
  -- msg: DECLARE CURSOR
  -- msg: OPEN
  -- NAME: Coffee PRICE: 4.50
  -- msg: UPDATE 1
  -- msg: CLOSE
  -- msg: COMMIT
  -- NAME: Coffee PRICE: 5.00
  -- NAME: Bagel PRICE: 2.25

EXPLAIN
-------

The query planner finds the best plan to run the ``UPDATE``. To see this plan,
put ``EXPLAIN`` before the statement. See :doc:`explain`.

Errors
------

An ``UPDATE`` cannot change a row that another transaction changed or deleted
and did not commit. The result is a ``40001`` serialization failure, and vsql
rolls back the transaction, thus you can try it again. See
:doc:`transactions`.

See Also
--------

- :doc:`cursors`
- :doc:`declare-cursor`
- :doc:`delete`
- :doc:`insert`
