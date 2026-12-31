V0XX: Statements That Are not in the Standard
=============================================

.. contents::
   :local:
   :depth: 1

A statement that is not in the standard, such as ``EXPLAIN``. See
:doc:`sql-flagging` for how the language is flagged.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V001``
     - ``EXPLAIN``.

   * - ``V001-01``
     - ``EXPLAIN`` before a query, such as ``SELECT`` or ``VALUES`` (see
       :doc:`explain`).

   * - ``V001-02``
     - ``EXPLAIN`` before a searched ``DELETE`` (see :doc:`explain`).

   * - ``V001-03``
     - ``EXPLAIN`` before a searched ``UPDATE`` (see :doc:`explain`).

   * - ``V001-04``
     - ``EXPLAIN`` before a ``MERGE`` (see :doc:`explain`).

   * - ``V002``
     - ``CREATE INDEX``.

   * - ``V002-01``
     - ``CREATE INDEX`` (see :doc:`create-index`).

   * - ``V002-02``
     - ``CREATE UNIQUE INDEX`` (see :doc:`create-index`).

   * - ``V002-03``
     - ``CREATE INDEX IF NOT EXISTS`` (see :doc:`create-index`).

   * - ``V003``
     - ``DROP INDEX``.

   * - ``V003-01``
     - ``DROP INDEX`` (see :doc:`drop-index`).

   * - ``V003-02``
     - ``DROP INDEX IF EXISTS`` (see :doc:`drop-index`).

   * - ``V004``
     - ``VACUUM``.

   * - ``V004-01``
     - ``VACUUM`` (see :doc:`vacuum`).

   * - ``V005``
     - ``CREATE VIRTUAL TABLE``.

   * - ``V005-01``
     - ``CREATE VIRTUAL TABLE`` (see :ref:`language-v:Registering a Virtual Table`).

   * - ``V006``
     - ``SHOW STORAGE``.

   * - ``V006-01``
     - ``SHOW STORAGE`` of ``TABLES``, also without ``FOR`` or with ``ALL``
       (see :doc:`show-storage`).

   * - ``V006-02``
     - ``SHOW STORAGE`` of ``INDEXES``, also without ``FOR`` or with ``ALL``
       (see :doc:`show-storage`).

   * - ``V006-03``
     - ``SHOW STORAGE`` of ``LARGE OBJECTS``, also without ``FOR`` or with
       ``ALL`` (see :doc:`show-storage`).

   * - ``V006-04``
     - ``SHOW STORAGE FOR CATALOG`` (see :doc:`show-storage`).

   * - ``V006-05``
     - ``SHOW STORAGE`` with ``LIKE`` (see :doc:`show-storage`).

   * - ``V006-06``
     - ``SHOW STORAGE`` with ``IN`` (see :doc:`show-storage`).

   * - ``V006-07``
     - ``SHOW STORAGE`` with ``ORDER BY`` (see :doc:`show-storage`).

   * - ``V007``
     - ``SHOW FUNCTIONS``.

   * - ``V007-01``
     - ``SHOW FUNCTIONS`` (see :doc:`show-functions`).

   * - ``V007-02``
     - ``SHOW FUNCTIONS`` with ``LIKE`` (see :doc:`show-functions`).

   * - ``V008``
     - ``SHOW SCHEMAS``.

   * - ``V008-01``
     - ``SHOW SCHEMAS`` (see :doc:`show-schemas`).

   * - ``V008-02``
     - ``SHOW SCHEMAS`` with ``LIKE`` (see :doc:`show-schemas`).

   * - ``V009``
     - ``SHOW SEQUENCES``.

   * - ``V009-01``
     - ``SHOW SEQUENCES`` (see :doc:`show-sequences`).

   * - ``V009-02``
     - ``SHOW SEQUENCES`` with ``LIKE`` (see :doc:`show-sequences`).

   * - ``V009-03``
     - ``SHOW SEQUENCES`` with ``IN`` (see :doc:`show-sequences`).

   * - ``V010``
     - ``SHOW TABLES``.

   * - ``V010-01``
     - ``SHOW TABLES`` (see :doc:`show-tables`).

   * - ``V010-02``
     - ``SHOW TABLES`` with ``LIKE`` (see :doc:`show-tables`).

   * - ``V010-03``
     - ``SHOW TABLES`` with ``IN`` (see :doc:`show-tables`).

   * - ``V011``
     - ``SHOW VIEWS``.

   * - ``V011-01``
     - ``SHOW VIEWS`` (see :doc:`show-views`).

   * - ``V011-02``
     - ``SHOW VIEWS`` with ``LIKE`` (see :doc:`show-views`).

   * - ``V011-03``
     - ``SHOW VIEWS`` with ``IN`` (see :doc:`show-views`).

   * - ``V012``
     - ``SHOW CREATE SEQUENCE``.

   * - ``V012-01``
     - ``SHOW CREATE SEQUENCE`` (see :ref:`show-create:SHOW CREATE SEQUENCE`).

   * - ``V013``
     - ``SHOW CREATE TABLE``.

   * - ``V013-01``
     - ``SHOW CREATE TABLE`` (see :ref:`show-create:SHOW CREATE TABLE`).

   * - ``V013-02``
     - ``SHOW CREATE TABLE`` with ``ONLY`` (see
       :ref:`show-create:ONLY and WITHOUT`).

   * - ``V013-03``
     - ``SHOW CREATE TABLE`` with ``WITHOUT`` (see
       :ref:`show-create:ONLY and WITHOUT`).

   * - ``V014``
     - ``SHOW CREATE VIEW``.

   * - ``V014-01``
     - ``SHOW CREATE VIEW`` (see :ref:`show-create:SHOW CREATE VIEW`).

   * - ``V015``
     - ``SHOW EXPLAIN``.

   * - ``V015-01``
     - ``SHOW EXPLAIN`` (see :doc:`show-explain`).

   * - ``V016``
     - ``SHOW OPTIMIZATIONS``.

   * - ``V016-01``
     - ``SHOW OPTIMIZATIONS`` (see :doc:`show-optimizations`).

   * - ``V017``
     - ``SET OPTIMIZATIONS``.

   * - ``V017-01``
     - ``SET OPTIMIZATIONS`` (see :doc:`set-optimizations`).

   * - ``V018``
     - ``SET COSTS``.

   * - ``V018-01``
     - ``SET COSTS`` (see :doc:`set-costs`).

   * - ``V019``
     - ``SHOW COSTS``.

   * - ``V019-01``
     - ``SHOW COSTS`` (see :doc:`show-costs`).

   * - ``V020``
     - ``COMMENT``.

   * - ``V020-01``
     - ``COMMENT ON TABLE`` (see :doc:`comment`).

   * - ``V020-02``
     - ``COMMENT ON COLUMN`` (see :doc:`comment`).

   * - ``V020-03``
     - ``COMMENT ON VIEW`` (see :doc:`comment`).

   * - ``V020-04``
     - ``COMMENT ON INDEX`` (see :doc:`comment`).

   * - ``V020-05``
     - ``COMMENT ON SCHEMA`` (see :doc:`comment`).

   * - ``V020-06``
     - ``COMMENT ON SEQUENCE`` (see :doc:`comment`).

   * - ``V020-07``
     - ``COMMENT ON FUNCTION`` (see :doc:`comment`).

   * - ``V020-08``
     - ``COMMENT ON CHARACTER SET`` (see :doc:`comment`).

   * - ``V020-09``
     - ``COMMENT ON COLLATION`` (see :doc:`comment`).

   * - ``V020-10``
     - ``COMMENT ON TRANSLATION`` (see :doc:`comment`).

   * - ``V021``
     - ``SHOW EXTENSIONS``.

   * - ``V021-01``
     - ``SHOW EXTENSIONS`` (see :doc:`show-extensions`).

   * - ``V022``
     - ``SET EXTENSIONS``.

   * - ``V022-01``
     - ``SET EXTENSIONS`` (see :doc:`set-extensions`).

