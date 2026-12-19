.. vernacular: checked

COMMIT
======

``COMMIT`` ends the transaction and keeps all of its changes. Other
transactions can see the changes only after the ``COMMIT`` (see
:doc:`transactions`).

.. contents::

Syntax
------

.. code-block:: text

  COMMIT [ WORK ] [ AND [ NO ] CHAIN ]

vsql also accepts these statements. They are vsql extensions, not standard SQL.
The SQL flagger flags them with ``V115-01`` and ``V115-02`` (see
:doc:`sql-flagging`):

.. code-block:: text

  COMMIT TRANSACTION

  END [ TRANSACTION | WORK ]

Nested transactions are not supported. Outside of a transaction, ``COMMIT``
does nothing and does not cause an error, because each statement commits when
it finishes.

First, ``COMMIT`` checks each deferred constraint (see
:ref:`create-table:Deferrable Constraints`). Then it writes the changes. If one
of these steps fails, vsql rolls back the whole transaction.

``AND CHAIN`` starts a new transaction immediately. The new transaction has the
same access mode, isolation level and ``DIAGNOSTICS SIZE``. All of its
constraints are immediate, because ``COMMIT`` checked the deferred constraints,
until you use :doc:`set-constraints`. A ``COMMIT`` that fails does not start a
new transaction. ``COMMIT AND CHAIN`` outside of a transaction also does not
start one. ``AND NO CHAIN`` is the same as no ``AND`` clause.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``40002``
    - A deferred constraint is not satisfied. vsql rolls back the transaction.

  * - ``40V01``
    - A different problem (such as an I/O error) stops the commit. vsql rolls
      back the transaction.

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
  COMMIT;

  -- From connection 2:
  SELECT * FROM products;
  -- NAME: Coffee Machine PRICE: 150

See Also
--------

- :doc:`start-transaction`
- :doc:`rollback`
- :doc:`set-constraints`
- :doc:`transactions`
