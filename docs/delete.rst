DELETE
======

.. contents::

Syntax
------

.. code-block:: text

  DELETE FROM <table_name> [ [ AS ] <correlation_name> ]
  [ WHERE <condition> ]
  [ RETURNING { * | <expression> [ AS <name> ] } , ... ]

  DELETE FROM <table_name> WHERE CURRENT OF <cursor_name>

``DELETE`` deletes the rows of a table that match the ``WHERE`` condition. If
there is no ``WHERE``, it deletes all rows.

``AS <correlation_name>`` gives the table a *correlation name*. You must then
use that name for the table (such as ``p.price``). This helps when a subquery
reads the same table.

The result (such as ``DELETE 3``) contains the number of rows that the
``DELETE`` deleted. If it deletes no rows, the result is ``DELETE 0`` with the
completion condition ``02000`` (no data). See :doc:`sqlstate`.

With ``RETURNING``, the result is each deleted row (as it was) instead, like
``SELECT ... FROM OLD TABLE (DELETE ...)`` (see :doc:`select`). A column can be
qualified with the correlation name. Without a correlation name, use the name
of the table. ``RETURNING`` is an extension (``V112-02``). See :doc:`insert` and
:doc:`sql-flagging`.

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50), price FLOAT);
  INSERT INTO products (name, price) VALUES ('Coffee', 4.5e0), ('Bagel', 2.25e0);
  DELETE FROM products WHERE price < 3e0;
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: DELETE 1
  -- NAME: Coffee PRICE: 4.5e0

Positioned DELETE
-----------------

``DELETE ... WHERE CURRENT OF`` deletes the row that a cursor is on (see
:doc:`cursors`). The cursor is then before the next row. Thus, you must fetch
again (see :doc:`fetch`) before another positioned ``DELETE`` or ``UPDATE``.

The SQL standard lets you use a positioned ``DELETE`` only in an SQL-client
module (see :doc:`sql-client-modules`). To run it directly is a vsql extension,
with the flag ``V112-01`` (see :doc:`sql-flagging`).

The cursor must be updatable (see :ref:`declare-cursor:Updatable Cursors`). The
rules for the rows of the cursor and for the warning ``01001`` are the same as
for a positioned ``UPDATE`` (see :ref:`update:Positioned UPDATE`).

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2));
  INSERT INTO products (name, price) VALUES ('Coffee', 4.50), ('Bagel', 2.25);

  START TRANSACTION;
  DECLARE c CURSOR FOR SELECT * FROM products;
  OPEN c;
  FETCH c;
  DELETE FROM products WHERE CURRENT OF c;
  CLOSE c;
  COMMIT;

  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: START TRANSACTION
  -- msg: DECLARE CURSOR
  -- msg: OPEN
  -- NAME: Coffee PRICE: 4.50
  -- msg: DELETE 1
  -- msg: CLOSE
  -- msg: COMMIT
  -- NAME: Bagel PRICE: 2.25

EXPLAIN
-------

The query planner finds the best plan to run the ``DELETE``. To see this plan,
put ``EXPLAIN`` before the statement. See :doc:`explain`.

Errors
------

A ``DELETE`` cannot delete a row that another transaction changed or deleted
and did not commit. The result is a ``40001`` serialization failure, and vsql
rolls back the transaction, thus you can try it again. See
:doc:`transactions`.

See Also
--------

- :doc:`cursors`
- :doc:`declare-cursor`
- :doc:`insert`
- :doc:`update`
