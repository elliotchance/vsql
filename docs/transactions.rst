.. vernacular: checked

Transactions
============

.. contents::

vsql supports transactions through the :doc:`start-transaction`, :doc:`commit`
and :doc:`rollback` statements.

Internally, transactions use :doc:`mvcc`. Thus, many connections (also
connections in different processes) can each have a transaction open on the
same database file at the same time. A statement locks the file only while it
runs, not for the full transaction. This is different from SQLite, where a write
transaction holds an exclusive lock on the file until it is committed or rolled
back.

Two transactions cannot change the same row at the same time. The second one
gets a ``40001`` serialization failure, and its transaction is rolled back. Then
you can try it again. This can occur only with ``READ COMMITTED`` and
``REPEATABLE READ`` transactions. Only one ``SERIALIZABLE`` transaction (the
default) can change the database at a time, see `Isolation Levels`_.

The same rule applies to a table definition that a transaction changes before
it commits (such as with ``CREATE TABLE`` or ``ALTER TABLE``). Until that
transaction is committed or rolled back, a different transaction cannot:

- write to that table
- delete or update rows of a table that a new ``FOREIGN KEY`` references

The transaction that is second gets a ``40001``.

A transaction can have statements that change the schema (such as ``CREATE
TABLE`` or ``ALTER TABLE``) and statements that change the data (such as
``INSERT``), in any order. An open cursor keeps the rows it had when it was
opened, even if its table is changed or dropped. A deferred constraint that is
dropped is not checked when the transaction ends.

A table, index, schema or sequence that a different transaction created is
not visible until it is committed. But how that transaction ends decides if it
will exist. Thus, until it is committed or rolled back, an object with the same
name (also with ``IF NOT EXISTS``) gets a ``40001``, not a duplicate name
error.

A statement that is not inside a ``START TRANSACTION`` runs in its own
transaction, which is committed when the statement ends. With
``vsql cli -autocommit=false`` (which follows the SQL standard), a statement
starts a transaction instead. This transaction stays active until it is
committed or rolled back (see :doc:`cli`).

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

Transactions are ``READ WRITE`` by default. To start a ``READ ONLY``
transaction, use ``START TRANSACTION READ ONLY``, or use
:doc:`set-transaction` before a statement that is not in a transaction.

To roll back a part of a transaction, use a :doc:`savepoint`.

A statement that fails has no effect, but the transaction stays active, so the
statements before it can still be committed. Only a ``40001`` (and the other
errors of class ``40``) rolls back the whole transaction. See
:doc:`errors-and-warnings`.

Isolation Levels
----------------

The isolation level of a transaction is set the same way, such as
``START TRANSACTION ISOLATION LEVEL SERIALIZABLE``. The SQL standard defines
four levels by which of these can happen when transactions run at the same
time:

.. list-table::
  :header-rows: 1

  * - Level
    - Dirty read
    - Non-repeatable read
    - Phantom

  * - ``READ UNCOMMITTED``
    - Possible
    - Possible
    - Possible

  * - ``READ COMMITTED``
    - Not possible
    - Possible
    - Possible

  * - ``REPEATABLE READ``
    - Not possible
    - Not possible
    - Possible

  * - ``SERIALIZABLE``
    - Not possible
    - Not possible
    - Not possible

A *dirty read* is a read of a change that a different transaction has not
committed (and can roll back). A *non-repeatable read* is when two reads of the
same row get different values. This is because a different transaction changed
and committed the row between the reads. A *phantom* is a row that appears or
disappears when a query runs again, because a different transaction inserted
or deleted it.

A database can always run a transaction at a stricter level than the level that
it asks for. vsql has three ways of running a transaction:

- ``SERIALIZABLE`` is the default (it can be changed with the
  ``isolation_level`` of the connection's options, see
  :ref:`language-v:Opening a Connection`). No other connection can commit changes until
  the transaction ends, so nothing it reads can change (other than by itself).
  See below.

- ``REPEATABLE READ`` sees a snapshot of the database from when the
  transaction started. Other connections can still commit changes, but the
  transaction does not see them. See below.

- ``READ UNCOMMITTED`` and ``READ COMMITTED`` run as ``READ COMMITTED``: each
  statement sees the changes that other transactions committed before it
  started. Changes that have not been committed are never visible.

``READ UNCOMMITTED`` is always ``READ ONLY`` (it is a syntax error to give it as
``READ WRITE``). The other levels are ``READ WRITE`` by default.

SERIALIZABLE
^^^^^^^^^^^^

Only one ``READ WRITE`` transaction can be active at a time. A statement that
changes the database outside of a transaction is a transaction of its own, so
it counts as one too. Several ``READ ONLY`` transactions can be active at the
same time, but not at the same time as a ``READ WRITE`` one.

A transaction that cannot start yet waits for the other transaction to end. It
waits for a maximum of the ``lock_timeout`` of the connection (5 seconds by
default, see :ref:`language-v:Opening a Connection`). Then it fails with a
``40001`` serialization failure. It waits before it reads anything, so it sees
all of the changes that the other transaction committed.

Connections that wait
take turns, in no specific order. A connection that just ended a transaction
must also wait with them. A statement that waits stops immediately when a
different thread cancels it (with ``Connection.cancel()``, or ``SQLCancel`` in
libvsql).

Thus, a program with two connections to the same file in one thread cannot
start a transaction on one connection while the other has one. The
other connection cannot end its transaction while the thread waits. The
statement fails with ``40001`` after the timeout.

