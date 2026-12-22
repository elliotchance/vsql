.. vernacular: checked

MVCC
====

vsql uses Multiversion Concurrency Control (MVCC) for transactions. With MVCC,
vsql keeps more than one copy of a row, and each transaction sees the copy
that is correct for it. Thus, a transaction does not block other transactions
that read or write until it is complete. Each statement still locks the
database file while it runs (a shared lock to read, or an exclusive lock to
write). But the lock is only for the duration of that statement.

A maximum of 256 transactions can be active at the same time, because vsql
keeps their IDs in the header of the database file (see :doc:`file-format`).
If you start one more transaction, it is a ``0B000`` error.

A transaction gets an ID only at its first statement that changes the
database. Until then:

- Each statement reads the committed rows, the same as a statement that is not
  in a transaction.
- The transaction does not lock the file to write, and it does not change the
  file.

Thus, a transaction that only reads works on a read-only database. For
example, a database that needs a newer version of vsql to change it (see
:doc:`file-format`). Its isolation level still applies from when it starts (see
:ref:`transactions:Isolation Levels`).

A ``REPEATABLE READ`` transaction gets its ID when it starts, because it must
publish its snapshot (see `Snapshots`_). If the database is read-only, it
cannot get an ID. Thus, it starts without an ID. A ``COMMIT`` can remove a
version of a row that the transaction must see. Thus, if a transaction ended
after it started, each of its statements fails with a ``40001``. This
continues until the transaction changes the database and takes its snapshot.

Snapshots
---------

A ``READ COMMITTED`` or ``SERIALIZABLE`` statement uses the *Active
Transactions* in the header. vsql reads them again for each statement. Thus,
the statement sees the rows that were committed before the statement started.

A ``REPEATABLE READ`` transaction takes a snapshot when it starts. The snapshot
is its own transaction ID and the other active transactions. A version of a row
is visible if:

- The transaction that created it committed before the snapshot (it has a
  lower ID and it was not active).
- The transaction that expired it (if there is one) did not commit before the
  snapshot.

vsql keeps the snapshot in memory. Thus, other connections can commit, and
change the header, while the transaction is active.

The first transaction to commit wins. After the snapshot, these changes fail
with a ``40001``:

- An update or a delete of a version of a row that a different transaction
  expired.
- An insert of a row that a different transaction created.

vsql checks a ``FOREIGN KEY``, a ``UNIQUE`` or ``PRIMARY KEY`` constraint, and
a change to the schema in the same way. While the transaction is active, vsql
loads the schema for the snapshot. Thus, the transaction does not see a table
that a different transaction created after the snapshot.

Transaction IDs give the order in which transactions started, not the order in
which they committed. Thus, a snapshot can still see a version that a
transaction expired, if that transaction commits after the snapshot. vsql
publishes the snapshot in the file as a Snapshot Object (see
:doc:`file-format`). Thus, a ``COMMIT`` in any process can find the versions
that it must keep.

Each kept version gets a Retained Version Object. vsql removes the version when the last snapshot that can see it ends. A row can
have only two versions. Thus, until then, a different transaction cannot
change a kept row again (it gets a ``40001``).

Recovering Expired Rows
-----------------------

MVCC keeps copies of rows that a transaction deleted or rolled back. These
versions of the rows must exist at least until the transaction is complete
(``COMMIT`` or ``ROLLBACK``). After that, no transaction sees them.

Thus, a ``COMMIT`` can be almost free, but a different process must then clean
up the expired rows. This is not easy or good for a database in one process.
Thus, vsql cleans up the pages that the transaction changed, at the
``COMMIT`` or the ``ROLLBACK``. But vsql does not remove a version that a
``REPEATABLE READ`` transaction can still see. vsql removes it when that
transaction ends (see `Snapshots`_).

A ``COMMIT`` and a ``ROLLBACK`` cost approximately the same. The cost of a
``COMMIT`` or ``ROLLBACK`` is proportional to the number of pages that the
transaction changed, not to the number of changes.

Crashed Transactions
--------------------

A process can stop during a transaction (it crashes, or something kills it).
Then its transaction stays in the list of active transactions in the header of
the file. Thus, the rows that it changed can stay locked permanently.

Each connection to a database file has a shared lock on a second file while the
connection is open. The name of this file is the name of the database file,
followed by ``.session``. When a process stops, the operating system releases
this lock. When a connection writes to the database, it can be the only
connection with the session lock. Then, all other active transactions are from
connections that do not exist. Thus, vsql rolls back those transactions.

Thus, vsql does not roll back a crashed transaction while a different
connection to the database is open. Until then, a crashed ``REPEATABLE READ``
transaction also keeps the versions of rows that its snapshot can see.

Wraparound Transaction IDs
--------------------------

With MVCC, transaction IDs must increase. Some databases use 32-bit
transaction IDs, which can all be used and then start again at zero (wrap
around). vsql uses 64-bit transaction IDs. At one million transactions each
second, a database uses all of them in more than 500,000 years. Transaction IDs
never wrap around.

Resources
---------

1. `Multiversion concurrency control - Wikipedia <https://en.wikipedia.org/wiki/Multiversion_concurrency_control>`_.
2. `Implementing Your Own Transactions with MVCC - Elliot Chance <https://levelup.gitconnected.com/implementing-your-own-transactions-with-mvcc-bba11cab8e70>`_.
3. `The Internals of PostgreSQL, Chapter 5: Concurrency Control <http://www.interdb.jp/pg/pgsql05.html>`_.
