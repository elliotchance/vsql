.. vernacular: checked

CLOSE
=====

``CLOSE`` closes a cursor that :doc:`open` opened (see :doc:`cursors`).

.. contents::

Syntax
------

.. code-block:: text

  CLOSE <cursor_name>

The SQL standard lets you use ``CLOSE`` only in an SQL-client module (see
:doc:`sql-client-modules`). To run it directly is a vsql extension, with the
flag ``V111-01`` (see :doc:`sql-flagging`).

``CLOSE`` closes the cursor. You can then open it again. The cursor stays
declared (see :doc:`declare-cursor`). If the cursor is not open, the result is
a ``24000`` error.

A cursor also closes when the transaction ends, unless it is ``WITH HOLD`` and
the transaction commits. A ``ROLLBACK`` also closes a ``WITH HOLD`` cursor. See
:ref:`declare-cursor:WITH HOLD`.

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
  -- msg: OPEN
  -- NAME: Coffee PRICE: 4.50
  -- msg: CLOSE
  -- msg: COMMIT

See Also
--------

- :doc:`cursors`
- :doc:`declare-cursor`
- :doc:`open`
- :doc:`fetch`
