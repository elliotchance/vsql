Utility Functions
=================

.. contents::
   :local:
   :depth: 1

Utility functions don't fit in another category. They're vsql extensions,
flagged by ``V414`` (see :doc:`sql-flagging`).

ERROR
^^^^^

.. code-block:: sql

   ERROR(CHARACTER VARYING) ANY

``ERROR(message)`` fails the statement with the message, as a ``45000`` error
(unhandled user-defined exception, see :doc:`sqlstate`). ``ERROR(NULL)`` still
fails, with the message ``unhandled user-defined exception``.

It's only an error when it's evaluated, so it can stop a query when a value
isn't what's expected:

.. code-block:: sql

  SELECT CASE WHEN qty >= 0 THEN qty ELSE ERROR('negative qty') END FROM t;

``CASE WHEN FALSE THEN ERROR('x') END`` is ``NULL``, and ``ERROR`` in a query
that has no rows is never evaluated. The right side of an ``OR`` isn't
evaluated when the left side is ``TRUE`` (and the right side of an ``AND``
isn't evaluated when the left side is ``FALSE``), so it can be used in a
``CHECK`` constraint to explain what's wrong:

.. code-block:: sql

  CREATE TABLE t (x INT CHECK (x > 0 OR ERROR('x must be positive') IS NULL));

Like ``NULL``, it has the type of where it's used: the type of the other
results of a ``CASE``, ``IF`` or ``COALESCE``, or the type of the column in an
``INSERT`` or ``UPDATE``. Anywhere else, it's a ``CHARACTER VARYING``.

``ERROR`` is a vsql extension flagged by ``V414-01`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES ERROR('something went wrong');
  -- error 45000: something went wrong

  VALUES CASE WHEN 1 > 2 THEN ERROR('never') ELSE 'ok' END;
  -- COL1: ok

  VALUES COALESCE(CAST(NULL AS INTEGER), ERROR('no value'));
  -- error 45000: no value

**Compatibility**

- **SQL standard:** not standard. ``SIGNAL SQLSTATE '45000'`` in a stored
  procedure raises the same condition.
- **Other databases:** ``error`` in DuckDB, ``RAISE`` in an SQLite trigger,
  ``RAISE EXCEPTION`` in PostgreSQL (only in PL/pgSQL) and ``SIGNAL`` in MySQL
  (only in a stored program).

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
