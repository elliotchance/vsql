PostgreSQL Server
=================

vsql can run as a server, and each PostgreSQL-compatible driver can connect
to it. Thus, you can use a database client that you know, or that has more
features. See the :doc:`list of supported clients <postgresql-clients>`.

To get the ``vsql`` command, see :doc:`install`. Start the server with a
database file. If the file does not exist, the server creates it:

.. code-block:: text

   $ vsql server mydb.vsql
   vsql v1.10.0 2026-12-19
   ready on 127.0.0.1:3210

.. contents::
   :local:

Connections
-----------

vsql ignores all authentication values (such as the user, the password and the
database). Connect to ``127.0.0.1:3210``. To listen on a different port, use
``-port`` (see :doc:`cli-server`).

By default, the server listens only on ``127.0.0.1``. Thus, only clients on
the same machine can connect. To listen on a different address, use
``-host``, such as ``0.0.0.0`` (all IPv4 interfaces) or ``::`` (all
interfaces):

.. code-block:: text

   $ vsql server -host :: mydb.vsql
   vsql v1.10.0 2026-12-19
   ready on [::]:3210

.. warning::

   The server does not examine passwords. Thus, on an address that other
   machines can get to, all persons who can connect to the port can read and
   change the database. Do this only on a trusted network, or block the
   port with a firewall.

The server does not support encrypted connections. It replies ``N`` to an
SSLRequest or a GSSENCRequest. Thus, the client continues without encryption
(in ``psql``, ``sslmode`` and ``gssencmode`` must not be ``require``). The
server cannot cancel a query. Thus, it closes the connection of a
CancelRequest, and does nothing.

There is no limit on the number of clients that connect at the same time. But
a maximum of 256 can be in a transaction at the same time. Each client has its
own connection. Thus, the other clients do not see the changes of a
transaction until it is committed.

Transactions
------------

The server is for PostgreSQL clients. Thus, it is not direct invocation of SQL
(see :doc:`cli-cli`). The same as in PostgreSQL, a statement that is not in a
:doc:`start-transaction` runs in its own transaction. The server commits that
transaction when the statement is complete. When a client disconnects during a
transaction, the server rolls back the transaction.

Differences from vsql
---------------------

Many PostgreSQL clients send a ``SELECT`` without a ``FROM`` (such as
``SELECT 1``). vsql runs these without a change (V201-01).

PostgreSQL clients also set the run-time parameters of PostgreSQL, such as
``SET LOCAL search_path TO public``. ``vsql server`` replies ``SET`` to all
``SET [ SESSION | LOCAL ] <name> { TO | = } ...`` statements, but it does not
run them. A ``SET`` of the SQL standard, such as ``SET SCHEMA``, runs as usual.

When a client connects, ``vsql server`` sends the run-time parameters of
PostgreSQL, because some clients (such as JDBC) need them. For example,
``server_version`` is ``9.3.10`` (the same as ``version()``), and
``client_encoding`` is ``UTF8``.

The server sends the results the same as PostgreSQL:

.. list-table::
  :header-rows: 1

  * - Item
    - What the server sends

  * - The type of a column
    - Its PostgreSQL type, or ``text`` for a type that PostgreSQL does not
      have.

  * - ``NULL``
    - A null value, not the text ``NULL``.

  * - ``BOOLEAN``
    - ``t`` or ``f``.

  * - ``TIME`` or ``TIMESTAMP``
    - The PostgreSQL format, such as ``2024-01-02 03:04:05.5+05:30`` (see
      below).

  * - The precision of a ``TIME`` or ``TIMESTAMP`` column
    - The type modifier.

In the PostgreSQL format of a ``TIME`` or ``TIMESTAMP``, there is a space
between the date and the time, not a ``T``. There are no zeros at the end of
the seconds. The time zone is ``+05:30``, or ``+05`` for full hours.

Protocols
---------

Clients can send their queries with the simple query protocol or with the
extended query protocol. JDBC (and thus DBeaver) uses the extended query
protocol by default. With this protocol, the client prepares a statement one
time, and then executes it with values for its parameters:

