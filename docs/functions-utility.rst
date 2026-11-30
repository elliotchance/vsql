Utility Functions
=================

.. contents::
   :local:
   :depth: 1

Utility functions don't fit in another category. They're vsql extensions,
flagged by ``V414`` (see :doc:`sql-flagging`).

SLEEP
^^^^^

.. code-block:: sql

   SLEEP(seconds DOUBLE PRECISION) INTEGER

Waits for ``seconds`` and returns ``NULL``. The seconds can have a fraction,
such as ``SLEEP(0.25)``. A negative number or ``NULL`` doesn't wait.

It's mostly for testing locks, timeouts and concurrent transactions without
relying on timing in the client:

- The statement (and its SQL-transaction) keeps any locks while it sleeps, so
  another connection that needs them waits for up to its ``lock_timeout`` (see
  :doc:`locking`). ``SLEEP`` itself doesn't wait for a lock, so it isn't
  limited by ``lock_timeout``.
- It's called each time it's evaluated, so ``SELECT SLEEP(1) FROM t`` waits one
  second for each row.
- A statement that's sleeping stops soon after it's canceled (with
  ``cancel()`` in V, see :ref:`language-v:Canceling a Statement`, or
  ``SQLCancel`` in libvsql), with a ``57014`` error. The server (see
  :doc:`server`) doesn't support canceling a query, and the CLI has no way to
  cancel a statement, so ``SLEEP`` waits for all of its seconds there (or until
  the process is stopped).

It does something other than return a value, so it can't be in a ``CHECK``
constraint or a generated column.

``SLEEP`` is a vsql extension flagged by ``V414-02`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES SLEEP(0.01);
  -- COL1: NULL

  START TRANSACTION;
  UPDATE t SET x = 1;
  VALUES SLEEP(2);
  COMMIT;

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``pg_sleep``, which returns ``void``. ``pg_sleep_for`` takes an
    interval.
  - MySQL: ``SLEEP``, which returns 0 (or 1 when it's interrupted).
  - SQL Server: the ``WAITFOR DELAY`` statement.
  - Oracle: the ``DBMS_SESSION.SLEEP`` procedure.
  - SQLite doesn't have one.
