.. vernacular: checked

DECLARE CURSOR
==============

``DECLARE CURSOR`` gives a name to a query (see :doc:`cursors`). Then,
:doc:`fetch` can read its rows one at a time. A positioned :doc:`update` or
:doc:`delete` can change the row that the cursor is on.

.. contents::

Syntax
------

.. code-block:: text

  DECLARE <cursor_name> [ SCROLL | NO SCROLL ] CURSOR [ WITH HOLD | WITHOUT HOLD ]
    FOR <query> [ FOR READ ONLY | FOR UPDATE [ OF <column_name> , ... ] ]

The SQL standard lets you use ``DECLARE CURSOR`` only in an SQL-client module
(see :doc:`sql-client-modules`). To run it directly is a vsql extension, with
the flag ``V108-01`` (see :doc:`sql-flagging`).

The query does not run until the cursor opens (see :doc:`open`). But vsql
examines the query immediately. Thus, a table that does not exist causes an
error. The values of the parameters (``?``) are the values of the
``DECLARE CURSOR`` statement.

A cursor is part of the connection. If you declare a name again, the result is
a ``42P03`` error.

WITH HOLD
---------

A cursor closes when the transaction ends, and a statement outside of a
transaction is its own transaction. Thus, you usually use a cursor in a
``START TRANSACTION`` (see :doc:`start-transaction`). A ``WITH HOLD`` cursor
stays open after a ``COMMIT``, but not after a ``ROLLBACK``.

SCROLL
------

A ``SCROLL`` cursor can also fetch in other directions, such as ``PRIOR`` or
``ABSOLUTE``. A cursor that is not ``SCROLL`` (also ``NO SCROLL``) can only
``FETCH NEXT``. See :ref:`fetch:Scrollable Cursors`.

A ``SCROLL`` cursor is read only, unless it is ``FOR UPDATE``. The rows of a
``SCROLL`` cursor are in :ref:`fetch:Scrollable Cursors`.

Updatable Cursors
-----------------

A positioned :doc:`delete` or :doc:`update` (``WHERE CURRENT OF``) needs a
cursor that is updatable. A cursor is updatable if all of these are true:

- It selects from one table or updatable view (see :doc:`create-view`).
- It has no join, ``GROUP BY``, aggregate function, ``DISTINCT``, ``OFFSET`` or
  ``FETCH FIRST``.
- It is not ``FOR READ ONLY``.
- If it has an ``ORDER BY``, or it is a ``SCROLL`` cursor, it is
  ``FOR UPDATE``.

If a cursor is not updatable, a positioned ``DELETE`` or ``UPDATE`` causes a
``34000`` error. A positioned ``DELETE`` or ``UPDATE`` of a view changes its
base table.

A positioned ``UPDATE`` can change only some columns. If it changes another
column, the result is a ``42601`` error:

- With ``FOR UPDATE OF``, it can change only the columns in the list.
- It cannot change a column that a sort key of the ``ORDER BY`` uses.

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2));
  INSERT INTO products (name, price) VALUES ('Coffee', 4.50), ('Bagel', 2.25);

  START TRANSACTION;
  DECLARE c CURSOR FOR SELECT * FROM products;
  OPEN c;
  FETCH c;
  CLOSE c;
  COMMIT;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: START TRANSACTION
  -- msg: DECLARE CURSOR
  -- msg: OPEN
  -- NAME: Coffee PRICE: 4.50
  -- msg: CLOSE
  -- msg: COMMIT

See Also
--------

- :doc:`cursors`
- :doc:`open`
- :doc:`fetch`
- :doc:`close`