- Each parameter (``$1``, ``$2``, and so on) is a dynamic parameter of a
  prepared statement (see :doc:`prepared-statements`). Thus, its data type
  comes from where the statement uses it.
- If vsql cannot find the type of a parameter (such as in ``SELECT $1``), the
  parameter has the type that the client gave it, if there is one.
- The server changes a query of the two protocols in the same ways (such as a
  ``SELECT`` without a ``FROM``).
- A statement runs when the client executes it, in its own transaction (if it
  is not in a :doc:`start-transaction`).
- A value can be text. It can also be binary, for a ``BOOLEAN``,
  ``SMALLINT``, ``INTEGER``, ``BIGINT``, ``REAL``, ``DOUBLE PRECISION`` or text
  type. The server always sends a column of a different type as text, also if
  the client asks for binary.

The same as PostgreSQL, a ``BEGIN`` (see :doc:`start-transaction`) replies
``BEGIN``, not ``START TRANSACTION``. JDBC needs this.

System Catalog
--------------

Clients also read the system catalog of PostgreSQL to list the schemas, tables
and columns. Each connection of a client (but no other connection) has the
parts of the catalog that clients use. The tables and ``current_database()`` are
flagged as ``V5XX`` (see :doc:`sql-flagging-v5xx`):

.. list-table::
  :header-rows: 1

  * - Tables or functions
    - What they have

  * - ``pg_namespace``, ``pg_class``, ``pg_attribute``, ``pg_attrdef`` and
      ``pg_statio_user_tables``
    - The schemas, tables and columns of the database. Each object has its own
      oid.

  * - ``pg_database``
    - The only database, with the name that the client used to connect. This
      name is also ``current_database()``.

  * - ``pg_type``
    - The built-in types (in the ``pg_catalog`` schema). ``format_type()``
      gives the SQL name of a type.

  * - ``pg_roles``, ``pg_tablespace``, ``pg_conversion``, ``pg_collation``,
      ``pg_am`` and ``pg_language``
    - The only user, tablespace, encoding (``UTF8``), collation and index
      access method, and the built-in languages.

  * - ``pg_settings``
    - The run-time parameters.

  * - ``pg_description``, ``pg_shdescription``, ``pg_constraint``,
      ``pg_index``, ``pg_trigger``, ``pg_rewrite``, ``pg_proc``,
      ``pg_aggregate``, ``pg_enum``, ``pg_extension``,
      ``pg_available_extensions``, ``pg_event_trigger``,
      ``pg_foreign_data_wrapper``, ``pg_foreign_server``, ``pg_depend``,
      ``pg_inherits`` and ``pg_default_acl``
    - No rows. There are no comments, constraints, indexes, triggers, rules,
      functions, enums or extensions to show.

  * - ``pg_get_userbyid()``, ``pg_get_function_identity_arguments()``,
      ``obj_description()``, ``shobj_description()``, ``pg_get_expr()``,
      ``pg_get_indexdef()``, ``pg_get_constraintdef()``,
      ``pg_get_ruledef()``, ``pg_tablespace_location()`` and
      ``pg_encoding_to_char()``
    - Functions that return a fixed value. The only user is ``vsql``, there are
      no comments, and a definition is empty.

  * - ``pg_database_size()``, ``pg_total_relation_size()``,
      ``pg_relation_size()``, ``pg_table_size()``, ``pg_indexes_size()`` and
      ``pg_stat_get_numscans()``
    - Size functions that return ``NULL``.

The functions are in the extension ``pg``, which is a part of the ``vsql``
command. The server enables it on the connection of each client:

- The functions are C functions in the ``VSQL`` schema (see
  :ref:`language-c:Extensions`). Other connections do not have them, and vsql
  does not write them to the database.
- A client sees them in the ``ROUTINES`` view of the ``INFORMATION_SCHEMA`` and
  in ``VSQL.FUNCTIONS``.
