.. vernacular: checked

COMMENT
=======

.. contents::

``COMMENT`` sets or removes the comment of an object. The comment is text that
tells a person what the object is for. Each kind of object has its own form
of the statement. All forms have the same ``<comment>``:

.. code-block:: text

  <comment> ::=
      <character string literal>
    | NULL

An object has a maximum of one comment. Thus, a new comment replaces the old
comment. ``NULL`` or an empty string removes the comment. ``COMMENT`` is the
only statement that sets or removes a comment. A ``CREATE`` statement, such as
``CREATE TABLE``, has no clause for a comment.

The object must exist. An object of the ``INFORMATION_SCHEMA`` or the ``VSQL``
schema cannot have a comment (``42501``). When an object is dropped, its
comment is dropped with it.

``COMMENT`` changes the database, like an ``UPDATE``. It is part of the
transaction, so ``ROLLBACK`` undoes it. Two transactions cannot change the
same comment at the same time (``40001``).

Table
-----

.. code-block:: text

  COMMENT ON TABLE <table name> IS <comment>

The table must be a base table (``42P01``). For a view, use ``COMMENT ON
VIEW``. A table keeps its comments when it is renamed. ``DROP TABLE`` drops the
comment of the table and the comments of its columns.

.. code-block:: sql

  CREATE TABLE products (id INT PRIMARY KEY, name VARCHAR(100));
  COMMENT ON TABLE products IS 'The products that we sell';

Column
------

.. code-block:: text

  COMMENT ON COLUMN <table name> . <column name> IS <comment>

The column must be a column of a base table (``42703``). The name of a column
must have its table. It can also have the schema and the catalog, such as
``public.products.name``. ``ALTER TABLE ... DROP COLUMN`` drops the comment of
the column.

.. code-block:: sql

  COMMENT ON COLUMN products.name IS 'The name on the label';

View
----

.. code-block:: text

  COMMENT ON VIEW <table name> IS <comment>

The view must exist (``42P01``). The columns of a view cannot have a comment.

.. code-block:: sql

  CREATE VIEW names AS SELECT name FROM products;
  COMMENT ON VIEW names IS 'The names of the products';

Index
-----

.. code-block:: text

  COMMENT ON INDEX <index name> IS <comment>

The index must exist (``42704``), see :doc:`create-index`. The comment of an
index is dropped with the index, also when its table is dropped.

.. code-block:: sql

  CREATE INDEX products_name ON products (name);
  COMMENT ON INDEX products_name IS 'To find a product by its name';

Schema
------

.. code-block:: text

  COMMENT ON SCHEMA <schema name> IS <comment>

The schema must exist (``3F000``). The ``PUBLIC`` schema can have a comment.

.. code-block:: sql

  CREATE SCHEMA warehouse;
  COMMENT ON SCHEMA warehouse IS 'The stock of each warehouse';

Sequence
--------

.. code-block:: text

  COMMENT ON SEQUENCE <sequence generator name> IS <comment>

The sequence must exist (``42P01``).

.. code-block:: sql

  CREATE SEQUENCE order_numbers;
  COMMENT ON SEQUENCE order_numbers IS 'The number of the next order';

Function
--------

.. code-block:: text

  COMMENT ON FUNCTION <routine name> IS <comment>

The function must be a function that ``CREATE FUNCTION`` made (``42883``). A
function that a client registers is not in the file, so it cannot have a
comment. ``CREATE OR REPLACE FUNCTION`` keeps the comment of the function that
it replaces.

.. code-block:: sql

  CREATE FUNCTION with_tax(price NUMERIC(10, 2)) RETURNS NUMERIC(10, 2)
    CONTAINS SQL RETURN price * 1.2;
  COMMENT ON FUNCTION with_tax IS 'The price with the tax';

Character Set
-------------

.. code-block:: text

  COMMENT ON CHARACTER SET <character set name> IS <comment>

The character set must be a character set that ``CREATE CHARACTER SET`` made
(``2C000``).

.. code-block:: sql

  CREATE CHARACTER SET latin GET utf8;
  COMMENT ON CHARACTER SET latin IS 'The text from the old system';

Collation
---------

.. code-block:: text

  COMMENT ON COLLATION <collation name> IS <comment>

The collation must be a collation that ``CREATE COLLATION`` made (``42704``).

.. code-block:: sql

  CREATE COLLATION names_ci FOR utf8 FROM ucs_basic_ci NO PAD;
  COMMENT ON COLLATION names_ci IS 'Names, without the case';

Translation
-----------

.. code-block:: text

  COMMENT ON TRANSLATION <transliteration name> IS <comment>

The translation must be a translation that ``CREATE TRANSLATION`` made
(``42704``).