V001: EXPLAIN
-------------

``EXPLAIN`` before a statement returns the plan of the statement (see
:doc:`explain`). Only the first word of the statement is checked. ``EXPLAIN``
before any other statement is an error when it is executed, so it is not
flagged. The ``EXPLAIN`` table function is not flagged with V001, and
``VSQL.LAST_EXPLAIN`` is flagged with V603 (see :doc:`sql-flagging-v6xx`).

**Conformance Rules**

1. Without Feature V001-01, "``EXPLAIN`` before a query, such as ``SELECT`` or
   ``VALUES``", conforming SQL language shall not contain ``EXPLAIN`` followed
   by a ``<query expression>``.

   .. code-block:: sql

      EXPLAIN SELECT * FROM products WHERE price > 10;

2. Without Feature V001-02, "``EXPLAIN`` before a searched ``DELETE``",
   conforming SQL language shall not contain ``EXPLAIN`` followed by a
   ``<delete statement: searched>``.

   .. code-block:: sql

      EXPLAIN DELETE FROM products WHERE price > 10;

3. Without Feature V001-03, "``EXPLAIN`` before a searched ``UPDATE``",
   conforming SQL language shall not contain ``EXPLAIN`` followed by an
   ``<update statement: searched>``.

   .. code-block:: sql

      EXPLAIN UPDATE products SET price = price * 2 WHERE price > 10;

