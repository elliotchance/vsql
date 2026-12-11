Replication
===========

.. contents::

Overview
--------

A database file can be copied to another machine or process, which is a
*replica*. The replica reads the same data, and the *primary* is the only one
that changes it. This is like the embedded replicas of libSQL, but it uses the
write-ahead log of vsql (see :doc:`file-format`).

The first version replicates a database that is not in use: a program opens the
replica, applies the changes of the primary, and closes it. A later version
applies the changes while other connections read the replica (see `Online
replicas`_).

Why the write-ahead log
----------------------

The write-ahead log already has every change of a committed statement as page
images with checksums (see the `Write-Ahead Log`_ section of
:doc:`file-format`). A replica that applies the same pages in the same order
has the same database, without running the SQL again, so it does not need to
know the schema, the types or the functions of the primary.

Applying pages does not conflict either, because only the primary writes. The
replica never resolves a conflict, which a system that accepts writes on a
replica (see `Logical sync`_) must do.

Files
-----

Each database file ``app.vsql`` has these files for replication:

.. list-table::
  :header-rows: 1

  * - File
    - Purpose

  * - ``app.vsql``
    - The database, which is the replica on a replica.

  * - ``app.vsql.wal``
    - The changes that the replica reads (the primary has them).

  * - ``app.vsql.replication``
    - The spool of a primary: the changes that it keeps for replicas that are
      behind (see `The spool`_).

  * - ``app.vsql.session``
    - The lock that a connection holds while it is open (see :doc:`mvcc`).
      Applying a batch takes it exclusively, so the replica is not in use.

Positions
---------

A replica needs to know which changes it has. A position is the salt, the tail
and the checksum of the log (see `Write-Ahead Log`_), and a generation of the
database. The generation is a random number that a new database file gets, and
that is copied with it, so a replica can tell that a primary is a different
database (such as after a restore) rather than a later state of the same one.

The generation is added to the header when it is first needed. The reserved
space of the header is for fields like this (see `Compatibility`_ in
:doc:`file-format`).

The spool
---------

The log of a primary does not keep every change: it starts again at 16 MiB, and
a connection removes it when the last one closes. A replica that is behind
would miss changes, so the primary copies each committed statement to the
spool.

The spool is a file of records, one for each committed statement, in order:

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Length*
    - u32 (4 bytes)
    - The length of everything after this field (the checksum and the body).

  * - *Checksum*
    - u32 (4 bytes)
    - The CRC-32 of the body (everything after this field).

  * - *Position*
    - 12 bytes
    - The salt, the tail and the checksum of the statement in the log.

  * - *Page Size*
    - u32 (4 bytes)
    - The page size of the database.

  * - *Total Pages*
    - u32 (4 bytes)
    - The number of pages after the statement.

  * - *Header Length*
    - u32 (4 bytes)
    - The length of the header (always 4096).

  * - *Header*
    - *Header Length* bytes
    - The header after the statement.

  * - *Page Count*
    - u32 (4 bytes)
    - The number of pages in the statement.

  * - *Pages*
    - variable
    - For each page, in page number order: the page number as a u32, the
      length as a u32, and the page image.

A replica reads the records after its position, and a record that fails its
checksum is ignored, like an incomplete frame in the log. The primary removes
the records before the position of the slowest replica, so the spool does not
grow without bound. A replica that is gone for too long has to be copied
again, which the primary reports.

The spool is a copy, not the commit itself: a statement is committed when the
log has it, so a primary that cannot write a record still succeeds, and the
connection reports a warning instead. A replica must not skip the gap: the
position of the next record does not continue the position that it applied
(the salt, the tail and the checksum of the log), so it reports the gap and
stops.

Applying a batch
----------------

``replication_batch`` reads the committed changes of a database file, and
``apply_replication_batch`` writes them to a replica:

1. Take the session lock exclusively. If another connection has it, the
   replica is in use, and it fails with an error (like libSQL, a database must
   not be used while it syncs).
2. Check that the page size is the same.
3. Write the pages and header through the write-ahead log of the replica, like
   a statement (see ``wal_prepare``). A crash leaves the replica as it was, or
   with the whole batch.
4. Copy them into the file and truncate it to the number of pages.

A replica must apply the batches in order. The batch of a primary is its whole
log, so applying it again does nothing.

Online replicas
---------------

Applying while a program reads the replica is a later step. The replica then
takes the file lock of a statement (a shared lock for readers, an exclusive one
for the apply), rather than requiring the whole connection to be closed. It
also must not roll back a transaction of the primary: the header that it
applies can have active transactions from the primary, which are not
transactions of this process (see :doc:`mvcc`).

A replica connection is read-only for SQL, so it never starts its own write
transaction. That is the only way that a primary is the only writer.

Server and client
-----------------

The PostgreSQL server of vsql serves SQL clients (see :doc:`server`). A
replication endpoint serves the spool to replicas, which is a stream of
records, with the position of the replica to start at. It uses a token for
authentication, because a replica that can read the stream has the whole
database.

A ``vsql replica`` command keeps a replica up to date: it reads the spool every
``sync_interval`` and applies the records, and it exposes the position and the
size of the spool (``stats``), like the sync APIs of Turso.

Logical sync
------------

A replica that accepts writes needs more than page images: its changes must be
merged with the primary's, which needs the rows that changed, a conflict
policy and a way to undo and replay local changes. Turso Sync does this with a
logical change-data-capture log, explicit ``push()`` and ``pull()``, and
last-push-wins conflicts.

vsql can record the keys that a transaction changed (``transaction_keys``) and
its committed row objects, which is the start of a logical change log. This is
a separate project from the physical replica, and it does not replace it: a
read replica stays much simpler and faster.

Sharding
--------

Sharding is not replication. Each shard is its own database file, and a router
sends a statement to the shard of its key. A connection can already have more
than one catalog (``add_catalog``), and the server chooses a database for each
client, so a router can be a layer above vsql rather than a change to it.

Cross-shard joins and transactions are not transparent, so a router must
define what it does with them (such as rejecting them, or an outbox for
cross-shard changes).
