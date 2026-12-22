.. vernacular: checked

PostgreSQL Clients
==================

vsql can run as a server for PostgreSQL clients (see :doc:`server`). But
when some clients connect, they run complex queries that are only for
PostgreSQL. vsql cannot run these queries, thus these clients do not work.
This page shows the clients that we know about, and if they work.

To tell about a different client, `open an issue
<https://github.com/elliotchance/vsql/issues>`_, or fork the repository and
change this page.

Usually, the connection values are:

.. list-table::
  :header-rows: 1

  * - Value
    - Setting

  * - **Host**
    - 127.0.0.1

  * - **Port**
    - 3210 (this is not the default port of PostgreSQL)

  * - **Username**
    - All values are permitted, also an empty value.

  * - **Password**
    - All values are permitted, also an empty value.

  * - **Database**
    - All values are permitted, also an empty value.

.. contents::

Command Line
------------

✔ psql
^^^^^^

vsql supports ``psql``, the official command line client of PostgreSQL:

.. code-block:: sh

  psql -h 127.0.0.1 -p 3210

GUI Applications
----------------

✔ DBeaver
^^^^^^^^^

vsql supports DBeaver (with its PostgreSQL driver):

1. Create a new connection with **PostgreSQL**.
2. On the **Main** tab, set these values:

   - Host: 127.0.0.1
   - Port: 3210
   - Database: Any value (the default ``postgres`` is correct).
   - Authentication: Database Native, with any username (such as ``vsql``) and
     an empty password.

3. Click **Test Connection** or **Finish**.

You can look at the schemas, tables and columns, and see and query the data.
DBeaver shows some errors for items that vsql does not have, such as the
**Extensions** folder of a database. DBeaver shows no constraints, indexes
or triggers, because their catalog tables have no rows (see
:ref:`server:System Catalog`).

✔ TablePlus
^^^^^^^^^^^

vsql supports TablePlus with these connection options:

- Host/Socket: 127.0.0.1
- Port: 3210
- User: vsql
- Password: Keep it empty.
- Database: Keep it empty.
- SSL mode: DISABLED

VSCode
------

✖ PostgreSQL (ckolkman.vscode-postgres)
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

vsql does not support this extension, because it runs some complex queries.
See some of the
`queries <https://gist.github.com/elliotchance/257951d705132134b882258c83297dd6>`_.

✔ SQLTools (mtxr.sqltools)
^^^^^^^^^^^^^^^^^^^^^^^^^^

vsql supports this extension. vsql cannot run some of its queries, but the
connection works, and your queries run:

- Connect using: Server and Port
- Server Address: 127.0.0.1
- Port: 3210
- Database: vsql
- Username: vsql
- Use password: Use empty password
- SSL: Disabled