A query through ``Connection.direct`` (or ``vsql cli -autocommit=false``) that
starts a transaction does not wait or stop other connections, because the
database can be read-only. The next statement fails with a ``40001``
serialization failure if a different transaction has ended since the first
query of that transaction. Then the transaction is rolled back, also if the
other transaction was rolled back. This continues until a statement changes
something. That statement waits like any other transaction, and then it stops
the other transactions.

Other connections can always read (outside of a transaction, or in a
``READ COMMITTED`` transaction). ``NEXT VALUE FOR`` is not part of a
transaction, so it also does not wait. But it waits if the ``SERIALIZABLE``
transaction has changed the database (see below).

A ``READ COMMITTED`` or ``REPEATABLE READ`` transaction does not wait. It can
change the database while a ``SERIALIZABLE`` transaction is active. But it
cannot commit those changes until the ``SERIALIZABLE`` transaction ends. A
``COMMIT`` fails immediately with a ``40001`` serialization failure, and the
transaction is rolled back.

A ``SERIALIZABLE`` transaction can change the database while no other
transaction is active. Then it keeps its changes in memory, and writes them to
the file when it ends. This is much faster than a write for each statement. If
the changes are more than 64 MiB, it writes them, and starts again. If no
changes were written yet, a ``ROLLBACK`` only forgets them. A rollback does not
undo ``NEXT VALUE FOR``.

Until the transaction ends, a statement on a different connection that changes the
database (also ``NEXT VALUE FOR``) waits for it. It waits for a maximum of the
``lock_timeout``, the same as a different ``SERIALIZABLE`` transaction.

.. code-block:: sql

  -- From connection 1:
  START TRANSACTION;
  SELECT * FROM products;
  -- NAME: Espresso PRICE: 4

  -- From connection 2 (this waits until connection 1 commits):
  UPDATE products SET price = 5;

  -- From connection 1:
  SELECT * FROM products;
  -- NAME: Espresso PRICE: 4
  COMMIT;

  -- From connection 2:
  -- msg: UPDATE 1

REPEATABLE READ
^^^^^^^^^^^^^^^

A ``REPEATABLE READ`` transaction uses snapshot isolation. It takes a snapshot
when it starts. Every statement sees the rows (and tables) that were committed
before the snapshot, and its own changes. It does not see the rows that other
transactions change, insert or delete after the snapshot, also when they are
committed.
Unlike ``SERIALIZABLE``, it does not wait for other transactions, and other
connections can still commit while it is active.

The snapshot is kept in the database file. Thus, it cannot take a snapshot of
a read-only database (such as one that needs a newer version of vsql for
changes). Its statements fail with a ``40001`` instead if another transaction
has ended since it started (see :doc:`mvcc`).

.. code-block:: sql

  -- From connection 1:
  START TRANSACTION ISOLATION LEVEL REPEATABLE READ;
  SELECT * FROM products;
  -- NAME: Espresso PRICE: 4

  -- From connection 2 (this doesn't wait):
  UPDATE products SET price = 5;
  -- msg: UPDATE 1

  -- From connection 1:
  SELECT * FROM products;
  -- NAME: Espresso PRICE: 4
  COMMIT;

  SELECT * FROM products;
  -- NAME: Espresso PRICE: 5

The first transaction that commits a change to a row wins. An update or
delete of a row that a different transaction changed after the snapshot (or
changes now) fails with a ``40001`` serialization failure. The transaction is
rolled back, so that you can try it again. The same occurs for:

- An insert of a row with a ``PRIMARY KEY`` (or ``UNIQUE`` value) that a
  different transaction inserted after the snapshot.
- A ``FOREIGN KEY`` that refers to a row that was inserted or deleted after
  the snapshot. Constraints are always checked against the latest rows.
- A write to a table whose definition (or indexes) changed after the snapshot.
- A change to the schema (such as ``CREATE TABLE``) after a different
  transaction changed it.
- A sequence that was dropped or created after the snapshot. ``NEXT VALUE FOR``
  is not part of any transaction, so it always uses the latest value.

Snapshot isolation prevents all three phenomena of the standard, but it is
not serializable. Two transactions can each read rows that the other one
changes, and the two can commit (a *write skew*). This cannot occur if they run
one after the other. For example, two transactions make sure that one or more
doctors are on call. Then each transaction takes a different doctor off call,
and no doctor is on call. ``REPEATABLE READ`` does not have to
prevent this phenomenon, so vsql does not use it for ``SERIALIZABLE``.

When a transaction commits, it removes the versions of rows that it replaced or
deleted. But if a ``REPEATABLE READ`` transaction can still see them, they are
kept until it ends (see :doc:`mvcc`). Only two versions of a row can exist at
a time. Thus, until then, a different transaction that tries to change the row
again gets a ``40001``.

A query through ``Connection.direct`` that starts a ``REPEATABLE READ``
transaction does not take a snapshot yet, the same as for ``SERIALIZABLE`` (see
above). The next statement fails with a ``40001`` if a different transaction
has ended since the first query. The snapshot is taken when a statement changes
something.

See Also
--------

- :doc:`commit`
- :doc:`locking` (locks between processes, and files that can only be read)
- :doc:`errors-and-warnings`
- :doc:`mvcc`
- :doc:`rollback`
- :doc:`set-transaction`
- :doc:`start-transaction`
