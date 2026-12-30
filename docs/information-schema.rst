Information Schema
==================

.. contents::

Every catalog has an ``INFORMATION_SCHEMA`` schema with tables that describe the
schemas, tables, columns, constraints, sequences, types and routines in the
catalog. You can query them like any other table:

.. code-block:: sql

  CREATE TABLE products (id INT PRIMARY KEY, title VARCHAR(100) NOT NULL);

  SELECT table_name, table_type FROM information_schema.tables
  WHERE table_schema = 'PUBLIC';
  -- TABLE_NAME: PRODUCTS TABLE_TYPE: BASE TABLE

  SELECT column_name, data_type, character_maximum_length, is_nullable
  FROM information_schema.columns
  WHERE table_name = 'PRODUCTS';
  -- COLUMN_NAME: ID DATA_TYPE: INTEGER CHARACTER_MAXIMUM_LENGTH: NULL IS_NULLABLE: NO
  -- COLUMN_NAME: TITLE DATA_TYPE: CHARACTER VARYING CHARACTER_MAXIMUM_LENGTH: 100 IS_NULLABLE: NO

The SQL standard defines the tables as views (ISO/IEC 9075-11). vsql builds
them from the table definitions each time that you read them. A table that is
created in a transaction is described only in that transaction, until it is
committed.

You cannot change the ``INFORMATION_SCHEMA``. It is a ``42501`` error to
create, change or drop anything in it (or the schema itself). It is not stored
in the database file, and is not part of a dump. Virtual tables (see
:ref:`language-v:Virtual Tables`) are not described, because they are part of
a connection, not the catalog. Views created with :doc:`create-view` are described like
tables (see ``TABLES``, ``COLUMNS`` and ``VIEWS``).

``SCHEMATA``
------------

One row for each schema, including the ``INFORMATION_SCHEMA`` and ``VSQL``
(see :doc:`vsql-schema`) schemas, ordered by name.

.. code-block:: sql

  CREATE SCHEMA sales;

  SELECT schema_name, schema_owner FROM information_schema.schemata;
  -- SCHEMA_NAME: INFORMATION_SCHEMA SCHEMA_OWNER: _SYSTEM
  -- SCHEMA_NAME: PUBLIC SCHEMA_OWNER: _SYSTEM
  -- SCHEMA_NAME: SALES SCHEMA_OWNER: _SYSTEM
  -- SCHEMA_NAME: VSQL SCHEMA_OWNER: _SYSTEM

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``CATALOG_NAME``, ``SCHEMA_NAME``
    - The catalog and name of the schema.

  * - ``SCHEMA_OWNER``
    - Always ``_SYSTEM``. vsql does not have users yet, so ``_SYSTEM`` is the
      default (and only) user, and it owns everything. It can only be written
      as a delimited identifier (``"_SYSTEM"``), so it cannot be the same as a
      user that is created later. The SQL standard makes the
      ``INFORMATION_SCHEMA`` its own owner, but in vsql it is ``_SYSTEM`` too.

  * - ``DEFAULT_CHARACTER_SET_CATALOG``, ``DEFAULT_CHARACTER_SET_SCHEMA``,
      ``DEFAULT_CHARACTER_SET_NAME``
    - The catalog, ``INFORMATION_SCHEMA`` and ``UTF8`` (see
      ``CHARACTER_SETS``).

  * - ``SQL_PATH``
    - Always ``NULL`` (SQL paths are not supported).

``TABLES``
----------

One row for each table and view (see :doc:`create-view`), including the tables
of the ``INFORMATION_SCHEMA`` (which are a ``VIEW``). Rows are ordered by schema and table name.

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``TABLE_CATALOG``, ``TABLE_SCHEMA``, ``TABLE_NAME``
    - The fully qualified name of the table.

  * - ``TABLE_TYPE``
    - ``BASE TABLE``, ``LOCAL TEMPORARY`` for the table of a
      ``CREATE TEMPORARY TABLE``, or ``VIEW`` for a view and the tables of the
      ``INFORMATION_SCHEMA``. Only the temporary tables of this connection are in
      the table (see :ref:`catalogs-and-schemas:Temporary Objects`).

  * - ``IS_INSERTABLE_INTO``
    - ``YES``, or ``NO`` for a view that is not updatable (see :doc:`create-view`)
      and the tables of the ``INFORMATION_SCHEMA``.

  * - ``IS_TYPED``
    - Always ``NO``.

  * - ``SELF_REFERENCING_COLUMN_NAME``, ``REFERENCE_GENERATION``,
      ``USER_DEFINED_TYPE_CATALOG``, ``USER_DEFINED_TYPE_SCHEMA``,
      ``USER_DEFINED_TYPE_NAME``
    - Always ``NULL`` (typed tables are not supported).

  * - ``COMMIT_ACTION``
    - ``PRESERVE`` for a temporary table, otherwise ``NULL``.

``VIEWS``
---------

One row for each view in ``TABLES``, in the same order: the views made by
:doc:`create-view` and the tables of the ``INFORMATION_SCHEMA``.

.. code-block:: sql

  SELECT table_name, check_option, is_updatable FROM information_schema.views
  WHERE table_name = 'TABLES';
  -- TABLE_NAME: TABLES CHECK_OPTION: NONE IS_UPDATABLE: NO

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``TABLE_CATALOG``, ``TABLE_SCHEMA``, ``TABLE_NAME``
    - The fully qualified name of the view.

  * - ``VIEW_DEFINITION``
    - The SQL of the view's query, as it was written. It is ``NULL`` for the tables of the
      ``INFORMATION_SCHEMA``, which are built by vsql rather than by a query.

  * - ``CHECK_OPTION``
    - ``CASCADED`` or ``LOCAL`` for a view with a ``CHECK OPTION``, otherwise
      ``NONE``.

  * - ``IS_UPDATABLE``, ``INSERTABLE_INTO``
    - ``YES`` for a view that is updatable (see :doc:`create-view`), otherwise
      ``NO``.

``VIEW_COLUMN_USAGE``, ``VIEW_ROUTINE_USAGE`` and ``VIEW_TABLE_USAGE``
----------------------------------------------------------------------

The columns, routines and tables that the query of each view made by
:doc:`create-view` uses:

- A table is a table or view that the query reads, but not the tables that
  another view reads for it. A derived table (a subquery in the ``FROM``) is not
  a table, but the tables that it reads are.
- A column is a column of one of those tables that the query references,
  including with ``*``. A column of a table with a correlation name (such as
  ``t AS x (a, b)``) is the column of the table.
- A routine is a function that is registered with ``create_function`` (see
  ``ROUTINES``), by its specific name. A function that is built into vsql
  is not a routine.

A view that cannot be read (such as when a table that it reads was dropped) uses
nothing. The tables of the ``INFORMATION_SCHEMA`` do not use anything that is
described here.

.. code-block:: sql

  CREATE TABLE t (x INT, y INT);
  CREATE VIEW v AS SELECT x, CBRT(y) AS c FROM t;
  SELECT table_name, column_name FROM information_schema.view_column_usage;
  -- TABLE_NAME: T COLUMN_NAME: X
  -- TABLE_NAME: T COLUMN_NAME: Y

