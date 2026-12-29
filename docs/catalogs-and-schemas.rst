Catalogs and Schemas

.. contents::

Tables, views and sequences are kept in schemas, and schemas are kept in
catalogs. So the full name of a table has three parts: the catalog, the schema
and the table, such as ``"archive".public.orders``.

Catalogs
--------

A catalog is a database file. A connection starts with the catalog of the file
that it opened. You can attach more files to it as other catalogs. Then a
statement can use the tables of every file, and a transaction can change all of
them.

The name of a catalog is the base name of its file, up to the first ``.``. So
the catalog of ``/tmp/mydb.cool.vsql`` is ``mydb``. The catalog of an in-memory
database (see :doc:`in-memory-database`) is ``:memory:``.

To attach more files:

- With ``vsql cli`` or ``vsql app``, give more than one file (see
  :doc:`cli`). The first file is the current catalog:

  .. code-block:: text

     $ vsql cli main.vsql archive.vsql

- In V, with ``Connection.add_catalog()``, which names the catalog itself (see
  :ref:`language-v:Catalogs`):

  .. code-block:: v

     mut db := vsql.open('main.vsql')!
     db.add_catalog('archive', 'archive.vsql', vsql.default_connection_options())!

Two catalogs cannot have the same name, so ``vsql cli main.vsql other/main.vsql``
fails with ``duplicate catalog: main``. ``vsql server`` only serves one file.

Schemas
-------

Each catalog has its own schemas. Every catalog starts with a ``PUBLIC`` schema,
which is the default, and also has the read-only ``INFORMATION_SCHEMA`` (see
:doc:`information-schema`) and ``VSQL`` (see :doc:`vsql-schema`) schemas. More
schemas are created with :doc:`create-schema`.

Names
-----

The examples on this page use two files, opened with ``vsql cli main.vsql
archive.vsql``. ``main.vsql`` has the customers, and ``archive.vsql`` has their
orders.

A name without a schema is in the current schema, and a name without a catalog
is in the current catalog. So, with ``main.vsql`` opened, ``customers``,
``public.customers`` and ``"main".public.customers`` are all the same table.

The names of catalogs are identifiers like any other name, so they are upper case
unless they are in double quotes (see :doc:`identifiers`). Since a catalog is
usually named after a file with a lower case name, it needs double quotes:

.. code-block:: sql

  SELECT * FROM archive.public.orders;
  -- error 3D000: invalid catalog name: ARCHIVE

A catalog that does not exist is a ``3D000`` error.

:doc:`set-catalog` and :doc:`set-schema` change the current catalog and
schema. ``CURRENT_CATALOG`` and ``CURRENT_SCHEMA`` return them:

.. code-block:: sql

  VALUES ROW(CURRENT_CATALOG, CURRENT_SCHEMA);
  -- COL1: main COL2: PUBLIC

  SET CATALOG 'archive';
  SELECT * FROM orders WHERE id = 12;
  -- ID: 12 CUSTOMER_ID: 2 TOTAL: 15

  SELECT name FROM "main".public.customers WHERE id = 1;
  -- NAME: Alice

  SET CATALOG 'main';

``SET SCHEMA`` can change both at once, such as ``SET SCHEMA
'"archive".public'``.

Temporary Objects
-----------------

A connection can have temporary objects. These statements create them:

- ``CREATE TEMPORARY TABLE`` (see :doc:`create-table`).
- ``CREATE TEMPORARY VIEW`` (see :doc:`create-view`).
- ``CREATE TEMPORARY SEQUENCE`` (see :doc:`create-sequence`).
- ``CREATE TEMPORARY FUNCTION`` (see :doc:`create-function`).
- ``CREATE TEMPORARY DOMAIN`` (see :doc:`create-domain`).
- ``CREATE TEMPORARY COLLATION`` (see :doc:`create-collation`).
- ``CREATE TEMPORARY CHARACTER SET`` (see :doc:`create-character-set`).
- ``CREATE TEMPORARY TRANSLATION`` (see :doc:`create-translation`).
- ``CREATE TEMPORARY CAST`` (see :doc:`create-cast`).
- ``CREATE TEMPORARY SCHEMA`` (see :doc:`create-schema`).

A temporary object is in a schema, the same as a permanent object. Only a cast is
not in a schema. Without a schema in its name, an object is in the current schema.
But only the connection that created it can find it, and vsql drops it when the
connection closes.