- A connection that is not a client can enable the extension with
  ``SET EXTENSIONS ENABLE 'pg'`` (see :doc:`set-extensions`). It then has all of
  the functions, but not ``current_database()`` and the tables.

``vsql server`` also accepts the PostgreSQL syntax that clients use in these
queries:

- It removes ``pg_catalog.`` before a name (the catalog is in the default
  schema).
- It changes ``current_schema()`` into ``CURRENT_SCHEMA``.
- It runs a ``NULL`` column of a select list (such as ``SELECT NULL AS size``)
  as a ``BIGINT``.
- The same as PostgreSQL, it sends the name of a column in lowercase if the
  name has no lowercase letters. Thus, ``SELECT relname AS name`` has a
  ``name`` column.

PostgreSQL Types
----------------

vsql has only the data types of standard SQL (see :doc:`data-types`). The
extension ``pg`` adds the names of PostgreSQL. Each name is a temporary domain
(see :doc:`domains`):

.. list-table::
  :header-rows: 1

  * - Name
    - Data type

  * - ``int2``
    - ``SMALLINT``

  * - ``int4`` and ``oid``
    - ``INTEGER``

  * - ``int8``
    - ``BIGINT``

  * - ``float4``
    - ``REAL``

  * - ``float8``
    - ``DOUBLE PRECISION``

  * - ``bool``
    - ``BOOLEAN``

  * - ``text``
    - ``CHARACTER VARYING``

  * - ``timetz``
    - ``TIME(6) WITH TIME ZONE``

  * - ``timestamptz``
    - ``TIMESTAMP(6) WITH TIME ZONE``

  * - ``name``, ``regclass``, ``regnamespace``, ``regproc`` and ``regtype``
    - ``CHARACTER VARYING(255)``

A client can use these names for a column and in a cast:

.. code-block:: sql

  CREATE TABLE people (id int4, name text, active bool);
  SELECT id::int8 FROM people;

The table has the standard type, such as ``INTEGER``. Thus, connections without
the extension can use the table.

A domain is not the same as a type of PostgreSQL:

- A name cannot have a parameter. Use ``TIMESTAMP(3) WITH TIME ZONE``, not
  ``timestamptz(3)``.
- The domains are in the schema that is the current schema when the connection
  enables the extension. For a client, this is ``PUBLIC``. After a
  ``SET SCHEMA``, use the name with its schema, such as ``public.int4``.
- The definition of a permanent view or function, and a ``CHECK`` or a generated
  column of a permanent table, cannot use the names. Use the standard type.
- If the schema already has a domain with one of the names, the client uses that
  domain.
- While a client is connected, no connection can create a permanent domain with
  one of the names in the schema.

Embedding the Server
--------------------

You can also start the server from your V application with
``vsql.new_server()`` (see :ref:`language-v:Server`). These ``ServerOptions``
are on for ``vsql server``, but they are off by default:

.. list-table::
  :header-rows: 1

  * - Option
    - When it is set

  * - ``ignore_pg_set``
    - The server ignores a ``SET`` of a run-time parameter of PostgreSQL.

  * - ``rewrite_pg_syntax``
    - The server accepts the PostgreSQL syntax of catalog queries.

  * - ``lower_case_names``
    - The server sends the column names in lowercase.

The `PostgreSQL Types`_ and the functions of the `System Catalog`_ are in an extension, which only the
``vsql`` command has by default. It is a C extension, ``libvsql/pg.c``. To have
them in your application, call ``libvsql.use_connection_hooks()``
before the server starts:

.. code-block:: v

  import elliotchance.vsql.libvsql

  fn main() {
  	libvsql.use_connection_hooks()
  	// Start the server.
  }

Then compile the extension into the application:

.. code-block:: sh

  v -enable-globals -cc cc -cflags ~/.vmodules/elliotchance/vsql/libvsql/pg.c main.v

The default C compiler of V (tcc) does not register the extension on Linux
ARM64. Thus, use ``-cc cc``.

Without the extension, a client has the tables but not the types and functions.
