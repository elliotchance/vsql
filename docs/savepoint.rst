SAVEPOINT
=========

A savepoint marks a point in a transaction. You can roll back to this point,
and the transaction continues.

.. contents::

Syntax
------

.. code-block:: text

  SAVEPOINT <name>

To go back to the savepoint, use ``ROLLBACK TO SAVEPOINT`` (see
:ref:`rollback:TO SAVEPOINT`). To destroy it and keep the changes, use
:doc:`release-savepoint`.

A ``SAVEPOINT`` with the name of a savepoint that exists destroys the old
savepoint, but not the savepoints after it. There is no limit to the number of
savepoints.

``COMMIT``, ``ROLLBACK`` and a serialization failure destroy all of the
savepoints. A statement outside of a transaction is its own transaction, so
``SAVEPOINT`` is not useful there, because the savepoint ends with the statement.
With ``vsql cli -autocommit=false``, ``SAVEPOINT`` starts a transaction.

vsql keeps the changes in memory until the transaction ends. Thus, a large
transaction with a savepoint uses more memory.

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

- :doc:`release-savepoint`
- :doc:`rollback`
- :doc:`commit`
- :doc:`transactions`