.. code-block:: sql

  CREATE TEMPORARY TABLE basket (id INT);
  INSERT INTO public.basket VALUES (1);

  SELECT * FROM basket;
  -- ID: 1

  CREATE TABLE basket (id INT);
  -- error 42P07: duplicate table: ":memory:".PUBLIC.BASKET

- A schema cannot have a permanent object and a temporary object with the same
  name (such as ``42P07``). Thus, a temporary object never hides a different object.
- Each connection has its own temporary objects. Two connections can each have a
  temporary object with the same name.
- A connection cannot create a permanent object while a different connection has a
  temporary object with that name in the schema (such as ``42P07``).
- A connection cannot drop a schema while a different connection has temporary
  objects in it (``2BP01``), also with ``CASCADE``.
- The definition of a permanent view or function does not find temporary objects,
  because other connections can use the view or function.
- The :doc:`information-schema` has the temporary objects of the connection, but
  not those of other connections.

**Use names for temporary objects that no permanent object will have**, such as
``tmp_basket``. If not, a connection that stays open with a temporary ``basket``
prevents a ``CREATE TABLE basket`` on every other connection. You can also put the
temporary objects in a temporary schema (see :ref:`create-schema:Temporary
Schemas`), which cannot have permanent objects.

Queries Across Catalogs
-----------------------

With ``main.vsql`` as the current catalog again:

.. code-block:: sql

  SELECT * FROM customers;
  -- ID: 1 NAME: Alice
  -- ID: 2 NAME: Bob

  SELECT * FROM "archive".public.orders WHERE customer_id = 2;
  -- ID: 12 CUSTOMER_ID: 2 TOTAL: 15

You can use a table in any catalog anywhere that you can use a table, such as
in a join:

.. code-block:: sql

  SELECT c.name, SUM(o.total) AS total
  FROM customers c
  JOIN "archive".public.orders o ON o.customer_id = c.id
  GROUP BY c.name;
  -- NAME: Alice TOTAL: 65
  -- NAME: Bob TOTAL: 15

You can create, change and drop tables, schemas and sequences in a different
catalog in the same way.

A ``FOREIGN KEY`` cannot reference a table in another catalog:

.. code-block:: sql

  CREATE TABLE notes (
    id INT,
    customer_id INT REFERENCES "archive".public.customers (id)
  );
  -- error 0A000: FOREIGN KEY cannot reference a table in another catalog: "archive".PUBLIC.CUSTOMERS

Each catalog has its own ``INFORMATION_SCHEMA``, which only describes that
catalog:

.. code-block:: sql

  SELECT catalog_name
  FROM "archive".information_schema.information_schema_catalog_name;
  -- CATALOG_NAME: archive

Transactions Across Catalogs
----------------------------

A transaction includes every catalog of the connection, not only the current
one. Thus, you can move rows from one file to a different file, and the two
files change, or no file changes:

.. code-block:: sql

  CREATE TABLE "archive".public.customers (
    id INT NOT NULL,
    name VARCHAR(50),
    PRIMARY KEY (id)
  );

  START TRANSACTION;
  INSERT INTO "archive".public.customers SELECT * FROM customers WHERE id = 2;
  DELETE FROM customers WHERE id = 2;
  COMMIT;

  SELECT * FROM customers;
  -- ID: 1 NAME: Alice

  SELECT * FROM "archive".public.customers;
  -- ID: 2 NAME: Bob

A ``ROLLBACK`` undoes the changes to every catalog:

.. code-block:: sql

  START TRANSACTION;
  DELETE FROM customers;
  DELETE FROM "archive".public.customers;
  ROLLBACK;

  SELECT COUNT(*) FROM customers;
  -- COL1: 1

  SELECT COUNT(*) FROM "archive".public.customers;
  -- COL1: 1

``SET CATALOG`` does not start another transaction, so a ``START TRANSACTION``
after it fails with a ``25001`` if a transaction is already active.

Each file has its own lock (see :doc:`locking`). A ``COMMIT`` writes to each
file, one after the other. Thus, a crash during a ``COMMIT`` can leave some of
the files changed (see :ref:`durability:Crash Recovery`).

See Also
--------

- :doc:`create-schema`
- :doc:`set-catalog`
- :doc:`set-schema`