``VIEW_COLUMN_USAGE`` and ``VIEW_TABLE_USAGE`` have the
``VIEW_CATALOG``, ``VIEW_SCHEMA`` and ``VIEW_NAME`` of the view, then the
``TABLE_CATALOG``, ``TABLE_SCHEMA`` and ``TABLE_NAME`` of a table that it uses
(and ``COLUMN_NAME`` for a column). ``VIEW_ROUTINE_USAGE`` has the
``TABLE_CATALOG``, ``TABLE_SCHEMA`` and ``TABLE_NAME`` of the view, then the
``SPECIFIC_CATALOG``, ``SPECIFIC_SCHEMA`` and ``SPECIFIC_NAME`` of a routine.

``COLUMNS``
-----------

One row for each column of each table in ``TABLES``.

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``TABLE_CATALOG``, ``TABLE_SCHEMA``, ``TABLE_NAME``
    - The fully qualified name of the table.

  * - ``COLUMN_NAME``
    - The name of the column.

  * - ``ORDINAL_POSITION``
    - The position of the column in the table, starting at 1.

  * - ``COLUMN_DEFAULT``
    - The SQL of the ``DEFAULT``, such as ``'it''s'`` or ``CURRENT_DATE``, or
      ``NULL`` if the column does not have one. A ``DEFAULT NULL`` is the text
      ``NULL``. It is the text as it was written, so ``DEFAULT +.5`` is
      ``+.5``, rather than ``0.5``. A table created by an older version has
      the text that vsql printed it as.

  * - ``IS_NULLABLE``
    - ``NO`` for a ``NOT NULL`` or ``PRIMARY KEY`` column, otherwise ``YES``.

  * - ``DATA_TYPE``
    - The name of the data type, without its size, such as
      ``CHARACTER VARYING``, ``NUMERIC``, ``TIMESTAMP`` or
      ``TIME WITH TIME ZONE``. A ``FLOAT`` is a ``DOUBLE PRECISION``.
      ``USER-DEFINED`` for a distinct type (see :doc:`distinct-types`), and then
      the length and precision columns are ``NULL``.

  * - ``CHARACTER_MAXIMUM_LENGTH``, ``CHARACTER_OCTET_LENGTH``
    - For a character string type, the length in characters, and the most
      bytes that it can use (4 for each character in UTF-8). For a binary
      string type, the length in octets (for both).

  * - ``NUMERIC_PRECISION``, ``NUMERIC_PRECISION_RADIX``, ``NUMERIC_SCALE``
    - For numbers, the precision in binary digits (``SMALLINT`` is 16,
      ``INTEGER`` is 32, ``BIGINT`` is 64, ``REAL`` is 24 and
      ``DOUBLE PRECISION`` is 53) or decimal digits (``NUMERIC`` and
      ``DECIMAL``, which have a precision of 1000 if it is not specified, and
      ``DECFLOAT``). The scale is ``NULL`` for ``REAL``, ``DOUBLE PRECISION``
      and ``DECFLOAT``.

  * - ``DATETIME_PRECISION``
    - For ``DATE`` (0), ``TIME``, ``TIMESTAMP`` and an interval, the
      fractional seconds precision (0 for an interval without ``SECOND``).

  * - ``INTERVAL_TYPE``, ``INTERVAL_PRECISION``
    - For an interval, its fields (such as ``DAY TO SECOND``) and the
      precision of its leading field, otherwise ``NULL``.

  * - ``CHARACTER_SET_CATALOG``, ``CHARACTER_SET_SCHEMA``,
      ``CHARACTER_SET_NAME``
    - For a character string type, the catalog, ``INFORMATION_SCHEMA`` and
      the name of its character set. A type without a ``CHARACTER SET`` is
      ``UTF8``.

  * - ``COLLATION_CATALOG``, ``COLLATION_SCHEMA``, ``COLLATION_NAME``
    - For a character string type, the catalog, schema and name of its
      collation (see :ref:`text:Collations`). A column without one has
      ``INFORMATION_SCHEMA`` and ``UCS_BASIC``, the default collation.

  * - ``DTD_IDENTIFIER``
    - The ordinal position, as text.

  * - ``IS_SELF_REFERENCING``
    - Always ``NO``.

  * - ``IS_IDENTITY``
    - ``YES`` for an identity column, otherwise ``NO``.

  * - ``IDENTITY_GENERATION``
    - ``ALWAYS`` or ``BY DEFAULT`` for an identity column, otherwise ``NULL``.

  * - ``IDENTITY_START``, ``IDENTITY_INCREMENT``, ``IDENTITY_MAXIMUM``,
      ``IDENTITY_MINIMUM``
    - The ``START WITH``, ``INCREMENT BY``, ``MAXVALUE`` and ``MINVALUE`` of the
      sequence of an identity column, as text, otherwise ``NULL``.

  * - ``IDENTITY_CYCLE``
    - ``YES`` or ``NO`` for an identity column, otherwise ``NULL``.

  * - ``IS_GENERATED``
    - ``ALWAYS`` for a generated column, otherwise ``NEVER``.

  * - ``GENERATION_EXPRESSION``
    - The expression of a generated column, with its parentheses, as it was
      written (such as ``(x + 1)``), otherwise ``NULL``. A table created by
      an older version has the text that vsql printed it as.

  * - ``IS_UPDATABLE``
    - ``YES``, or ``NO`` for a column of a view that is not updatable (see
      :doc:`create-view`) and the tables of the ``INFORMATION_SCHEMA``.

  * - ``DOMAIN_CATALOG``, ``DOMAIN_SCHEMA``, ``DOMAIN_NAME``
    - The domain that the column is defined with (see :doc:`domains`),
      otherwise ``NULL``.

  * - ``UDT_CATALOG``, ``UDT_SCHEMA``, ``UDT_NAME``
    - The distinct type of the column (see :doc:`distinct-types`), otherwise
      ``NULL``.

  * - ``SCOPE_CATALOG``, ``SCOPE_SCHEMA``, ``SCOPE_NAME``, ``MAXIMUM_CARDINALITY``
    - Always ``NULL`` (reference types and arrays are not supported).

``CHECK_CONSTRAINTS``
---------------------

One row for each check constraint of each table (but not the tables of the
``INFORMATION_SCHEMA``). A ``NOT NULL`` column is the same as a
``CHECK (column IS NOT NULL)``, so it is a check constraint too. This is also
true for the columns of a ``PRIMARY KEY``, which are always ``NOT NULL``. The
rows are in this sequence:

#. schema and table name
#. the ``NOT NULL`` columns, in the order of the columns
#. the ``CHECK`` constraints, in the order that they are defined

After the tables, it also has the constraints of each domain, in the same
sequence and with the same names as ``DOMAIN_CONSTRAINTS``. Their condition uses
``VALUE``, such as ``"VALUE" > 0``.

.. code-block:: sql

  CREATE TABLE products (id INT PRIMARY KEY, price INT CHECK (price > 0));

  SELECT constraint_name, check_clause FROM information_schema.check_constraints;
  -- CONSTRAINT_NAME: PRODUCTS_NOT_NULL_1 CHECK_CLAUSE: ID IS NOT NULL
  -- CONSTRAINT_NAME: PRODUCTS_CHECK_1 CHECK_CLAUSE: PRICE > 0

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``CONSTRAINT_CATALOG``, ``CONSTRAINT_SCHEMA``
    - The catalog and schema of the table or domain.

  * - ``CONSTRAINT_NAME``
    - The name of the constraint. A constraint without a name gets a name from
      its table (see :ref:`create-table:Constraint Names`). For example,
      ``<table>_NOT_NULL_<n>`` for the ``NOT NULL`` of the nth column, or
      ``<table>_CHECK_<n>`` for a ``CHECK`` constraint.

  * - ``CHECK_CLAUSE``
    - The SQL of the condition, such as ``PRICE > 0``, or ``NULL`` if it is
      longer than 10485760 characters.

