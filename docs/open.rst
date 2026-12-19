.. vernacular: checked

OPEN
====

``OPEN`` runs the query of a cursor that :doc:`declare-cursor` declared. Then,
:doc:`fetch` can read its rows (see :doc:`cursors`).

.. contents::

Syntax
------

.. code-block:: text

  OPEN <cursor_name>

The SQL standard lets you use ``OPEN`` only in an SQL-client module (see
:doc:`sql-client-modules`). To run it directly is a vsql extension, with the
flag ``V109-01`` (see :doc:`sql-flagging`).

``OPEN`` runs the query, and puts the cursor before the first row. The query
finds the rows of the cursor when the cursor opens. Thus, a ``FETCH`` gives the
row as it was then, also if a statement changed it after that.

If the cursor is already open, the result is a ``24000`` error. You can open a
cursor again after you close it (see :doc:`close`).

A cursor closes when the transaction ends, unless it is ``WITH HOLD`` and the
transaction commits (see :ref:`declare-cursor:WITH HOLD`). Thus, you usually
open a cursor in a ``START TRANSACTION`` (see :doc:`start-transaction`).

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2));
  INSERT INTO products (name, price) VALUES ('Coffee', 4.50), ('Bagel', 2.25);

  START TRANSACTION;
  DECLARE c CURSOR FOR SELECT * FROM products;
  OPEN c;
  FETCH c;
  FETCH c;
  CLOSE c;
  COMMIT;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: START TRANSACTION
  -- msg: DECLARE CURSOR
  -- msg: OPEN
  -- NAME: Coffee PRICE: 4.50
  -- NAME: Bagel PRICE: 2.25
  -- msg: CLOSE
  -- msg: COMMIT

See Also
--------

- :doc:`cursors`
- :doc:`declare-cursor`
- :doc:`fetch`
- :doc:`close`
