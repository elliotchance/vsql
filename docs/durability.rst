.. vernacular: checked

Durability
==========

.. contents::

vsql changes a database file one statement at a time. Each statement that
changes the database is atomic. The process can stop (it crashes, or something
kills it), or the power can fail, during the statement. Then, the file has all
of the changes of the statement, or none of them. When a statement is
complete, it is durable. Thus, it is still there after the process stops (but
see `Power Failures on macOS`_).

A transaction (see :doc:`transactions`) can contain many statements. It is
also atomic. If a transaction is not committed when its process stops, vsql
rolls it back. Thus, no other connection sees its changes. A ``COMMIT`` is a
statement, the same as all other statements. Thus, when the ``COMMIT`` is
complete, the full transaction is durable.

vsql never writes an in-memory database (see :doc:`in-memory-database`) to the
disk. Thus, nothing in it stays after the process stops.

Files
-----

While a database file (such as ``mydb.vsql``) is open, it has other files next
to it. Their names are the name of the database file, followed by a different
extension:

.. list-table::
  :header-rows: 1

  * - File
    - What it is for

  * - ``mydb.vsql.wal``
    - The write-ahead log. **Do not delete it** while it exists, because it can
      contain the only copy of a committed statement (see `Crash Recovery`_).

  * - ``mydb.vsql.session``
    - A lock file (see :doc:`locking`). It is always empty.

  * - ``mydb.vsql.isolation`` and ``mydb.vsql.isolation.queue``
    - Lock files. They are always empty.

  * - ``mydb.vsql.isolation.deferred`` and
      ``mydb.vsql.isolation.deferred.queue``
    - Lock files. They are always empty.

You can delete the lock files when no connections to the database are open.

When the last connection closes, it puts all of the pages of the log into the
database file. Then it deletes the log and the lock files. Thus, only the
database file stays. On Windows, the lock files stay. For the details of these
files, see :doc:`file-format`.

Crash Recovery
--------------

When a statement that changes the database is complete, vsql adds the pages
that it changed to the end of the write-ahead log. Then it syncs the log to the
disk. At this point, the statement is committed. Then vsql copies the pages
into the database file. It does not sync the database file, because the log
has all of the changes that are not on the disk yet.

If the process stops before vsql syncs the log, the statement is not in the
log. Thus, the statement did not occur. If the process stops after the sync,
the next connection copies the statement into the database file again, before
it reads or changes the file. You do not have to do anything to recover a
database. Open it, from any process (such as ``vsql cli``).

If a transaction was active when its process stopped, a later connection rolls
it back. This occurs when that connection changes the database, and no other
connections to the file are open (because the transaction can be one of
theirs). Until then, the rows that the transaction changed stay locked. See
:ref:`mvcc:Crashed Transactions`.

A ``COMMIT`` that changes more than one database file (see
:doc:`catalogs-and-schemas`) commits to each file in turn. If the process stops
during the ``COMMIT``, the files that the ``COMMIT`` got to keep the changes,
and the other files do not.

Power Failures on macOS
-----------------------

On Linux and Windows, a sync of a file waits until the drive writes it to
permanent storage. On macOS, ``fsync`` only gives the data to the drive. The
drive can keep the data in its cache for some time, and write it in a different
order. Thus, on macOS by default:

- If the process stops, a committed statement is never lost, because the
  operating system still has the changes.

- If the power fails or the operating system stops, a committed statement can
  be lost. The database file can also become corrupt.

The ``full_fsync`` connection option (see ``ConnectionOptions`` in
:ref:`language-v:Opening a Connection`) syncs with ``fcntl(F_FULLFSYNC)``. This
also waits until the drive writes its cache:

.. code-block:: v

   mut options := vsql.default_connection_options()
   options.full_fsync = true
   mut db := vsql.open_database('mydb.vsql', options)!

It is off by default, because it is much slower. On a Mac, ``vsql bench`` on a
file runs 7 to 15 times fewer transactions each second (see :doc:`benchmark`).
``vsql bench -full-fsync`` measures it. On other systems, vsql accepts the
option, but it changes nothing. At this time, you can set it only from V and
with ``vsql bench``. The other commands of the CLI, ``vsql server`` and the C
library (see :doc:`language-c`) always use ``fsync``.

Backups
-------

``vsql out`` writes the schema and the data of a database as SQL. ``vsql in``
loads this SQL into a new database (see :doc:`cli-out` and :doc:`cli-in`):

.. code-block:: text

   $ vsql out mydb.vsql > backup.sql
   $ vsql in restored.vsql < backup.sql

``vsql out`` reads each table with its own statement. Thus, if a different
connection changes the database while ``vsql out`` runs, the tables can come
from different points in time. To get a consistent backup, run it when nothing
else changes the database.

You can also copy the database file, if:

- No connection has the file open, or nothing changes the file while you copy
  it.

- You copy the ``.wal`` file with it, if there is one. A log exists only when a
  connection is open, or when the last process that had the database open
  stopped and did not close it.

Before you replace a database file with an older copy (such as when you restore
a backup), delete the ``.wal`` file next to it. If you do not, the next
connection copies the statements in the log over the restored file.