4. Without Feature V001-04, "``EXPLAIN`` before a ``MERGE``", conforming SQL
   language shall not contain ``EXPLAIN`` followed by a ``<merge statement>``.

   .. code-block:: sql

      EXPLAIN MERGE INTO products USING new_products ON products.id = new_products.id
      WHEN MATCHED THEN UPDATE SET price = new_products.price;

V002: CREATE INDEX
------------------

The standard does not have indexes. Each ``CREATE INDEX`` is flagged with
V002-01, and also with the ID of each option that it has.

**Conformance Rules**

1. Without Feature V002-01, "``CREATE INDEX``", conforming SQL language shall
   not contain a ``CREATE INDEX`` statement.

   .. code-block:: sql

      CREATE INDEX products_price ON products (price DESC);

   A ``CREATE UNIQUE INDEX`` and a ``CREATE INDEX IF NOT EXISTS`` are also
   flagged with V002-01.

2. Without Feature V002-02, "``CREATE UNIQUE INDEX``", conforming SQL language
   shall not contain a ``CREATE INDEX`` statement that contains ``UNIQUE``.

   .. code-block:: sql

      CREATE UNIQUE INDEX products_name ON products (name);

   A ``UNIQUE`` constraint of the table (such as ``UNIQUE (name)`` in
   ``CREATE TABLE``) is in standard SQL.

3. Without Feature V002-03, "``CREATE INDEX IF NOT EXISTS``", conforming SQL
   language shall not contain a ``CREATE INDEX`` statement that contains
   ``IF NOT EXISTS``.

   .. code-block:: sql

      CREATE INDEX IF NOT EXISTS products_price ON products (price);

V003: DROP INDEX
----------------

The standard does not have indexes. Each ``DROP INDEX`` is flagged with
V003-01, and also with V003-02 if it has ``IF EXISTS``.

**Conformance Rules**

1. Without Feature V003-01, "``DROP INDEX``", conforming SQL language shall not
   contain a ``DROP INDEX`` statement.

   .. code-block:: sql

      DROP INDEX products_price;

   A ``DROP INDEX IF EXISTS`` is also flagged with V003-01.

2. Without Feature V003-02, "``DROP INDEX IF EXISTS``", conforming SQL language
   shall not contain a ``DROP INDEX`` statement that contains ``IF EXISTS``.

   .. code-block:: sql

      DROP INDEX IF EXISTS products_price;

V004: VACUUM
------------

``VACUUM`` makes the file smaller, and ``VACUUM ANALYZE`` shows how much
smaller it can be (see :doc:`vacuum`). Their results are in two views of the
``VSQL`` schema, which are flagged with V602 (see :doc:`sql-flagging-v6xx`).

**Conformance Rules**

1. Without Feature V004-01, "``VACUUM``", conforming SQL language shall not
   contain a ``VACUUM`` or ``VACUUM ANALYZE`` statement.

   .. code-block:: sql

      VACUUM ON TABLE products;

   ``VACUUM ANALYZE`` is also flagged with V004-01.

V005: CREATE VIRTUAL TABLE
--------------------------

``CREATE VIRTUAL TABLE`` gives the columns of a virtual table to
``create_virtual_table`` (see :ref:`language-v:Registering a Virtual Table`).
If you execute it, it is an error, but vsql still flags it.

**Conformance Rules**

1. Without Feature V005-01, "``CREATE VIRTUAL TABLE``", conforming SQL language
   shall not contain a ``CREATE VIRTUAL TABLE``.

   .. code-block:: sql

      CREATE VIRTUAL TABLE produce (name VARCHAR(50), price NUMERIC(5, 2));

   A query that reads a virtual table is not flagged with V005-01.

V006: SHOW STORAGE
------------------

