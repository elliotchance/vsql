.. vernacular: checked

Locking and Read-Only Databases
===============================

.. contents::

Many connections, in the same process or in different processes, can use the
same database file at the same time. This page explains how they wait for each
other, and what happens with a file that can only be read.

File Permissions
----------------

vsql always opens a database file to read and write, also if it only reads it.
It also creates lock files next to it (see :doc:`file-format`). Thus, you must
have permission to write the database file and its directory.

If you cannot write to the directory, the connection fails:

.. code-block:: text

   $ vsql cli db.vsql
   cli execution error: sql-client unable to establish sql-connection: unable to open db.vsql.session: Permission denied; ...

If you cannot write to only the database file, every statement fails with a
``58030`` error, also a ``SELECT``:

.. code-block:: text

   vsql> SELECT * FROM t;
   Error 58030: unable to open db.vsql: Permission denied; code: 13

There is no option to open a file in a read-only mode. To query a file that you
do not have permission to change, copy it to a location where you can write
(with its ``.wal`` file, if there is one, see :doc:`file-format`).

Files That Need a Newer Version
-------------------------------

A file that uses a feature of a newer version of vsql can be read-only (see
:ref:`file-format:Compatibility`). Queries work as usual, but any
statement that changes the file fails with a ``25006`` error:

.. code-block:: text

   vsql> SELECT * FROM t;
   X
   -
   1
   1 row (0.001s)

   vsql> INSERT INTO t (x) VALUES (2);
   Error 25006: read-only sql transaction: database needs file format 65535 to be changed, but this version of vsql only supports up to 5

A transaction locks or changes the file only after one of its statements
changes the database. Thus, a transaction that only reads (also
``START TRANSACTION`` and ``COMMIT``) works on such a file too (see
:doc:`mvcc`).

Locks Between Processes
-----------------------

Each statement locks the database file while it runs:

- a shared lock to read it, so that many statements can read at the same time
- an exclusive lock to change it

The lock is released at the end of the statement, not the end of the
transaction. A statement waits until it gets the lock, without a timeout. But a
different vsql statement holds the lock only while it runs, so this is usually
not long. A program other than vsql that locks the file (with ``flock``) makes
vsql wait until it is unlocked. On Windows, the lock is on a separate file, with
the same name and ``.lock`` at the end. This is because a lock on the database
file would also stop reads of it.

More locks, on the lock files next to the database file, isolate the
transactions from each other. :ref:`transactions:SERIALIZABLE` gives the rules.
These rules are the same for connections in different processes:

- Only one ``SERIALIZABLE`` (the default) transaction that changes the database
  can be active at a time.

- A transaction that cannot start yet waits for a maximum of the
  ``lock_timeout`` of the connection, and then fails with a ``40001``. The
  default is 5 seconds. You can change it with
  ``ConnectionOptions.lock_timeout`` in V (see
  :ref:`language-v:Opening a Connection`). The CLI, ``vsql server`` and the C
  library (see :doc:`language-c`) always use the default.

- A query outside of a transaction never waits for a transaction. It sees the
  changes that were committed before it started.

For example, one ``vsql cli`` has a transaction that changed the database:

.. code-block:: text

   $ vsql cli db.vsql
   vsql> START TRANSACTION;
   START TRANSACTION (0.001s)

   vsql> INSERT INTO t (x) VALUES (2);
   INSERT 1 (0s)

A different ``vsql cli`` can still query the committed rows immediately. But a
statement that changes the database waits. It fails after 5 seconds if the
first transaction is still active:

.. code-block:: text

   $ vsql cli db.vsql
   vsql> SELECT * FROM t;
   X
   -
   1
   1 row (0.001s)

   vsql> INSERT INTO t (x) VALUES (3);
   Error 40001: serialization failure: timed out after 5.000s waiting for another connection to finish its transaction

If a process stops while it has a transaction, the operating system releases its
locks, so other connections do not wait for it. Its transaction is rolled back
later (see :ref:`mvcc:Crashed Transactions`).