``TABLE_CONSTRAINTS``
---------------------

One row for each constraint of each table (but not the tables of the
``INFORMATION_SCHEMA``), in this sequence:

#. the ``PRIMARY KEY``
#. each ``UNIQUE``
#. each ``FOREIGN KEY``
#. the same check constraints as ``CHECK_CONSTRAINTS``, in the same order and
   with the same names

.. code-block:: sql

  CREATE TABLE products (id INT PRIMARY KEY, code INT UNIQUE, price INT CHECK (price > 0));

  SELECT constraint_name, constraint_type FROM information_schema.table_constraints;
  -- CONSTRAINT_NAME: PRODUCTS_PRIMARY_KEY CONSTRAINT_TYPE: PRIMARY KEY
  -- CONSTRAINT_NAME: PRODUCTS_UNIQUE_1 CONSTRAINT_TYPE: UNIQUE
  -- CONSTRAINT_NAME: PRODUCTS_NOT_NULL_1 CONSTRAINT_TYPE: CHECK
  -- CONSTRAINT_NAME: PRODUCTS_CHECK_1 CONSTRAINT_TYPE: CHECK

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``CONSTRAINT_CATALOG``, ``CONSTRAINT_SCHEMA``
    - The catalog and schema of the table.

  * - ``CONSTRAINT_NAME``
    - The name of the constraint, such as ``<table>_PRIMARY_KEY``,
      ``<table>_UNIQUE_<n>`` or ``<table>_FOREIGN_KEY_<n>`` for a constraint
      that was not given a name (see :ref:`create-table:Constraint Names`).

  * - ``TABLE_CATALOG``, ``TABLE_SCHEMA``, ``TABLE_NAME``
    - The table the constraint is on.

  * - ``CONSTRAINT_TYPE``
    - ``PRIMARY KEY``, ``UNIQUE``, ``FOREIGN KEY`` or ``CHECK``.

  * - ``IS_DEFERRABLE``, ``INITIALLY_DEFERRED``
    - ``YES`` or ``NO`` (see :ref:`create-table:Deferrable Constraints`).

  * - ``ENFORCED``
    - Always ``YES`` (``NOT ENFORCED`` is not supported).

``REFERENTIAL_CONSTRAINTS``
---------------------------

One row for each ``FOREIGN KEY`` (see :doc:`create-table`), in the same order
and with the same names as ``TABLE_CONSTRAINTS``.

.. code-block:: sql

  CREATE TABLE categories (id INT PRIMARY KEY);
  CREATE TABLE products (category_id INT REFERENCES categories);

  SELECT constraint_name, unique_constraint_name FROM information_schema.referential_constraints;
  -- CONSTRAINT_NAME: PRODUCTS_FOREIGN_KEY_1 UNIQUE_CONSTRAINT_NAME: CATEGORIES_PRIMARY_KEY

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``CONSTRAINT_CATALOG``, ``CONSTRAINT_SCHEMA``, ``CONSTRAINT_NAME``
    - The ``FOREIGN KEY``, which has the catalog and schema of its table.

  * - ``UNIQUE_CONSTRAINT_CATALOG``, ``UNIQUE_CONSTRAINT_SCHEMA``,
      ``UNIQUE_CONSTRAINT_NAME``
    - The ``PRIMARY KEY`` or ``UNIQUE`` of the referenced table that has the
      referenced columns, with its name in ``TABLE_CONSTRAINTS``.

  * - ``MATCH_OPTION``
    - ``FULL`` or ``PARTIAL`` (the ``MATCH``), or ``NONE`` for ``MATCH SIMPLE``.

  * - ``UPDATE_RULE``
    - ``CASCADE``, ``SET NULL``, ``SET DEFAULT`` or ``NO ACTION`` (the
      ``ON UPDATE``).

  * - ``DELETE_RULE``
    - ``CASCADE``, ``SET NULL``, ``SET DEFAULT`` or ``NO ACTION`` (the
      ``ON DELETE``).

``KEY_COLUMN_USAGE``
--------------------

One row for each column of each ``PRIMARY KEY``, ``UNIQUE`` and ``FOREIGN KEY``
(see :doc:`create-table`), in the same order and with the same names as
``TABLE_CONSTRAINTS``.

.. code-block:: sql

  CREATE TABLE categories (id INT PRIMARY KEY);
  CREATE TABLE products (id INT PRIMARY KEY, category_id INT REFERENCES categories);

  SELECT constraint_name, table_name, column_name, ordinal_position, position_in_unique_constraint
  FROM information_schema.key_column_usage;
  -- CONSTRAINT_NAME: CATEGORIES_PRIMARY_KEY TABLE_NAME: CATEGORIES COLUMN_NAME: ID ORDINAL_POSITION: 1 POSITION_IN_UNIQUE_CONSTRAINT: NULL
  -- CONSTRAINT_NAME: PRODUCTS_PRIMARY_KEY TABLE_NAME: PRODUCTS COLUMN_NAME: ID ORDINAL_POSITION: 1 POSITION_IN_UNIQUE_CONSTRAINT: NULL
  -- CONSTRAINT_NAME: PRODUCTS_FOREIGN_KEY_1 TABLE_NAME: PRODUCTS COLUMN_NAME: CATEGORY_ID ORDINAL_POSITION: 1 POSITION_IN_UNIQUE_CONSTRAINT: 1

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``CONSTRAINT_CATALOG``, ``CONSTRAINT_SCHEMA``, ``CONSTRAINT_NAME``
    - The key, which has the catalog and schema of its table.

  * - ``TABLE_CATALOG``, ``TABLE_SCHEMA``, ``TABLE_NAME``, ``COLUMN_NAME``
    - The column.

  * - ``ORDINAL_POSITION``
    - The position of the column in the key (from 1).

  * - ``POSITION_IN_UNIQUE_CONSTRAINT``
    - For a ``FOREIGN KEY``, the position of the referenced column in the
      ``PRIMARY KEY`` or ``UNIQUE`` that it references (see
      ``REFERENTIAL_CONSTRAINTS``). Otherwise, ``NULL``.

``CONSTRAINT_COLUMN_USAGE``
---------------------------

One row for each column that a constraint uses, in the same order and with the
same names as ``TABLE_CONSTRAINTS``:

- The columns of a ``PRIMARY KEY`` or ``UNIQUE``.
- The columns of the ``PRIMARY KEY`` or ``UNIQUE`` that a ``FOREIGN KEY``
  references (see ``REFERENTIAL_CONSTRAINTS``), which are in the referenced
  table. The columns of the ``FOREIGN KEY`` itself are in
  ``KEY_COLUMN_USAGE``.
- The column of a ``NOT NULL``.
- The columns that a ``CHECK`` uses in its condition, in the order of the
  columns of the table.

