.. vernacular: checked

In-Memory Database
==================

To use a database that is only in memory, open the special file name
``:memory:``. vsql does not write to the disk, and the database is gone when
the connection closes:

.. code-block:: v

   mut db := vsql.open(':memory:')!

The CLI also accepts ``:memory:``. If you do not give a file, it also uses an
in-memory database:

.. code-block:: sh

   vsql cli :memory:
   vsql cli

The name of the catalog (see :doc:`catalogs-and-schemas`) is ``:memory:``.

.. contents::

Connections
-----------

Each ``vsql.open(':memory:')`` is a new, empty database, also in the same
program. An in-memory database is only for the connection that opened it.
Another connection cannot use it:

.. code-block:: v

   mut a := vsql.open(':memory:')!
   mut b := vsql.open(':memory:')!

   a.query('CREATE TABLE t (x INTEGER)')!
   b.query('SELECT * FROM t')! // 42P01: no such table: ":memory:".PUBLIC.T

Thus, with ``vsql server :memory:``, each client that connects has its own
empty database. The database is gone when the client disconnects. ``vsql app``
cannot use ``:memory:``, because it opens the database again for each request
(see :doc:`app`).

The database is gone when the connection closes (or the program stops). To
keep it, use ``dump()`` to save it as SQL first (see
:ref:`language-v:Dumping a Database`).

Transactions
------------

Transactions work the same as they do for a file (see :doc:`transactions`).
Thus, a ``ROLLBACK`` (or a statement that fails) removes its changes. No other
connection can use the database, so a transaction never waits for another
transaction.

Options
-------

These ``ConnectionOptions`` (see :ref:`language-v:Opening a Connection`) are
different for an in-memory database:

.. list-table::
  :header-rows: 1

  * - Option
    - For an in-memory database

  * - ``page_size``
    - vsql uses it, and examines it when it opens the database (see below).

  * - ``cache_size``, ``full_fsync`` and the other options for the file
    - They do nothing.

The ``page_size`` must be more than 16 and at most 65535. Otherwise, it is a
``54000`` error. A page that is too small for the data in it (such as 17
bytes) is also a ``54000`` error.

In-Memory Catalogs
------------------

You can also add an in-memory database to a connection as another catalog. It
starts with its ``PUBLIC`` schema, and it is gone when the connection closes. For
only some temporary tables, ``CREATE TEMPORARY TABLE`` is easier (see
:doc:`create-table`):

.. code-block:: v

   mut db := vsql.open('shop.vsql')!
   db.add_catalog('scratch', ':memory:', vsql.default_connection_options())!

   db.query('CREATE TABLE "scratch".public.tmp (x INTEGER)')!
   db.query('INSERT INTO "scratch".public.tmp VALUES (5)')!
