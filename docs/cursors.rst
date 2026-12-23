.. vernacular: checked

Cursors
=======

A cursor reads the rows of a query one at a time, and can change (or delete)
the row that it is on.

.. contents::

Statements
----------

You use a cursor with these statements. Each statement has its own page:

- :doc:`declare-cursor` names a query, and decides whether the cursor is
  ``SCROLL``, ``WITH HOLD`` and updatable.
- :doc:`open` runs the query, and the cursor is positioned before the first
  row.
- :doc:`fetch` moves the cursor to another row and returns it (see
  :ref:`fetch:Scrollable Cursors` for the directions of a ``SCROLL`` cursor).
- :doc:`close` closes the cursor, which can then be opened again.
- A positioned :doc:`delete` (``DELETE ... WHERE CURRENT OF``) deletes the row
  that the cursor is on, and a positioned :doc:`update`
  (``UPDATE ... WHERE CURRENT OF``) changes it.

The SQL standard permits these statements only in an SQL-client module (such
as a C program, see :doc:`sql-client-modules`). To run them directly is a vsql
extension (see :doc:`sql-flagging`). Thus, ``FETCH`` returns the row, and does
not put its values into variables.

A cursor belongs to the connection. It is closed when the transaction ends. A
statement outside of a transaction is its own transaction. Thus, you usually
use a cursor inside of ``START TRANSACTION``. A ``WITH HOLD`` cursor stays open
after a ``COMMIT``, but not after a ``ROLLBACK``.

SQL/CLI
-------

In the SQL/CLI (see :doc:`language-c`), ``SQLSetCursorName`` gives a name to
the cursor of a query (and ``SQLGetCursorName`` returns its name). Another statement of the connection can change the cursor's current row
(the ``SQL_ATTR_CURRENT_OF_POSITION`` row of the rowset) with a positioned
``DELETE`` or ``UPDATE``:

.. code-block:: c

  SQLSetCursorName(stmt, (SQLCHAR *)"c", SQL_NTS);
  SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM products", SQL_NTS);
  SQLFetch(stmt);
  SQLExecDirect(stmt2, (SQLCHAR *)"DELETE FROM products WHERE CURRENT OF c",
                SQL_NTS);

The query can end with ``FOR READ ONLY`` or ``FOR UPDATE [ OF <column_name> ,
... ]``, which is used like it is in a ``DECLARE CURSOR``. Without one, the
cursor is updatable if its query is (``SQL_ATTR_CURSOR_SCROLLABLE`` does not
change that). Only a query that the SQL/CLI (or an SQL-client module) runs can
have one. Otherwise, it is a ``42601`` error.

You must open the cursor before you prepare or execute the positioned
statement. A closed cursor still exists, so a positioned statement is
``24000`` (invalid cursor state) until the cursor is destroyed. A positioned
statement that is prepared stays prepared if the cursor is closed and opened
again. But it is destroyed with the cursor (when you prepare or execute a
different statement on ``stmt``, or free it). After that, ``SQLExecute`` is a
function sequence error.

The cursor is holdable unless ``SQL_ATTR_CURSOR_HOLDABLE`` is
``SQL_NONHOLDABLE``.

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2));
  INSERT INTO products (name, price) VALUES ('Coffee', 4.50), ('Bagel', 2.25);

  START TRANSACTION;
  DECLARE c CURSOR FOR SELECT * FROM products;
  OPEN c;
  FETCH c;
  UPDATE products SET price = 5.00 WHERE CURRENT OF c;
  FETCH c;
  DELETE FROM products WHERE CURRENT OF c;
  FETCH c;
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
  -- NAME: Bagel PRICE: 2.25
  -- msg: DELETE 1
  -- warning 02000: no data
  -- msg: CLOSE
  -- msg: COMMIT
  -- NAME: Coffee PRICE: 5.00

See Also
--------

- :doc:`declare-cursor`
- :doc:`open`
- :doc:`fetch`
- :doc:`close`
- :doc:`delete`
- :doc:`update`
