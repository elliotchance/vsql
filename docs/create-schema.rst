CREATE SCHEMA
=============

``CREATE SCHEMA`` creates a schema. A schema contains other objects, such as
tables.

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ TEMPORARY ] SCHEMA [ IF NOT EXISTS ] <schema_name>
      [ DEFAULT CHARACTER SET <character set> ]
      [ <schema_element> ... ]

  <schema_element> ::=
      <create_table>
    | <create_view>
    | <create_sequence>
    | <create_domain>
    | <create_type>
    | <create_character_set>
    | <create_collation>
    | <create_translation>

The names of objects must be unique only in one schema. To refer to an object
in a schema, put the schema name and a period before its name. See the
examples, and :doc:`catalogs-and-schemas`.

All catalogs already have an ``INFORMATION_SCHEMA`` schema (see
:doc:`information-schema`), thus you cannot create it.

Default Character Set
---------------------

``DEFAULT CHARACTER SET`` (Feature F461 "Named character sets") is the
character set of each column of the schema that has a character string type
without a ``CHARACTER SET``. This applies to the columns of ``CREATE TABLE`` and
``ALTER TABLE ... ADD COLUMN``. A column from the query of
``CREATE TABLE ... AS`` or from a ``LIKE`` keeps the type of its column. The
default is ``UTF8``. The ``SCHEMATA`` view shows the default character set.

The name can be ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` or
``SQL_IDENTIFIER`` (see :doc:`text`). It can also be a character set from
``CREATE CHARACTER SET``, with its schema (such as ``s.latin``). That character
set can be an element of the new schema. A different name causes ``2C000``
(invalid character set name).

For example, a column of a schema with ``SQL_CHARACTER`` can contain only the
characters of ``SQL_CHARACTER``. You cannot drop a character set while it is
the default of a schema, but you can drop the schema.

Schema Elements
---------------

vsql creates each element in the new schema, in order. The elements are
:doc:`create-table`, :doc:`create-view`, :doc:`create-sequence`,
:doc:`create-character-set`, :doc:`create-collation` and
:doc:`create-translation`. But vsql creates the character sets first, and
then the translations. Thus, a column or a ``CHECK`` can use a character set
or translation that is after it.

vsql adds the foreign keys after it creates all of the tables. Thus, a
``FOREIGN KEY`` can reference a table that is after it, and two tables can
reference each other. A name without a schema in an element is in the new
schema, for all current schemas. If one of the elements fails, vsql does not
create the schema.

IF NOT EXISTS
-------------

With ``IF NOT EXISTS``, a schema that exists (also ``INFORMATION_SCHEMA``) does
not cause an error. Nothing changes, and the result is ``CREATE SCHEMA 0``. vsql
does not create the elements of the statement. If the schema does not exist,
the statement is the same as ``CREATE SCHEMA``, and the result is
``CREATE SCHEMA 1``.

``IF NOT EXISTS`` is a vsql extension, not standard SQL. The SQL flagger flags
it with ``V101-01`` (see :doc:`sql-flagging`).

Temporary Schemas
-----------------

``CREATE TEMPORARY SCHEMA`` creates a schema that only this connection can use.
vsql drops the schema and its objects when the connection closes, and does not
write them to a file.

All of the objects in the schema must be temporary, and you must write
``TEMPORARY`` in the statement that creates each object:

.. code-block:: sql

  CREATE TEMPORARY SCHEMA tmp;

  CREATE TABLE tmp.basket (id INT);
  -- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".TMP.BASKET

  CREATE TEMPORARY TABLE tmp.basket (id INT);
  INSERT INTO tmp.basket VALUES (1);

  SELECT * FROM tmp.basket;
  -- ID: 1

- You can create each type of temporary object in the schema (see
  :ref:`catalogs-and-schemas:Temporary Objects`). A translation cannot be
  temporary. Thus, it cannot be in a temporary schema.
- Each schema element must also have ``TEMPORARY``, such as
  ``CREATE TEMPORARY SCHEMA tmp CREATE TEMPORARY TABLE basket (id INT)``.
- The name cannot be the name of a different schema (``42P06``). No connection can
  create a permanent schema with the name while the temporary schema exists. But
  two connections can each have a temporary schema with the same name.
- The definition of a permanent object cannot use the schema (``3F000``). But a
  column of a permanent table can use a domain in the schema. The table does not
  keep the name of the domain (see :ref:`create-domain:Temporary Domains`).
- After ``SET SCHEMA 'tmp'``, a new temporary object without a schema is in
  ``tmp``.
- Transactions include the schema. A ``ROLLBACK`` also undoes the
  ``CREATE TEMPORARY SCHEMA``.

``CREATE TEMPORARY SCHEMA`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V101-02`` (see :doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2C000``
    - The ``DEFAULT CHARACTER SET`` is not a character set.

  * - ``42601``
    - An element of a temporary schema does not have ``TEMPORARY``.

  * - ``42P06``
    - The schema exists (without ``IF NOT EXISTS``).

An element can also cause the errors of its statement.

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
