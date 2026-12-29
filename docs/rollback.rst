ROLLBACK
========

``ROLLBACK`` ends the transaction and discards all of its changes (see
:doc:`transactions`).

.. contents::

Syntax
------

.. code-block:: text

  ROLLBACK [ WORK ] [ AND [ NO ] CHAIN ]

  ROLLBACK [ WORK ] [ AND NO CHAIN ] TO SAVEPOINT <name>

vsql also accepts these statements. They are vsql extensions, not standard SQL.
The SQL flagger flags them with ``V116-01`` and ``V116-02`` (see
:doc:`sql-flagging`):

.. code-block:: text

  ROLLBACK TRANSACTION

  ABORT [ TRANSACTION | WORK ]

Nested transactions are not supported. Outside of a transaction, ``ROLLBACK``
does nothing and does not cause an error, because each statement commits when
it finishes.

``AND CHAIN`` starts a new transaction immediately. The new transaction has the
same access mode, isolation level, ``DIAGNOSTICS SIZE`` and constraint modes.
``ROLLBACK AND CHAIN`` outside of a transaction does not start one.
``AND NO CHAIN`` is the same as no ``AND`` clause.

A statement that fails does not end the transaction. vsql discards only the
changes of that statement. An error of class ``40`` (such as ``40001``) rolls
back the whole transaction. See
:ref:`errors-and-warnings:Errors in a Transaction`.

TO SAVEPOINT
------------

``ROLLBACK TO SAVEPOINT`` cancels all of the changes after the savepoint (see
:doc:`savepoint`), and destroys the savepoints after it. The savepoint itself
stays, so you can roll back to it again. The transaction continues, and it must
end with a :doc:`commit` or ``ROLLBACK``. vsql does not give back the values from
sequences, because sequences are not part of a transaction. Other connections
cannot see these changes, because the transaction did not commit them.

``ROLLBACK TO SAVEPOINT`` closes each cursor that is not holdable. A holdable
cursor stays open, with the rows that it already has.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``3B001``
    - The savepoint of ``TO SAVEPOINT`` does not exist.

  * - ``42601``
    - ``TO SAVEPOINT`` has ``AND CHAIN``.

Examples
--------

.. code-block:: sql

  -- From connection 1:
  START TRANSACTION;

  INSERT INTO products (name, price)
  VALUES ('Coffee Machine', 150);

  -- From connection 2:
  SELECT * FROM products;
  -- empty

  -- From connection 1:
  ROLLBACK;

  -- From connection 2:
  SELECT * FROM products;
  -- empty

See Also
--------

- :doc:`start-transaction`
- :doc:`commit`
- :doc:`savepoint`
- :doc:`release-savepoint`
- :doc:`transactions`
