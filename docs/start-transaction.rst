.. vernacular: checked

START TRANSACTION
=================

``START TRANSACTION`` starts a transaction. Other transactions can see its
changes only after a :doc:`commit`. A :doc:`rollback` discards the changes (see
:doc:`transactions`).

.. contents::

Syntax
------

.. code-block:: text

  START TRANSACTION [ <transaction_mode> [ , <transaction_mode> ] ... ]

  <transaction_mode> ::=
      READ ONLY
    | READ WRITE
    | ISOLATION LEVEL <level_of_isolation>
    | DIAGNOSTICS SIZE <number>

  <level_of_isolation> ::=
      READ UNCOMMITTED
    | READ COMMITTED
    | REPEATABLE READ
    | SERIALIZABLE

vsql also accepts ``BEGIN``:

.. code-block:: text

  BEGIN [ TRANSACTION | WORK ] [ <transaction_mode> [ , <transaction_mode> ] ... ]

``BEGIN`` is a vsql extension, not standard SQL. The SQL flagger flags it with
``V114-01`` (see :doc:`sql-flagging`). Use ``START TRANSACTION`` if the SQL
must also work on other databases.

Nested transactions are not supported.

Characteristics
---------------

.. list-table::
  :header-rows: 1

  * - Mode
    - What it sets
    - Default

  * - ``READ ONLY`` or ``READ WRITE``
    - The access mode. A ``READ ONLY`` transaction can query the database. Each
      statement that changes the database causes ``25006``.
    - ``READ WRITE`` (but ``READ UNCOMMITTED`` is always ``READ ONLY``)

  * - ``ISOLATION LEVEL``
    - Which changes from other transactions the transaction can see (see
      :ref:`transactions:Isolation Levels`).
    - ``SERIALIZABLE``

  * - ``DIAGNOSTICS SIZE``
    - The maximum number of warnings that vsql keeps for each statement (see
      :doc:`set-transaction`).
    - 100

You can use each kind of mode only one time. If the statement has a mode, each
mode that it does not have gets its default. A :doc:`set-transaction` before it
does not change this.

If the statement has no modes, the transaction has the characteristics of the
connection (see :doc:`set-session-characteristics`).

Implicit Transactions
---------------------

A statement that is not in a transaction runs in its own transaction. This
transaction commits when the statement finishes, so the changes of the
statement are atomic (see :doc:`transactions`).

Catalogs
--------

A transaction includes all of the catalogs of the connection. This includes a
catalog that you attach during the transaction. ``COMMIT`` and ``ROLLBACK``
operate on each catalog in turn (see
:ref:`catalogs-and-schemas:Transactions Across Catalogs`). A transaction can
also be across more than one connection (see :doc:`connect`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``25001``
    - A transaction is already active.

  * - ``25006``
    - A statement in a ``READ ONLY`` transaction tries to change the database.

  * - ``42601``
    - The statement has a kind of mode two times, or it has ``READ WRITE`` with
      ``READ UNCOMMITTED``.

For the errors of ``DIAGNOSTICS SIZE``, see
:ref:`set-transaction:Errors`.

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

- :doc:`commit`
- :doc:`rollback`
- :doc:`set-transaction`
- :doc:`transactions`