.. code-block:: sql

  CREATE TABLE categories (id INT PRIMARY KEY);
  CREATE TABLE products (category_id INT REFERENCES categories, price INT CHECK (price > 0));

  SELECT table_name, column_name, constraint_name
  FROM information_schema.constraint_column_usage;
  -- TABLE_NAME: CATEGORIES COLUMN_NAME: ID CONSTRAINT_NAME: CATEGORIES_PRIMARY_KEY
  -- TABLE_NAME: CATEGORIES COLUMN_NAME: ID CONSTRAINT_NAME: CATEGORIES_NOT_NULL_1
  -- TABLE_NAME: CATEGORIES COLUMN_NAME: ID CONSTRAINT_NAME: PRODUCTS_FOREIGN_KEY_1
  -- TABLE_NAME: PRODUCTS COLUMN_NAME: PRICE CONSTRAINT_NAME: PRODUCTS_CHECK_1

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``TABLE_CATALOG``, ``TABLE_SCHEMA``, ``TABLE_NAME``, ``COLUMN_NAME``
    - The column.

  * - ``CONSTRAINT_CATALOG``, ``CONSTRAINT_SCHEMA``, ``CONSTRAINT_NAME``
    - The constraint, which has the catalog and schema of its table.

``CONSTRAINT_TABLE_USAGE``
--------------------------

One row for each table that a constraint uses, in the same order and with the
same names as ``TABLE_CONSTRAINTS``. This is the table of a ``PRIMARY KEY`` or
``UNIQUE``, and the referenced table of a ``FOREIGN KEY``. A ``CHECK`` can use a
table only in a subquery, which vsql does not support. Thus, a ``CHECK`` is
never in this view.

.. code-block:: sql

  CREATE TABLE categories (id INT PRIMARY KEY);
  CREATE TABLE products (category_id INT REFERENCES categories);

  SELECT table_name, constraint_name FROM information_schema.constraint_table_usage;
  -- TABLE_NAME: CATEGORIES CONSTRAINT_NAME: CATEGORIES_PRIMARY_KEY
  -- TABLE_NAME: CATEGORIES CONSTRAINT_NAME: PRODUCTS_FOREIGN_KEY_1

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``TABLE_CATALOG``, ``TABLE_SCHEMA``, ``TABLE_NAME``
    - The table.

  * - ``CONSTRAINT_CATALOG``, ``CONSTRAINT_SCHEMA``, ``CONSTRAINT_NAME``
    - The constraint, which has the catalog and schema of its table.

``COLUMN_COLUMN_USAGE``
-----------------------

One row for each column that a generated column uses in its expression. The
rows are in the order of the table, the generated column, and then the column
that it uses (in the order of the columns of the table).

.. code-block:: sql

  CREATE TABLE products (price INT, tax INT, total INT GENERATED ALWAYS AS (price + tax));

  SELECT column_name, dependent_column FROM information_schema.column_column_usage;
  -- COLUMN_NAME: PRICE DEPENDENT_COLUMN: TOTAL
  -- COLUMN_NAME: TAX DEPENDENT_COLUMN: TOTAL

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``TABLE_CATALOG``, ``TABLE_SCHEMA``, ``TABLE_NAME``
    - The table.

  * - ``COLUMN_NAME``
    - The column that is used.

  * - ``DEPENDENT_COLUMN``
    - The generated column.

``COLUMN_DOMAIN_USAGE``
-----------------------

One row for each column that uses a domain (see :doc:`domains`). The rows are in
the order of the table, and then of its columns.

.. code-block:: sql

  CREATE DOMAIN positive AS INTEGER CHECK (VALUE > 0);
  CREATE TABLE products (id INT, price positive);

  SELECT domain_name, table_name, column_name
  FROM information_schema.column_domain_usage;
  -- DOMAIN_NAME: POSITIVE TABLE_NAME: PRODUCTS COLUMN_NAME: PRICE

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``DOMAIN_CATALOG``, ``DOMAIN_SCHEMA``, ``DOMAIN_NAME``
    - The domain.

  * - ``TABLE_CATALOG``, ``TABLE_SCHEMA``, ``TABLE_NAME``, ``COLUMN_NAME``
    - The column that uses the domain.

``SEQUENCES``
-------------

One row for each sequence (see :doc:`create-sequence`), ordered by schema and name.
The sequence of an identity column is in ``COLUMNS`` instead.

.. code-block:: sql

  CREATE SEQUENCE invoice_number START WITH 1000 INCREMENT BY 10;

  SELECT sequence_name, data_type, minimum_value, maximum_value, increment
  FROM information_schema.sequences;
  -- SEQUENCE_NAME: INVOICE_NUMBER DATA_TYPE: BIGINT MINIMUM_VALUE: 1 MAXIMUM_VALUE: 9223372036854775807 INCREMENT: 10

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``SEQUENCE_CATALOG``, ``SEQUENCE_SCHEMA``, ``SEQUENCE_NAME``
    - The fully qualified name of the sequence.

  * - ``DATA_TYPE``, ``NUMERIC_PRECISION``, ``NUMERIC_PRECISION_RADIX``,
      ``NUMERIC_SCALE``
    - The data type, the same as in ``COLUMNS``.

  * - ``MAXIMUM_VALUE``, ``MINIMUM_VALUE``, ``INCREMENT``
    - The ``MAXVALUE``, ``MINVALUE`` and ``INCREMENT BY``, as text. A sequence
      without a ``MAXVALUE`` or ``MINVALUE`` has the one that is used instead.

  * - ``CYCLE_OPTION``
    - ``YES`` for a ``CYCLE``, otherwise ``NO``.

``DOMAINS``
-----------

One row for each domain (see :doc:`domains`), ordered by schema and name.

.. code-block:: sql

  CREATE DOMAIN positive AS INTEGER DEFAULT 1 CHECK (VALUE > 0);

  SELECT domain_name, data_type, domain_default FROM information_schema.domains;
  -- DOMAIN_NAME: POSITIVE DATA_TYPE: INTEGER DOMAIN_DEFAULT: 1

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``DOMAIN_CATALOG``, ``DOMAIN_SCHEMA``, ``DOMAIN_NAME``
    - The fully qualified name of the domain.

  * - ``DATA_TYPE`` to ``COLLATION_NAME``
    - The data type, the same as in ``COLUMNS``.

  * - ``DOMAIN_DEFAULT``
    - The text of the ``DEFAULT``, otherwise ``NULL``.

``DOMAIN_CONSTRAINTS``
----------------------

One row for each constraint of each domain (see :doc:`domains`), in the order of
``DOMAINS``. The ``NOT NULL`` of a domain is before its ``CHECK`` constraints.
``CHECK_CONSTRAINTS`` has the condition of each one.

.. code-block:: sql

  CREATE DOMAIN positive AS INTEGER CHECK (VALUE > 0);

  SELECT constraint_name, domain_name FROM information_schema.domain_constraints;
  -- CONSTRAINT_NAME: POSITIVE_CHECK_1 DOMAIN_NAME: POSITIVE

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``CONSTRAINT_CATALOG``, ``CONSTRAINT_SCHEMA``, ``CONSTRAINT_NAME``
    - The constraint, which has the catalog and schema of its domain. A
      constraint without a name gets the name ``<domain>_NOT_NULL_<n>`` or
      ``<domain>_CHECK_<n>``, with the first number that no other constraint in
      the schema uses. vsql does not save this name, so it can be different after
      the schema changes.

  * - ``DOMAIN_CATALOG``, ``DOMAIN_SCHEMA``, ``DOMAIN_NAME``
    - The domain.

  * - ``IS_DEFERRABLE``, ``INITIALLY_DEFERRED``
    - ``YES`` or ``NO``, the same as in ``TABLE_CONSTRAINTS``.

