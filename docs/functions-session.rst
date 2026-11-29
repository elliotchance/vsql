Session Functions
=================

.. contents::
   :local:
   :depth: 1

Session functions return information about the current connection. There are
no parentheses after the names of the standard ones.

CURRENT_CATALOG
^^^^^^^^^^^^^^^

.. code-block:: sql

   CURRENT_CATALOG CHARACTER VARYING

``CURRENT_CATALOG`` is the name of the current catalog, which is the file name
up to the first ``.``. So, if the complete file path is ``/tmp/mydb.cool.vsql``
the ``CURRENT_CATALOG`` would be ``mydb``. It can be changed with
:doc:`set-catalog`.

When using in-memory databases, the ``CURRENT_CATALOG`` will be ``:memory:``.

**Examples**

.. code-block:: sql

  VALUES CURRENT_CATALOG;
  -- COL1: :memory:

**Compatibility**

- **SQL standard:** F762 (CURRENT_CATALOG).
- **Other databases:**

  - PostgreSQL: ``CURRENT_CATALOG`` or ``CURRENT_DATABASE()``.
  - SQL Server: ``DB_NAME()``.
  - MySQL, SQLite and Oracle have no catalogs.

CURRENT_SCHEMA
^^^^^^^^^^^^^^

.. code-block:: sql

   CURRENT_SCHEMA CHARACTER VARYING

``CURRENT_SCHEMA`` reports the current schema. The current schema is where
objects (such as tables, sequences, etc) are located or created when their name
doesn't include a schema. The default schema is ``PUBLIC``. The current schema
can be changed with :doc:`set-schema`.

**Examples**

.. code-block:: sql

  VALUES CURRENT_SCHEMA;
  -- COL1: PUBLIC

**Compatibility**

- **SQL standard:** F763 (CURRENT_SCHEMA).
- **Other databases:**

  - PostgreSQL: ``CURRENT_SCHEMA``.
  - MySQL: ``DATABASE()`` (a MySQL database is a schema).
  - SQL Server: ``SCHEMA_NAME()``.
  - Oracle: ``SYS_CONTEXT('USERENV', 'CURRENT_SCHEMA')``.
  - SQLite has no schemas.

ROW_COUNT
^^^^^^^^^

.. code-block:: sql

   ROW_COUNT() BIGINT

``ROW_COUNT()`` is the number of rows that the previous statement of the
connection inserted, updated or deleted. It's the same value as
:c:func:`SQLRowCount` in libvsql and the ``ROW_COUNT`` of ``GET DIAGNOSTICS``
(see :doc:`sql-client-modules`), so it's ``0`` before the first statement and
after any other statement, such as DDL, a query (including one that calls
``ROW_COUNT()``) or a statement that fails while it runs.

While a statement runs, ``ROW_COUNT()`` is still the row count of the statement
before it. It depends on the connection, so it's ``NOT DETERMINISTIC`` and can't
be in a ``CHECK`` constraint or a generated column.

``ROW_COUNT`` is a vsql extension flagged by ``V413-03`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  UPDATE t SET x = 1 WHERE x IS NULL;
  VALUES ROW_COUNT();
  -- msg: UPDATE 3
  -- COL1: 3

**Compatibility**

- **SQL standard:** not standard. ``GET DIAGNOSTICS ... = ROW_COUNT`` gets the
  same value in an SQL-client module.
- **Other databases:**

  - MySQL: ``ROW_COUNT()``, which is -1 after a query.
  - SQLite: ``changes()``, which isn't changed by a query or DDL.
  - SQL Server: ``@@ROWCOUNT``, which is also the number of rows a query
    returned.
  - PostgreSQL: only ``GET DIAGNOSTICS ... = ROW_COUNT`` in PL/pgSQL.
  - Oracle: only ``SQL%ROWCOUNT`` in PL/SQL.