``SHOW STORAGE`` returns the size of each table, index and the large objects of
a table, or of the whole file (see :doc:`show-storage`). ``FOR`` is a list
of the kinds of objects. ``FOR``, ``LIKE``, ``IN`` and ``ORDER BY`` can be in
any order. vsql flags each kind that it returns on its own. Thus, ``ALL`` (or
no ``FOR``) is flagged with V006-01, V006-02 and V006-03.

**Conformance Rules**

1. Without Feature V006-01, "``SHOW STORAGE`` of ``TABLES``, also without
   ``FOR`` or with ``ALL``", conforming SQL language shall not contain a
   ``SHOW STORAGE`` statement of ``TABLES``. This is a ``SHOW STORAGE`` without
   ``FOR``, or whose ``FOR`` contains ``ALL`` or ``TABLES``.

   .. code-block:: sql

      SHOW STORAGE FOR TABLES;

2. Without Feature V006-02, "``SHOW STORAGE`` of ``INDEXES``, also without
   ``FOR`` or with ``ALL``", conforming SQL language shall not contain a
   ``SHOW STORAGE`` statement of ``INDEXES``. This is a ``SHOW STORAGE``
   without ``FOR``, or whose ``FOR`` contains ``ALL`` or ``INDEXES``.

   .. code-block:: sql

      SHOW STORAGE FOR INDEXES;

3. Without Feature V006-03, "``SHOW STORAGE`` of ``LARGE OBJECTS``, also
   without ``FOR`` or with ``ALL``", conforming SQL language shall not contain a
   ``SHOW STORAGE`` statement of ``LARGE OBJECTS``. This is a ``SHOW STORAGE``
   without ``FOR``, or whose ``FOR`` contains ``ALL`` or ``LARGE OBJECTS``.

   .. code-block:: sql

      SHOW STORAGE FOR TABLES, LARGE OBJECTS;

   This example is also flagged with V006-01.

4. Without Feature V006-04, "``SHOW STORAGE FOR CATALOG``", conforming SQL
   language shall not contain a ``SHOW STORAGE`` statement whose ``FOR``
   contains ``CATALOG``.

   .. code-block:: sql

      SHOW STORAGE FOR CATALOG;

   ``FOR CATALOG`` cannot have other kinds, ``LIKE`` or ``IN``.

5. Without Feature V006-05, "``SHOW STORAGE`` with ``LIKE``", conforming SQL
   language shall not contain a ``SHOW STORAGE`` statement that contains
   ``LIKE`` and a ``<character string literal>``.

   .. code-block:: sql

      SHOW STORAGE LIKE 'album%';

   This example is also flagged with V006-01, V006-02 and V006-03.

6. Without Feature V006-06, "``SHOW STORAGE`` with ``IN``", conforming SQL
   language shall not contain a ``SHOW STORAGE`` statement that contains ``IN``
   and a ``<schema name>`` or ``CURRENT_SCHEMA``.

   .. code-block:: sql

      SHOW STORAGE FOR INDEXES IN music;

   This example is also flagged with V006-02.

7. Without Feature V006-07, "``SHOW STORAGE`` with ``ORDER BY``", conforming
   SQL language shall not contain a ``SHOW STORAGE`` statement with
   ``ORDER BY``. The ``ORDER BY`` has a list of the names of the columns of
   the result.

   .. code-block:: sql

      SHOW STORAGE FOR TABLES ORDER BY total_size DESC;

   This example is also flagged with V006-01.

V007: SHOW FUNCTIONS
--------------------

``SHOW FUNCTIONS`` returns the prototype of each function (see
:doc:`show-functions`). It is flagged only with V007, and not with the
features of the query that it executes.

**Conformance Rules**

1. Without Feature V007-01, "``SHOW FUNCTIONS``", conforming SQL language shall
   not contain a ``SHOW FUNCTIONS`` statement.

   .. code-block:: sql

      SHOW FUNCTIONS;

2. Without Feature V007-02, "``SHOW FUNCTIONS`` with ``LIKE``", conforming SQL
   language shall not contain a ``SHOW FUNCTIONS`` statement that contains
   ``LIKE`` and a ``<character string literal>``.

   .. code-block:: sql

      SHOW FUNCTIONS LIKE 'char%length';

V008: SHOW SCHEMAS
------------------