.. code-block:: sql

  CREATE TRANSLATION upper_latin FOR utf8 TO latin FROM uppercase;
  COMMENT ON TRANSLATION upper_latin IS 'To the text of the old system';

Dump
----

A dump (see :doc:`cli-out`) has a ``COMMENT`` for each comment, after the
``CREATE`` statement of the object. The dump also has each comment as an SQL
comment before the object. The comment of a table is before the ``CREATE
TABLE``, and the comment of a column is before the column. Thus, you can read
the comments with the definition of the object. The SQL comments do nothing
when you load the dump. An SQL comment is always one line, so each line break
of the comment becomes a space there.

.. code-block:: sql

  -- The products that we sell
  CREATE TABLE "PUBLIC"."PRODUCTS" (
    "ID" INTEGER NOT NULL,
    -- The name on the label
    "NAME" CHARACTER VARYING(100),
    PRIMARY KEY ("ID")
  );

  COMMENT ON TABLE "PUBLIC"."PRODUCTS" IS 'The products that we sell';
  COMMENT ON COLUMN "PUBLIC"."PRODUCTS"."NAME" IS 'The name on the label';

Comments
--------

A comment is the ``COMMENT`` property of the object. Thus,
``VSQL.OBJECT_PROPERTIES`` (see :doc:`vsql-schema`) has a row for each comment of
the catalog, with ``COMMENT`` as the ``PROPERTY_NAME``.

The tables are first, ordered by the name of the table. The comment of a table
is before the comments of its columns, and the columns are in their order in the
table. The other objects are after the tables, ordered by
``OBJECT_TYPE`` and then by name. The view has these columns:

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``OBJECT_TYPE``
    - The kind of object that has the comment: ``TABLE``, ``COLUMN``,
      ``VIEW``, ``INDEX``, ``SCHEMA``, ``SEQUENCE``, ``FUNCTION``,
      ``CHARACTER SET``, ``COLLATION`` or ``TRANSLATION``.

  * - ``OBJECT_NAME``
    - The full name of the object, without the catalog. Each part of the name
      is in double quotes. Examples are ``"PUBLIC"."PRODUCTS"`` for a table,
      ``"PUBLIC"."PRODUCTS"."NAME"`` for a column and ``"PUBLIC"`` for a
      schema.

  * - ``PROPERTY_NAME``
    - ``COMMENT``. The view also has rows for the other properties, such as
      ``CREATED``.

  * - ``CHARACTER_VALUE``
    - The comment.

.. code-block:: sql

  SELECT object_type, object_name, character_value
  FROM vsql.object_properties
  WHERE property_name = 'COMMENT';
  -- OBJECT_TYPE: TABLE OBJECT_NAME: "PUBLIC"."PRODUCTS" CHARACTER_VALUE: The products that we sell
  -- OBJECT_TYPE: COLUMN OBJECT_NAME: "PUBLIC"."PRODUCTS"."NAME" CHARACTER_VALUE: The name on the label

A name in double quotes can have a ``.`` in it. Thus, do not split
``OBJECT_NAME`` at each ``.``. ``UNQUOTE_IDENT`` (see
:doc:`functions-quoting-and-escaping`) gives the name of one part. A negative
position is from the end, so -1 is the column and -2 is its table:

.. code-block:: sql

  -- The comments of the columns of a table.
  SELECT UNQUOTE_IDENT(object_name, -1) AS column_name, character_value AS comment
  FROM vsql.object_properties
  WHERE property_name = 'COMMENT'
    AND object_type = 'COLUMN'
    AND UNQUOTE_IDENT(object_name, -2) = 'PRODUCTS'
    AND UNQUOTE_IDENT(object_name, -3) = 'PUBLIC';
  -- COLUMN_NAME: NAME COMMENT: The name on the label

``SQLTables`` and ``SQLColumns`` of the C library (see :doc:`libvsql.h`) also
have the comments, in ``REMARKS``. A comment that has more than 254 characters
is truncated there.

Extensions
----------

``COMMENT`` is not in the SQL standard. Each form is flagged with its own
feature, from ``V020-01`` (``COMMENT ON TABLE``) to ``V020-10`` (``COMMENT ON
TRANSLATION``), see :doc:`sql-flagging-v0xx`. ``VSQL.OBJECT_PROPERTIES`` is flagged
as ``V606-01`` (see :doc:`sql-flagging-v6xx`).

PostgreSQL, Oracle and H2 also have ``COMMENT``, with the same syntax for
tables and columns. V's ORM uses ``COMMENT`` for the ``@[comment]`` attribute
(see :doc:`v-orm`).

A comment does not change the version of the file format (see
:doc:`file-format`). An older version of vsql ignores the comments. If it changes
an object, such as with ``ALTER TABLE``, the object has no comments after that.
