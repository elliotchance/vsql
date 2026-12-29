RELEASE SAVEPOINT
=================

``RELEASE SAVEPOINT`` destroys a savepoint (see :doc:`savepoint`) and the
savepoints after it, and keeps the changes. The transaction continues.

.. contents::

Syntax
------

.. code-block:: text

  RELEASE SAVEPOINT <name>

A statement outside of a transaction is its own transaction. Thus, a ``RELEASE
SAVEPOINT`` outside of a transaction causes ``3B001``.

To cancel the changes after a savepoint, use ``ROLLBACK TO SAVEPOINT`` (see
:ref:`rollback:TO SAVEPOINT`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``3B001``
    - The savepoint does not exist.

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50));
  START TRANSACTION;
  SAVEPOINT before_coffee;
  INSERT INTO products (name) VALUES ('Coffee Machine');
  RELEASE SAVEPOINT before_coffee;
  ROLLBACK TO SAVEPOINT before_coffee;
  COMMIT;
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: START TRANSACTION
  -- msg: SAVEPOINT
  -- msg: INSERT 1
  -- msg: RELEASE SAVEPOINT
  -- error 3B001: savepoint exception: invalid specification: BEFORE_COFFEE
  -- msg: COMMIT
  -- NAME: Coffee Machine

See Also
--------

- :doc:`savepoint`
- :doc:`rollback`
- :doc:`transactions`