``SHOW SCHEMAS`` returns the name of each schema of the current catalog (see
:doc:`show-schemas`). It is flagged only with V008, and not with the
features of the query that it executes.

**Conformance Rules**

1. Without Feature V008-01, "``SHOW SCHEMAS``", conforming SQL language shall
   not contain a ``SHOW SCHEMAS`` statement.

   .. code-block:: sql

      SHOW SCHEMAS;

   A query of ``INFORMATION_SCHEMA.SCHEMATA`` returns the same names in
   standard SQL.

2. Without Feature V008-02, "``SHOW SCHEMAS`` with ``LIKE``", conforming SQL
   language shall not contain a ``SHOW SCHEMAS`` statement that contains
   ``LIKE`` and a ``<character string literal>``.

   .. code-block:: sql

      SHOW SCHEMAS LIKE 'p%';

V009: SHOW SEQUENCES
--------------------

``SHOW SEQUENCES`` returns the name of each sequence of a schema (see
:doc:`show-sequences`). ``LIKE`` and ``IN`` can be in any order. It is
flagged only with V009, and not with the features of the query that it
executes.

**Conformance Rules**

1. Without Feature V009-01, "``SHOW SEQUENCES``", conforming SQL language shall
   not contain a ``SHOW SEQUENCES`` statement.

   .. code-block:: sql

      SHOW SEQUENCES;

   A query of ``INFORMATION_SCHEMA.SEQUENCES`` returns the same names in
   standard SQL.

2. Without Feature V009-02, "``SHOW SEQUENCES`` with ``LIKE``", conforming SQL
   language shall not contain a ``SHOW SEQUENCES`` statement that contains
   ``LIKE`` and a ``<character string literal>``.

   .. code-block:: sql

      SHOW SEQUENCES LIKE 'order%';

3. Without Feature V009-03, "``SHOW SEQUENCES`` with ``IN``", conforming SQL
   language shall not contain a ``SHOW SEQUENCES`` statement that contains
   ``IN`` and ``CURRENT_SCHEMA`` or a ``<schema name>``.

   .. code-block:: sql

      SHOW SEQUENCES IN sales;

V010: SHOW TABLES
-----------------

``SHOW TABLES`` returns the name of each base table of a schema (see
:doc:`show-tables`). ``LIKE`` and ``IN`` can be in any order. It is
flagged only with V010, and not with the features of the query that it
executes.

**Conformance Rules**

1. Without Feature V010-01, "``SHOW TABLES``", conforming SQL language shall
   not contain a ``SHOW TABLES`` statement.

   .. code-block:: sql

      SHOW TABLES;

   A query of ``INFORMATION_SCHEMA.TABLES`` returns the same names in standard
   SQL.

2. Without Feature V010-02, "``SHOW TABLES`` with ``LIKE``", conforming SQL
   language shall not contain a ``SHOW TABLES`` statement that contains
   ``LIKE`` and a ``<character string literal>``.

   .. code-block:: sql

      SHOW TABLES LIKE 'artists%';

3. Without Feature V010-03, "``SHOW TABLES`` with ``IN``", conforming SQL
   language shall not contain a ``SHOW TABLES`` statement that contains ``IN``
   and ``CURRENT_SCHEMA`` or a ``<schema name>``.

   .. code-block:: sql

      SHOW TABLES IN sales LIKE 'o%';

   This is also flagged with V010-02.

V011: SHOW VIEWS
----------------

``SHOW VIEWS`` returns the name of each view of a schema (see
:doc:`show-views`). ``LIKE`` and ``IN`` can be in any order. It is flagged
only with V011, and not with the features of the query that it executes.

**Conformance Rules**

1. Without Feature V011-01, "``SHOW VIEWS``", conforming SQL language shall not
   contain a ``SHOW VIEWS`` statement.

   .. code-block:: sql

      SHOW VIEWS;

   A query of ``INFORMATION_SCHEMA.TABLES`` (or ``INFORMATION_SCHEMA.VIEWS``)
   returns the same names in standard SQL.

2. Without Feature V011-02, "``SHOW VIEWS`` with ``LIKE``", conforming SQL
   language shall not contain a ``SHOW VIEWS`` statement that contains ``LIKE``
   and a ``<character string literal>``.

   .. code-block:: sql

      SHOW VIEWS LIKE 'top%';

