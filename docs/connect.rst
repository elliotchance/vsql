.. vernacular: checked

CONNECT
=======

``CONNECT TO`` opens a different database file, which becomes the current
connection.

.. contents::

Syntax
------

.. code-block:: text

  CONNECT TO <server> [ AS <name> ] [ USER <user> ]
  CONNECT TO DEFAULT

``<server>``, ``<name>`` and ``<user>`` are string literals:

.. list-table::
  :header-rows: 1

  * - Part
    - Value

  * - ``<server>``
    - The path of the database file, or ``':memory:'`` for a new in-memory
      database.

  * - ``<name>``
    - The name of the connection, as an identifier. Thus, ``'foo'`` and
      ``'FOO'`` are the same connection. Without ``AS``, the name is the
      server. Thus, a path such as ``'other.vsql'`` must have an ``AS``.

  * - ``<user>``
    - An identifier. vsql does not use it.

A reserved word, such as ``'SELECT'``, is an identifier only in double quotes
(``'"SELECT"'``).

The connection that was current becomes dormant. You can make it current again
with :doc:`set-connection`. You can use connections only in :doc:`cli` (direct
SQL). You cannot use them with a ``Connection`` in V (use ``vsql.Agent``) or
with the SQL/CLI routines of libvsql.

``DEFAULT`` is the file that ``vsql cli`` opened when it started. The first
statement makes the default connection, unless a connection statement
(``CONNECT TO``, ``SET CONNECTION`` or ``DISCONNECT``) runs first. After a
connection statement, there is no implicit connection.

Each connection is a different database. A transaction can be across more than
one connection. When it is active on one connection, the first statement on a
different connection starts a part of it there. This part has the same access
mode and isolation level, unless ``SET LOCAL TRANSACTION`` changes them (see
:doc:`set-transaction`).

A :doc:`commit` or :doc:`rollback` on one of the connections ends all of the
parts. First, ``COMMIT`` checks the deferred constraints of all of the parts. If
one of them fails, vsql rolls back all of the parts. The commit of more than one
database is not atomic. If the commit of one database fails (such as because of
a disk error), the databases before it stay committed.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``08001``
    - vsql cannot open the file.

  * - ``08002``
    - A different connection has the same name.

  * - ``08003``
    - A statement has no current connection (after a connection statement).

  * - ``28000``
    - The user is not an identifier.

  * - ``2E000``
    - The name is not an identifier (invalid connection name).

Examples
--------

.. code-block:: text

   $ vsql cli main.vsql
   vsql> CONNECT TO 'archive.vsql' AS 'archive';
   CONNECT (0.012s)

   vsql> SELECT * FROM orders;

   vsql> SET CONNECTION DEFAULT;
   SET CONNECTION (0s)

See Also
--------

- :doc:`disconnect`
- :doc:`set-connection`
- :doc:`set-catalog` (to use more than one file in a statement)
