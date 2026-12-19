CREATE SCHEMA
=============

.. contents::

Syntax
------

.. code-block:: text

  CREATE SCHEMA [ IF NOT EXISTS ] <schema_name>
      [ DEFAULT CHARACTER SET <character set> ]
      [ <schema_element> ... ]

  <schema_element> ::=
      <create_table>
    | <create_view>
    | <create_sequence>
    | <create_character_set>
    | <create_translation>

A schema is a container for other objects such as tables.

``DEFAULT CHARACTER SET`` is the character set of each column in the schema
with a character string type that doesn't have a ``CHARACTER SET`` (Feature
F461 "Named character sets"), in ``CREATE TABLE`` and ``ALTER TABLE ... ADD
COLUMN``. A column from the query of ``CREATE TABLE ... AS`` or a ``LIKE`` keeps
the type of its column. The default is ``UTF8``. The name can be ``UTF8``,
``SQL_CHARACTER``, ``SQL_TEXT``, ``SQL_IDENTIFIER`` (see :doc:`text`), or one
that ``CREATE CHARACTER SET`` created, with its schema (such as ``s.latin``),
which can be an element of the new schema. Thus, a column of a schema with
``SQL_CHARACTER`` can only store the characters of ``SQL_CHARACTER``. A
character set can't be dropped while it's the default of a schema, other than
by dropping the schema. Any other name is a ``2C000`` error (invalid character
set name). The ``SCHEMATA`` view shows the default.

Each ``CREATE TABLE`` (see :doc:`create-table`), ``CREATE VIEW`` (see
:doc:`create-view`), ``CREATE SEQUENCE`` (see :doc:`create-sequence`),
``CREATE CHARACTER SET`` (see :doc:`create-character-set`) and ``CREATE
TRANSLATION`` (see :doc:`create-translation`) is created in the new schema, in
order. The character sets are created first, and then the translations, so a
column or a ``CHECK`` can use one that's after it. The foreign keys are added
after all of the tables are created, so a ``FOREIGN KEY`` can reference a table
that's after it, and two tables can reference each other. An unqualified name in
them is in the new schema, whatever the current schema is. If one of them fails,
the schema isn't created.

The names of objects only need to be unique within a single schema and referring
to an object in a particular schema is done by prepending the schema name
followed by a period (see examples, and :doc:`catalogs-and-schemas`).

Every catalog already has an ``INFORMATION_SCHEMA`` schema (see
:doc:`information-schema`), so it can't be created.

IF NOT EXISTS
-------------

With ``IF NOT EXISTS``, a schema that already exists (including
``INFORMATION_SCHEMA``) isn't an error. Nothing changes (including the
``CREATE TABLE``, ``CREATE VIEW`` and ``CREATE SEQUENCE`` in the statement,
which aren't created), and the result is ``CREATE SCHEMA 0``. If the schema
doesn't exist, it's the same as ``CREATE SCHEMA``, so the result is
``CREATE SCHEMA 1``.

``IF NOT EXISTS`` is a vsql extension, not standard SQL. It's flagged as
``V101-01`` (see :doc:`sql-flagging`).

Examples
--------

.. code-block:: sql

  CREATE SCHEMA warehouse;

  CREATE TABLE warehouse.products (
      title CHARACTER VARYING(100),
      price FLOAT
  );

  SELECT * FROM warehouse.products;

  CREATE SCHEMA store
    CREATE TABLE orders (customer_id INT REFERENCES customers)
    CREATE TABLE customers (id INT PRIMARY KEY);

See Also
--------

- :doc:`catalogs-and-schemas`
- :doc:`drop-schema`
- :doc:`set-schema`