``USER_DEFINED_TYPES``
----------------------

One row for each distinct type (see :doc:`distinct-types`), ordered by schema
and name. ``USER_DEFINED_TYPE_CATEGORY`` is ``DISTINCT``, and ``IS_INSTANTIABLE``
and ``IS_FINAL`` are ``YES``. The columns from ``DATA_TYPE`` describe the source
type of the distinct type, like the type of a column.

.. code-block:: sql

  CREATE TYPE euros AS NUMERIC(10, 2);

  SELECT user_defined_type_name, user_defined_type_category, data_type
  FROM information_schema.user_defined_types;
  -- USER_DEFINED_TYPE_NAME: EUROS USER_DEFINED_TYPE_CATEGORY: DISTINCT DATA_TYPE: NUMERIC

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``USER_DEFINED_TYPE_CATALOG``, ``USER_DEFINED_TYPE_SCHEMA``,
      ``USER_DEFINED_TYPE_NAME``
    - The fully qualified name of the type.

  * - ``USER_DEFINED_TYPE_CATEGORY``
    - ``DISTINCT``.

  * - ``IS_INSTANTIABLE``, ``IS_FINAL``
    - ``YES``.

  * - ``ORDERING_FORM``
    - ``FULL``, because two values have the order of the source type. It is
      ``EQUALS`` for a ``CLOB`` or a ``BLOB``.

  * - ``ORDERING_CATEGORY``
    - ``MAP``, because vsql compares the values as values of the source type.

  * - ``ORDERING_ROUTINE_CATALOG``, ``ORDERING_ROUTINE_SCHEMA``,
      ``ORDERING_ROUTINE_NAME``, ``REFERENCE_TYPE``
    - Always ``NULL``. The cast to the source type is not a routine, and there are
      no reference types.

  * - ``DATA_TYPE`` to ``INTERVAL_PRECISION``
    - The source type, the same as in ``COLUMNS``.

``ROUTINES``
------------

One row for each routine. First are the SQL functions (see
:doc:`create-function`), and then the SQL procedures (see
:doc:`create-procedure`), each ordered by schema and name. Then there are the
functions that are registered with ``create_function`` (see :ref:`language-v:Custom
Functions`), which are external functions of the ``VSQL`` schema, each
described by its ``CREATE FUNCTION``. A function that is built into vsql (such
as ``ABS`` or ``NOW``) is not a routine, so it is not in ``ROUTINES``.
``VSQL.FUNCTIONS`` has every function that can be called, with the same columns
(see :doc:`vsql-schema`).

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``SPECIFIC_CATALOG``, ``SPECIFIC_SCHEMA``, ``SPECIFIC_NAME``
    - The specific name of the routine, which is different for each overload
      of a function. It is the name of the function and the number of the
      overload, such as ``TWICE_2``.

  * - ``ROUTINE_CATALOG``, ``ROUTINE_SCHEMA``, ``ROUTINE_NAME``
    - The name of the routine. A function that is registered with
      ``create_function`` is in the ``VSQL`` schema.

  * - ``ROUTINE_TYPE``
    - ``FUNCTION`` or ``PROCEDURE``.

  * - ``DATA_TYPE`` to ``INTERVAL_PRECISION``
    - The data type of the result, the same as in ``COLUMNS``. A character
      string result can have any length, so its maximum length is the longest
      character string. They are ``NULL`` for a procedure, which has no result.

  * - ``TYPE_UDT_CATALOG``, ``TYPE_UDT_SCHEMA``, ``TYPE_UDT_NAME``
    - The distinct type of the result (see :doc:`distinct-types`), otherwise
      ``NULL``.

  * - ``DTD_IDENTIFIER``
    - Always ``0``, which identifies the result (a parameter is identified by
      its position, see ``PARAMETERS``).

  * - ``ROUTINE_BODY``, ``EXTERNAL_NAME``, ``EXTERNAL_LANGUAGE``,
      ``PARAMETER_STYLE``
    - ``EXTERNAL``, the ``EXTERNAL NAME`` of its ``CREATE FUNCTION`` (or its
      name), ``C`` and ``SQL``. For an SQL function or procedure,
      ``ROUTINE_BODY`` is ``SQL``, and the other columns are ``NULL``.

  * - ``ROUTINE_DEFINITION``
    - The ``RETURN`` of an SQL function, or the ``INSERT`` of a procedure.

  * - ``IS_DETERMINISTIC``
    - ``YES`` for a ``DETERMINISTIC`` function, or ``NO``.

  * - ``SQL_DATA_ACCESS``
    - ``CONTAINS SQL`` for an SQL function, ``MODIFIES SQL DATA`` for a procedure,
      and ``NO SQL`` for a function that is registered with ``create_function``.

  * - ``IS_NULL_CALL``
    - ``YES`` for ``RETURNS NULL ON NULL INPUT``, and ``NO`` for ``CALLED ON
      NULL INPUT`` (the default). It is ``NULL`` for a procedure.

  * - ``SCHEMA_LEVEL_ROUTINE``, ``MAX_DYNAMIC_RESULT_SETS``,
      ``IS_USER_DEFINED_CAST``, ``AS_LOCATOR``, ``IS_UDT_DEPENDENT``
    - ``YES``, ``0``, ``NO``, ``NO`` and ``NO``.

  * - ``SECURITY_TYPE``
    - ``INVOKER`` or ``DEFINER`` for an SQL function or procedure (``DEFINER`` is
      implicit without a rights clause), and ``IMPLEMENTATION DEFINED`` for a function
      that is registered from V. vsql does not have users yet, so a routine
      runs the same way for everyone.

  * - ``CREATED``, ``LAST_ALTERED``
    - The ``CURRENT_TIMESTAMP`` of the ``CREATE FUNCTION`` that created the
      function, and of the ``CREATE OR REPLACE FUNCTION`` that last changed
      it. They are the same until a ``CREATE OR REPLACE FUNCTION`` changes the
      function. They are ``NULL`` for a function that ``create_function``
      registers, for a function that an older version of vsql created, and for a
      procedure.

  * - The other columns
    - Always ``NULL``, except the ``SQL_PATH`` of an SQL function or procedure.
      There are no modules, methods, transforms, savepoint levels or result
      casts.

``PARAMETERS``
--------------