3. Without Feature V011-03, "``SHOW VIEWS`` with ``IN``", conforming SQL
   language shall not contain a ``SHOW VIEWS`` statement that contains ``IN``
   and ``CURRENT_SCHEMA`` or a ``<schema name>``.

   .. code-block:: sql

      SHOW VIEWS IN CURRENT_SCHEMA;

V012: SHOW CREATE SEQUENCE
--------------------------

``SHOW CREATE SEQUENCE`` returns the ``CREATE SEQUENCE`` of a sequence (see
:ref:`show-create:SHOW CREATE SEQUENCE`).

**Conformance Rules**

1. Without Feature V012-01, "``SHOW CREATE SEQUENCE``", conforming SQL language
   shall not contain ``SHOW CREATE SEQUENCE`` and a ``<sequence generator
   name>``.

   .. code-block:: sql

      SHOW CREATE SEQUENCE seq1;

V013: SHOW CREATE TABLE
-----------------------

``SHOW CREATE TABLE`` returns the ``CREATE TABLE`` of a table, and a
``CREATE INDEX`` for each of its indexes (see
:ref:`show-create:SHOW CREATE TABLE`). ``ONLY`` or ``WITHOUT`` (not both)
returns only some parts of it. Each ``SHOW CREATE TABLE`` is flagged with
V013-01.

**Conformance Rules**

1. Without Feature V013-01, "``SHOW CREATE TABLE``", conforming SQL language
   shall not contain ``SHOW CREATE TABLE`` and a ``<table name>``.

   .. code-block:: sql

      SHOW CREATE TABLE albums;

2. Without Feature V013-02, "``SHOW CREATE TABLE`` with ``ONLY``", conforming
   SQL language shall not contain a ``SHOW CREATE TABLE`` that contains
   ``ONLY`` and a list of parts.

   .. code-block:: sql

      SHOW CREATE TABLE albums ONLY COLUMNS, PRIMARY KEY;

3. Without Feature V013-03, "``SHOW CREATE TABLE`` with ``WITHOUT``",
   conforming SQL language shall not contain a ``SHOW CREATE TABLE`` that
   contains ``WITHOUT`` and a list of parts.

   .. code-block:: sql

      SHOW CREATE TABLE albums WITHOUT INDEXES;

V014: SHOW CREATE VIEW
----------------------

``SHOW CREATE VIEW`` returns the ``CREATE VIEW`` of a view (see
:ref:`show-create:SHOW CREATE VIEW`).

**Conformance Rules**

1. Without Feature V014-01, "``SHOW CREATE VIEW``", conforming SQL language
   shall not contain ``SHOW CREATE VIEW`` and a ``<table name>``.

   .. code-block:: sql

      SHOW CREATE VIEW top_albums;

   ``INFORMATION_SCHEMA.VIEWS`` has the ``<query expression>`` of a view in
   standard SQL.

V015: SHOW EXPLAIN
------------------

``SHOW EXPLAIN`` returns the steps of the plan of the statement before it, with
what happened when each step ran (see :doc:`show-explain`). It reads
``VSQL.LAST_EXPLAIN``, but it is flagged only with V015.

**Conformance Rules**

1. Without Feature V015-01, "``SHOW EXPLAIN``", conforming SQL language shall
   not contain ``SHOW EXPLAIN``.

   .. code-block:: sql

      SHOW EXPLAIN;

   ``VSQL.LAST_EXPLAIN`` (V603-01) has the same steps.

V016: SHOW OPTIMIZATIONS
------------------------

``SHOW OPTIMIZATIONS`` returns the code and description of each query
optimization (see :doc:`show-optimizations`). It reads
``VSQL.OPTIMIZATIONS``, but it is flagged only with V016.

**Conformance Rules**

1. Without Feature V016-01, "``SHOW OPTIMIZATIONS``", conforming SQL language
   shall not contain ``SHOW OPTIMIZATIONS``.

   .. code-block:: sql

      SHOW OPTIMIZATIONS;

   ``VSQL.OPTIMIZATIONS`` (V603-02) has the same rows.

V017: SET OPTIMIZATIONS
-----------------------

``SET OPTIMIZATIONS`` turns query optimizations off and on again for the
connection (see :doc:`set-optimizations`).

**Conformance Rules**

1. Without Feature V017-01, "``SET OPTIMIZATIONS``", conforming SQL language
   shall not contain ``SET OPTIMIZATIONS``.

   .. code-block:: sql

      SET OPTIMIZATIONS DISABLE 'Q301-01';

