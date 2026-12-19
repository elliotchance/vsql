.. vernacular: checked

SET SESSION CHARACTERISTICS
===========================

``SET SESSION CHARACTERISTICS`` sets the characteristics of the transactions on
the connection.

.. contents::

Syntax
------

.. code-block:: text

  SET SESSION CHARACTERISTICS AS TRANSACTION <transaction_mode> [ , <transaction_mode> ] ...

  <transaction_mode> ::=
      READ ONLY
    | READ WRITE
    | ISOLATION LEVEL <level_of_isolation>
    | DIAGNOSTICS SIZE <number>

For the modes, see :ref:`start-transaction:Characteristics`.

The characteristics are for each transaction on this connection that does not
set its own characteristics with :doc:`set-transaction` or
:doc:`start-transaction`. A mode that the statement does not have stays the
same. At the start of a connection, the characteristics are ``READ WRITE``,
``SERIALIZABLE`` and a ``DIAGNOSTICS SIZE`` of 100. They stay only until the
connection closes.

You can use the statement in a transaction, but it applies only to the next
transactions. A transaction that ``COMMIT AND CHAIN`` or ``ROLLBACK AND CHAIN``
starts keeps the characteristics of the transaction before it.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``42601``
    - The statement has a kind of mode two times, or it has ``READ WRITE`` with
      ``READ UNCOMMITTED`` (which is always ``READ ONLY``).

For the errors of ``DIAGNOSTICS SIZE``, see
:ref:`set-transaction:Errors`.

Examples
--------

.. code-block:: sql

  SET SESSION CHARACTERISTICS AS TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
  -- msg: SET SESSION CHARACTERISTICS
  -- msg: START TRANSACTION

See Also
--------

- :doc:`set-transaction`
- :doc:`start-transaction`
- :doc:`transactions`