One row for each parameter of each routine in ``ROUTINES``, in the same order,
then by position. ``VSQL.FUNCTION_PARAMETERS`` has the parameters of every
function that can be called, with the same columns (see :doc:`vsql-schema`).

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``SPECIFIC_CATALOG``, ``SPECIFIC_SCHEMA``, ``SPECIFIC_NAME``
    - The specific name of the routine (see ``ROUTINES``).

  * - ``ORDINAL_POSITION``
    - The position of the parameter, from 1.

  * - ``PARAMETER_MODE``, ``IS_RESULT``, ``AS_LOCATOR``
    - Always ``IN``, ``NO`` and ``NO``.

  * - ``PARAMETER_NAME``
    - The name of the parameter in the ``CREATE FUNCTION`` or
      ``CREATE PROCEDURE``, or ``NULL`` if it does not have one.

  * - ``DATA_TYPE`` to ``INTERVAL_PRECISION``
    - The data type of the parameter, the same as in ``ROUTINES``.

  * - ``UDT_CATALOG``, ``UDT_SCHEMA``, ``UDT_NAME``
    - The distinct type of the parameter (see :doc:`distinct-types`), otherwise
      ``NULL``.

  * - ``DTD_IDENTIFIER``
    - The position of the parameter, as text.

  * - The other columns
    - Always ``NULL``. There are no transforms, reference types or arrays.

``CHARACTER_SETS``
------------------

