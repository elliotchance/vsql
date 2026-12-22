.. vernacular: checked

SAVEPOINT
=========

A savepoint marks a point in a transaction. You can roll back to this point,
and the transaction continues.

.. contents::

Syntax
------

.. code-block:: text

  SAVEPOINT <name>

  RELEASE SAVEPOINT <name>

  ROLLBACK [ WORK ] [ AND NO CHAIN ] TO SAVEPOINT <name>

``ROLLBACK TO SAVEPOINT`` cancels all of the changes after the savepoint, and
destroys the savepoints after it. The savepoint itself stays, so you can roll
back to it again. The transaction continues, and it must end with a
:doc:`commit` or :doc:`rollback`. vsql does not give back the values from
sequences, because sequences are not part of a transaction. Other connections
cannot see these changes, because the transaction did not commit them.

``ROLLBACK TO SAVEPOINT`` closes each cursor that is not holdable. A holdable
cursor stays open, with the rows that it already has.

``RELEASE SAVEPOINT`` destroys the savepoint and the savepoints after it, and
keeps the changes.

A ``SAVEPOINT`` with the name of a savepoint that exists destroys the old
savepoint, but not the savepoints after it. There is no limit to the number of
savepoints.

``COMMIT``, ``ROLLBACK`` and a serialization failure destroy all of the
savepoints. A statement outside of a transaction is its own transaction, so
``SAVEPOINT`` is not useful there. The savepoint ends with the statement, thus a
``RELEASE SAVEPOINT`` after it causes ``3B001``. With
``vsql cli -autocommit=false``, ``SAVEPOINT`` starts a transaction.

vsql keeps the changes in memory until the transaction ends. Thus, a large
transaction with a savepoint uses more memory.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``3B001``
    - The savepoint of ``RELEASE SAVEPOINT`` or ``ROLLBACK TO SAVEPOINT`` does
      not exist.

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50));
  START TRANSACTION;
  INSERT INTO products (name) VALUES ('Espresso');
  SAVEPOINT before_coffee;
  INSERT INTO products (name) VALUES ('Coffee Machine');
  ROLLBACK TO SAVEPOINT before_coffee;
  COMMIT;
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: START TRANSACTION
  -- msg: INSERT 1
  -- msg: SAVEPOINT
  -- msg: INSERT 1
  -- msg: ROLLBACK
  -- msg: COMMIT
  -- NAME: Espresso

See Also
--------

- :doc:`commit`
- :doc:`rollback`
- :doc:`transactions`