V018: SET COSTS
---------------

``SET COSTS`` changes the weights of the costs of the current catalog (see
:doc:`set-costs`).

**Conformance Rules**

1. Without Feature V018-01, "``SET COSTS``", conforming SQL language shall not
   contain ``SET COSTS``.

   .. code-block:: sql

      SET COSTS PAGE_READ TO 25;

V019: SHOW COSTS
----------------

``SHOW COSTS`` returns the weights of the costs of the current catalog (see
:doc:`show-costs`). It reads ``VSQL.COSTS``, but it is flagged only with
V019.

**Conformance Rules**

1. Without Feature V019-01, "``SHOW COSTS``", conforming SQL language shall not
   contain ``SHOW COSTS``.

   .. code-block:: sql

      SHOW COSTS;

   ``VSQL.COSTS`` (V604-01) has the same weights.

V020: COMMENT
-------------

``COMMENT`` sets or removes the comment of an object, such as a table, a
column or a view (see :doc:`comment`).

**Conformance Rules**

1. Without Feature V020-01, "``COMMENT ON TABLE``", conforming SQL language
   shall not contain ``COMMENT ON TABLE``.

   .. code-block:: sql

      COMMENT ON TABLE products IS 'The products that we sell';

2. Without Feature V020-02, "``COMMENT ON COLUMN``", conforming SQL language
   shall not contain ``COMMENT ON COLUMN``.

   .. code-block:: sql

      COMMENT ON COLUMN products.name IS 'The name on the label';

3. Without Feature V020-03, "``COMMENT ON VIEW``", conforming SQL language
   shall not contain ``COMMENT ON VIEW``.

   .. code-block:: sql

      COMMENT ON VIEW names IS 'The names of the products';

4. Without Feature V020-04, "``COMMENT ON INDEX``", conforming SQL language
   shall not contain ``COMMENT ON INDEX``.

   .. code-block:: sql

      COMMENT ON INDEX products_name IS 'To find a product by its name';

5. Without Feature V020-05, "``COMMENT ON SCHEMA``", conforming SQL language
   shall not contain ``COMMENT ON SCHEMA``.

   .. code-block:: sql

      COMMENT ON SCHEMA warehouse IS 'The stock of each warehouse';

6. Without Feature V020-06, "``COMMENT ON SEQUENCE``", conforming SQL language
   shall not contain ``COMMENT ON SEQUENCE``.

   .. code-block:: sql

      COMMENT ON SEQUENCE order_numbers IS 'The number of the next order';

7. Without Feature V020-07, "``COMMENT ON FUNCTION``", conforming SQL language
   shall not contain ``COMMENT ON FUNCTION``.

   .. code-block:: sql

      COMMENT ON FUNCTION with_tax IS 'The price with the tax';

8. Without Feature V020-08, "``COMMENT ON CHARACTER SET``", conforming SQL
   language shall not contain ``COMMENT ON CHARACTER SET``.

   .. code-block:: sql

      COMMENT ON CHARACTER SET latin IS 'The text from the old system';

9. Without Feature V020-09, "``COMMENT ON COLLATION``", conforming SQL language
   shall not contain ``COMMENT ON COLLATION``.

   .. code-block:: sql

      COMMENT ON COLLATION names_ci IS 'Names, without the case';

10. Without Feature V020-10, "``COMMENT ON TRANSLATION``", conforming SQL
    language shall not contain ``COMMENT ON TRANSLATION``.

    .. code-block:: sql

       COMMENT ON TRANSLATION upper_latin IS 'To the text of the old system';

V021: SHOW EXTENSIONS
---------------------

``SHOW EXTENSIONS`` returns the extensions of the connection
(see :doc:`show-extensions`). It reads ``VSQL.EXTENSIONS``, but its only flag
is V021.

**Conformance Rules**

1. Without Feature V021-01, "``SHOW EXTENSIONS``", conforming SQL language
   shall not contain ``SHOW EXTENSIONS``.

   .. code-block:: sql

      SHOW EXTENSIONS;

V022: SET EXTENSIONS
--------------------

``SET EXTENSIONS`` enables an extension on the connection (see
:doc:`set-extensions`).

**Conformance Rules**

1. Without Feature V022-01, "``SET EXTENSIONS``", conforming SQL language shall
   not contain ``SET EXTENSIONS``.

   .. code-block:: sql

      SET EXTENSIONS ENABLE 'greeting';