One row for each character set: ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` and
``SQL_IDENTIFIER``, then the ones that ``CREATE CHARACTER SET`` created (see
:doc:`create-character-set`), ordered by schema and name. A created one has the
repertoire ``UCS``.

.. code-block:: sql

  SELECT character_set_name, character_repertoire, form_of_use, default_collate_name
  FROM information_schema.character_sets;
  -- CHARACTER_SET_NAME: UTF8 CHARACTER_REPERTOIRE: UCS FORM_OF_USE: UTF8 DEFAULT_COLLATE_NAME: UCS_BASIC
  -- CHARACTER_SET_NAME: SQL_CHARACTER CHARACTER_REPERTOIRE: SQL_CHARACTER FORM_OF_USE: UTF8 DEFAULT_COLLATE_NAME: UCS_BASIC
  -- CHARACTER_SET_NAME: SQL_TEXT CHARACTER_REPERTOIRE: UCS FORM_OF_USE: UTF8 DEFAULT_COLLATE_NAME: UCS_BASIC
  -- CHARACTER_SET_NAME: SQL_IDENTIFIER CHARACTER_REPERTOIRE: UCS FORM_OF_USE: UTF8 DEFAULT_COLLATE_NAME: UCS_BASIC

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``CHARACTER_SET_CATALOG``, ``CHARACTER_SET_SCHEMA``,
      ``CHARACTER_SET_NAME``
    - The catalog, ``INFORMATION_SCHEMA`` and the name (the same as the
      character set of a column in ``COLUMNS``).

  * - ``CHARACTER_REPERTOIRE``
    - ``UCS`` (Unicode), or ``SQL_CHARACTER`` for ``SQL_CHARACTER``.

  * - ``FORM_OF_USE``
    - ``UTF8``, the encoding.

  * - ``DEFAULT_COLLATE_CATALOG``, ``DEFAULT_COLLATE_SCHEMA``,
      ``DEFAULT_COLLATE_NAME``
    - The catalog, ``INFORMATION_SCHEMA`` and ``UCS_BASIC``. Strings are
      compared by their code points. Trailing spaces do not matter (the
      ``PAD SPACE`` characteristic), so ``'a' = 'a  '`` is ``TRUE``, even for
      ``VARCHAR``.

``COLLATIONS``
--------------

One row for each collation: the collations of ``INFORMATION_SCHEMA`` (see
:ref:`text:Collations`), then the collations made by
:doc:`create-collation`, by schema and name.

.. code-block:: sql

  SELECT collation_schema, collation_name, pad_attribute
  FROM information_schema.collations;
  -- COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC PAD_ATTRIBUTE: PAD SPACE
  -- COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC_NO_PAD PAD_ATTRIBUTE: NO PAD
  -- COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC_CI PAD_ATTRIBUTE: PAD SPACE

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``COLLATION_CATALOG``, ``COLLATION_SCHEMA``, ``COLLATION_NAME``
    - The catalog, schema and name of the collation.

  * - ``PAD_ATTRIBUTE``
    - ``PAD SPACE`` or ``NO PAD``.

``COLLATION_CHARACTER_SET_APPLICABILITY``
-----------------------------------------

One row for each collation, with the character set that it is for. This is
always ``UTF8``, the only character set.

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``COLLATION_CATALOG``, ``COLLATION_SCHEMA``, ``COLLATION_NAME``
    - The catalog, schema and name of the collation.

  * - ``CHARACTER_SET_CATALOG``, ``CHARACTER_SET_SCHEMA``,
      ``CHARACTER_SET_NAME``
    - The catalog, ``INFORMATION_SCHEMA`` and ``UTF8``.

``TRANSLATIONS``
----------------

One row for each translation (see :doc:`create-translation`). The translations
of the ``INFORMATION_SCHEMA`` (``LOWERCASE``, ``NFC`` and ``UPPERCASE``) come
first, then the ones that were created, ordered by schema and name.

The SQL flagger (see :doc:`sql-flagging`) flags the view with ``F695``
(Translation support). It flags the ``TRANSLATION_SOURCE_`` columns
(``TRANS_SRC_`` in ``TRANSLATIONS_S``) with ``F696``. (The name of ``F696`` in
the SQL standard is "Additional translation documentation".)

.. code-block:: sql

  SELECT translation_name, translation_source_name
  FROM information_schema.translations;
  -- TRANSLATION_NAME: LOWERCASE TRANSLATION_SOURCE_NAME: LOWERCASE
  -- TRANSLATION_NAME: NFC TRANSLATION_SOURCE_NAME: NFC
  -- TRANSLATION_NAME: UPPERCASE TRANSLATION_SOURCE_NAME: UPPERCASE

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``TRANSLATION_CATALOG``, ``TRANSLATION_SCHEMA``, ``TRANSLATION_NAME``
    - The name of the translation.

  * - ``SOURCE_CHARACTER_SET_CATALOG``, ``SOURCE_CHARACTER_SET_SCHEMA``,
      ``SOURCE_CHARACTER_SET_NAME``
    - The character set that it translates from (see ``CHARACTER_SETS``).

  * - ``TARGET_CHARACTER_SET_CATALOG``, ``TARGET_CHARACTER_SET_SCHEMA``,
      ``TARGET_CHARACTER_SET_NAME``
    - The character set that it translates to.

  * - ``TRANSLATION_SOURCE_CATALOG``, ``TRANSLATION_SOURCE_SCHEMA``,
      ``TRANSLATION_SOURCE_NAME``
    - The function of the translation. A function that is registered with
      ``create_function`` is in the ``VSQL`` schema, with its specific name
      (see ``ROUTINES``). If this connection did not register it, it has its
      name.
      A translation of the ``INFORMATION_SCHEMA`` is its own function, with
      the same name.

``INFORMATION_SCHEMA_CATALOG_NAME``
-----------------------------------

One row, with the name of the catalog (the database file, or the name it was
given, see :doc:`catalogs-and-schemas`).

.. code-block:: sql

  SELECT catalog_name FROM information_schema.information_schema_catalog_name;
  -- CATALOG_NAME: :memory:

The SQL standard makes it a base table, but in vsql it is a ``VIEW`` like the
others (in ``TABLES``).

``SQL_FEATURES``
----------------

One row for each feature and subfeature of the SQL standard, and whether vsql
supports it. The rows are the same as the :doc:`sql-compliance` pages (vsql
builds them from these pages). Each feature has one row, also when it is on the
page of more than one part. A feature is supported only when it is fully
supported (✅ on every page that it is on). The rows are in the order of
feature and subfeature.

.. code-block:: sql

  SELECT feature_id, sub_feature_id, sub_feature_name, is_supported
  FROM information_schema.sql_features
  WHERE feature_id = 'E011' AND sub_feature_id IN (' ', '01');
  -- FEATURE_ID: E011 SUB_FEATURE_ID:   SUB_FEATURE_NAME:   IS_SUPPORTED: YES
  -- FEATURE_ID: E011 SUB_FEATURE_ID: 01 SUB_FEATURE_NAME: INTEGER and SMALLINT data types (including all spellings) IS_SUPPORTED: YES

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``FEATURE_ID``, ``FEATURE_NAME``
    - The feature, such as ``E011`` and ``Numeric data types``.

  * - ``SUB_FEATURE_ID``, ``SUB_FEATURE_NAME``
    - The subfeature, such as ``01`` (for ``E011-01``). For a feature, they are
      a single space.

  * - ``IS_SUPPORTED``
    - ``YES`` or ``NO``.

  * - ``IS_VERIFIED_BY``, ``COMMENTS``
    - Always ``NULL``.

``SQL_IMPLEMENTATION_INFO``
---------------------------

One row for each piece of information about vsql itself. It is the same
information that ``SQLGetInfo`` of the C API returns (see
:doc:`sql-compliance-9075-3`).

.. code-block:: sql

  SELECT implementation_info_name, integer_value, character_value
  FROM information_schema.sql_implementation_info
  WHERE implementation_info_id IN ('17', '28');
  -- IMPLEMENTATION_INFO_NAME: DBMS NAME INTEGER_VALUE: NULL CHARACTER_VALUE: vsql
  -- IMPLEMENTATION_INFO_NAME: IDENTIFIER CASE INTEGER_VALUE: 1 CHARACTER_VALUE: NULL

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``IMPLEMENTATION_INFO_ID``, ``IMPLEMENTATION_INFO_NAME``
    - The code (as text) and name of the item. These are from the SQL
      standard (such as ``17`` for ``DBMS NAME``), or the items of vsql
      below.

  * - ``INTEGER_VALUE``, ``CHARACTER_VALUE``
    - The value, which is in one of them (the other one is ``NULL``, or both
      are when there is no value). The ``DBMS VERSION`` is the number of the
      release, such as ``01.02.0003`` for ``v1.2.3``, or ``00.00.0000`` when
      vsql was not built for a release. The ``DATA SOURCE NAME`` and ``SERVER
      NAME`` are the path of the database file (or ``:memory:``).

  * - ``COMMENTS``
    - What the value means.

vsql also has its own items, with IDs from ``11000`` (the standard leaves 11000
to 14999 for them). The ``BUILD`` items are set when vsql is compiled, and the
others are read when they are used. Each one is a single value, so it never has
to be split apart:

.. list-table::
  :header-rows: 1

  * - ID
    - Name
    - Value

  * - ``11000``
    - ``BUILD VERSION``
    - The release, such as ``v1.2.3``, or ``NULL`` when vsql was not built for a
      release.

  * - ``11001``
    - ``BUILD COMMIT``
    - The git commit of the release, or ``NULL`` when vsql was not built for a
      release.

  * - ``11002``
    - ``BUILD DATE``
    - The date (in UTC) that vsql was compiled, such as ``2026-11-12``.

  * - ``11003``
    - ``BUILD V VERSION``
    - The version of V that compiled vsql, such as ``0.5.2``.

  * - ``11004``
    - ``BUILD V COMMIT``
    - The commit of V that compiled vsql, such as ``5634a1f``.

  * - ``11005``
    - ``BUILD C COMPILER``
    - The C compiler that compiled vsql, such as ``clang``.

  * - ``11006``
    - ``OPERATING SYSTEM``
    - The operating system that vsql runs on, such as ``macos``.

  * - ``11007``
    - ``MACHINE``
    - The hardware that vsql runs on, such as ``arm64``.

  * - ``11008``
    - ``FILE READ VERSION``
    - (``INTEGER_VALUE``) The oldest file format that can read the database
      file, or ``NULL`` for ``:memory:``. See :doc:`file-format`.

  * - ``11009``
    - ``FILE WRITE VERSION``
    - (``INTEGER_VALUE``) The oldest file format that can change the database
      file, or ``NULL`` for ``:memory:``.

``SQLGetInfo`` of the C API returns them too, with the ``SQL_VSQL_`` constants
(such as ``SQL_VSQL_BUILD_DATE``).

A function with the same name also returns each ``BUILD`` item, such as
``BUILD_VERSION()`` (see :doc:`functions-build`).

``SQL_SIZING``
--------------

One row for each limit, such as the longest name or the most columns in a
table. ``SQLGetInfo`` returns the same limits.

.. code-block:: sql

  SELECT sizing_name, supported_value
  FROM information_schema.sql_sizing
  WHERE sizing_id IN (30, 101);
  -- SIZING_NAME: MAXIMUM COLUMN NAME LENGTH SUPPORTED_VALUE: 128
  -- SIZING_NAME: MAXIMUM COLUMNS IN TABLE SUPPORTED_VALUE: 1600

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``SIZING_ID``, ``SIZING_NAME``
    - The code and name of the limit, which are the ones from the SQL standard.

  * - ``SUPPORTED_VALUE``
    - The limit, ``0`` if there is not one, or ``NULL`` if vsql does not support
      anything that it applies to (such as ``MAXIMUM CURRENT ROLE LENGTH``).

  * - ``COMMENTS``
    - What the limit is.

``SQL_PACKAGES``
----------------

One row for each package of SQL:2003, which is a group of optional features.
SQL:2023 does not have packages any more, but the view is still in Part 11. A
package is only supported when Core SQL (the mandatory features) and all of its
features are, so none of them are yet.

.. code-block:: sql

  SELECT id, name, is_supported FROM information_schema.sql_packages
  WHERE id = 'PKG010';
  -- ID: PKG010 NAME: OLAP IS_SUPPORTED: NO

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``ID``, ``NAME``
    - The package, such as ``PKG010`` and ``OLAP``.

  * - ``IS_SUPPORTED``
    - ``YES`` or ``NO``.

  * - ``IS_VERIFIED_BY``
    - Always ``NULL``.

  * - ``COMMENTS``
    - How many of the features of the package are supported, such as ``0 of
      the 4 features are supported.``

``SQL_PARTS``
-------------

One row for each part of the SQL standard, and whether vsql supports it. A part
is only supported when all of its mandatory features are. The parts that have a
:doc:`sql-compliance` page have the number of mandatory features from that page.

.. code-block:: sql

  SELECT part, name, is_supported FROM information_schema.sql_parts
  WHERE part = '2';
  -- PART: 2 NAME: Foundation (SQL/Foundation) IS_SUPPORTED: NO

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``PART``, ``NAME``
    - The number and name of the part, such as ``2`` and
      ``Foundation (SQL/Foundation)``.

  * - ``IS_SUPPORTED``
    - ``YES`` or ``NO``.

  * - ``IS_VERIFIED_BY``
    - Always ``NULL``.

  * - ``COMMENTS``
    - How many of the mandatory features are supported, such as ``0 of the 1
      mandatory features are supported.``, or ``NULL`` for a part without a
      page.

``SQL_SIZING_PROFILES``
-----------------------

One row for each limit that a profile of the SQL standard requires. It is always
empty, because no profiles are defined.

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``SIZING_ID``, ``SIZING_NAME``
    - The limit, as in ``SQL_SIZING``.

  * - ``PROFILE_ID``, ``PROFILE_NAME``
    - The profile.

  * - ``REQUIRED_VALUE``
    - The limit that the profile requires.

  * - ``COMMENTS``
    - What the limit is.

Short Name Views
----------------

Some of the tables also have a short name view. It has the same rows and
columns, but with names that have a maximum of 18 characters. Thus, you can use
them without Feature F391 ("Long identifiers"):

.. list-table::
  :header-rows: 1

  * - Table
    - Short name view
    - Renamed columns

  * - ``CHARACTER_SETS``
    - ``CHARACTER_SETS_S``
    - ``CHAR_SET_CATALOG``, ``CHAR_SET_SCHEMA``, ``CHAR_REPERTOIRE``,
      ``DEF_COLLATE_CAT``, ``DEF_COLLATE_SCHEMA`` and ``DEF_COLLATE_NAME``.

  * - ``COLLATION_CHARACTER_SET_APPLICABILITY``
    - ``COLLATION_APPLIC_S``
    - ``CHAR_SET_CATALOG`` and ``CHAR_SET_SCHEMA``.

  * - ``COLLATIONS``
    - ``COLLATIONS_S``
    - None.

  * - ``COLUMN_COLUMN_USAGE``
    - ``COL_COL_USAGE``
    - None.

  * - ``COLUMN_DOMAIN_USAGE``
    - ``COL_DOMAIN_USAGE``
    - None.

  * - ``COLUMNS``
    - ``COLUMNS_S``
    - ``CHAR_MAX_LENGTH``, ``CHAR_OCTET_LENGTH``, ``NUMERIC_PREC_RADIX``,
      ``CHAR_SET_CATALOG``, ``CHAR_SET_SCHEMA``, ``MAX_CARDINALITY``,
      ``IS_SELF_REF``, ``ID_GENERATION``, ``ID_START``, ``ID_INCREMENT``,
      ``ID_MAXIMUM``, ``ID_MINIMUM``, ``ID_CYCLE`` and ``GENERATION_EXPR``.

  * - ``CONSTRAINT_COLUMN_USAGE``
    - ``CONSTR_COL_USAGE``
    - None.

  * - ``CONSTRAINT_TABLE_USAGE``
    - ``CONSTR_TABLE_USAGE``
    - None.

  * - ``DOMAINS``
    - ``DOMAINS_S``
    - ``CHAR_MAX_LENGTH``, ``CHAR_OCTET_LENGTH``, ``NUMERIC_PREC_RADIX``,
      ``CHAR_SET_CATALOG`` and ``CHAR_SET_SCHEMA``.

  * - ``INFORMATION_SCHEMA_CATALOG_NAME``
    - ``CATALOG_NAME``
    - None.

  * - ``KEY_COLUMN_USAGE``
    - ``KEY_COLUMN_USAGE_S``
    - ``POSITION_IN_UC``.

  * - ``PARAMETERS``
    - ``PARAMETERS_S``
    - ``FROM_SQL_SPEC_CAT``, ``FROM_SQL_SPEC_SCH``, ``FROM_SQL_SPEC_NAME``,
      ``TO_SQL_SPEC_CAT``, ``TO_SQL_SPEC_SCHEMA``, ``TO_SQL_SPEC_NAME``,
      ``CHAR_MAX_LENGTH``, ``CHAR_OCTET_LENGTH``, ``CHAR_SET_CATALOG``,
      ``CHAR_SET_SCHEMA``, ``NUMERIC_PREC_RADIX`` and ``MAX_CARDINALITY``.

  * - ``REFERENTIAL_CONSTRAINTS``
    - ``REF_CONSTRAINTS``
    - ``UNIQUE_CONSTR_CAT``, ``UNIQUE_CONSTR_SCH`` and ``UNIQUE_CONSTR_NAME``.

  * - ``ROUTINES``
    - ``ROUTINES_S``
    - ``CHAR_MAX_LENGTH``, ``CHAR_OCTET_LENGTH``, ``CHAR_SET_CATALOG``,
      ``CHAR_SET_SCHEMA``, ``NUMERIC_PREC_RADIX``, ``MAX_CARDINALITY``,
      ``SCH_LEVEL_ROUTINE``, ``MAX_DYN_RESLT_SETS``, ``IS_USER_DEFND_CAST``,
      ``IS_IMP_INVOCABLE``, ``TO_SQL_SPEC_CAT``, ``TO_SQL_SPEC_SCHEMA``,
      ``TO_SQL_SPEC_NAME`` and ``NEW_SAVEPOINT_LVL``. Each column that starts
      with ``RESULT_CAST_`` starts with ``RC_`` instead (such as
      ``RC_FROM_DATA_TYPE``).

  * - ``SCHEMATA``
    - ``SCHEMATA_S``
    - ``DEF_CHAR_SET_CAT``, ``DEF_CHAR_SET_SCH`` and ``DEF_CHAR_SET_NAME``.

  * - ``SEQUENCES``
    - ``SEQUENCES_S``
    - ``NUMERIC_PREC_RADIX``.

  * - ``SQL_IMPLEMENTATION_INFO``
    - ``SQL_IMPL_INFO``
    - ``IMPL_INFO_ID`` and ``IMPL_INFO_NAME``.

  * - ``SQL_SIZING_PROFILES``
    - ``SQL_SIZING_PROFS``
    - None.

  * - ``TABLES``
    - ``TABLES_S``
    - ``SELF_REF_COL_NAME``, ``REF_GENERATION``, ``UDT_CATALOG``,
      ``UDT_SCHEMA`` and ``UDT_NAME``.

  * - ``TRANSLATIONS``
    - ``TRANSLATIONS_S``
    - ``TRANS_CATALOG``, ``SRC_CHAR_SET_CAT``, ``SRC_CHAR_SET_SCH``,
      ``SRC_CHAR_SET_NAME``, ``TGT_CHAR_SET_CAT``, ``TGT_CHAR_SET_SCH``,
      ``TGT_CHAR_SET_NAME``, ``TRANS_SRC_CATALOG``, ``TRANS_SRC_SCHEMA`` and
      ``TRANS_SRC_NAME``.

.. code-block:: sql

  SELECT table_name, ref_generation FROM information_schema.tables_s
  WHERE table_schema = 'PUBLIC';
  -- TABLE_NAME: PRODUCTS REF_GENERATION: NULL

The columns are in the same order as the table, so a renamed column replaces
the column with the longer name. Like the other tables of the
``INFORMATION_SCHEMA``, ``TABLES`` (as a ``VIEW``) and ``COLUMNS`` describe
them.

The types of the columns of these tables are the domains of the
``INFORMATION_SCHEMA`` in the standard:

.. list-table::
  :header-rows: 1

  * - Value
    - Type

  * - A name
    - ``CHARACTER VARYING(128)``

  * - Other text
    - ``CHARACTER VARYING(10485760)``

  * - A number
    - ``INTEGER``

  * - ``YES`` or ``NO``
    - ``CHARACTER VARYING(3)``

  * - A time
    - ``TIMESTAMP(2) WITH TIME ZONE``
