V1XX: Statements of the Standard
================================

.. contents::
   :local:
   :depth: 1

A statement of the standard, other than a query, such as ``DROP TABLE``. An
alias of a statement is an extension of that statement. See :doc:`sql-flagging`
for how the language is flagged.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V101``
     - ``CREATE SCHEMA``.

   * - ``V101-01``
     - ``CREATE SCHEMA IF NOT EXISTS`` (see :doc:`create-schema`).

   * - ``V101-02``
     - ``CREATE TEMPORARY SCHEMA`` (see :doc:`create-schema`).

   * - ``V102``
     - ``DROP SCHEMA``.

   * - ``V102-01``
     - ``DROP SCHEMA IF EXISTS`` (see :doc:`drop-schema`).

   * - ``V103``
     - ``CREATE TABLE``.

   * - ``V103-01``
     - ``CREATE TABLE IF NOT EXISTS`` (see :doc:`create-table`).

   * - ``V103-02``
     - ``CREATE TABLE AS`` with a query that is not in parentheses (see
       :doc:`create-table`).

   * - ``V103-03``
     - ``CREATE TABLE AS`` without ``WITH DATA`` or ``WITH NO DATA`` (it is
       ``WITH DATA``).

   * - ``V103-04``
     - ``CREATE TEMPORARY TABLE`` (see :doc:`create-table`).

   * - ``V104``
     - ``DROP TABLE``.

   * - ``V104-01``
     - ``DROP TABLE`` without ``CASCADE`` or ``RESTRICT`` (it is ``RESTRICT``).

   * - ``V104-02``
     - ``DROP TABLE IF EXISTS`` (see :doc:`drop-table`).

   * - ``V105``
     - ``ALTER TABLE``.

   * - ``V105-01``
     - ``DROP COLUMN`` without ``CASCADE`` or ``RESTRICT`` (it is ``RESTRICT``).

   * - ``V105-02``
     - ``DROP CONSTRAINT`` without ``CASCADE`` or ``RESTRICT`` (it is
       ``RESTRICT``).

   * - ``V106``
     - ``CREATE SEQUENCE``.

   * - ``V106-01``
     - ``CREATE SEQUENCE IF NOT EXISTS`` (see :doc:`create-sequence`).

   * - ``V106-02``
     - ``CREATE TEMPORARY SEQUENCE`` (see :doc:`create-sequence`).

   * - ``V107``
     - ``DROP SEQUENCE``.

   * - ``V107-01``
     - ``DROP SEQUENCE`` without ``CASCADE`` or ``RESTRICT`` (it is
       ``RESTRICT``).

   * - ``V107-02``
     - ``DROP SEQUENCE IF EXISTS`` (see :doc:`drop-sequence`).

   * - ``V108``
     - ``DECLARE CURSOR`` (see :doc:`declare-cursor`).

   * - ``V108-01``
     - ``DECLARE CURSOR`` outside of an SQL-client module.

   * - ``V109``
     - ``OPEN`` (see :doc:`open`).

   * - ``V109-01``
     - ``OPEN`` outside of an SQL-client module.

   * - ``V110``
     - ``FETCH`` (see :doc:`fetch`).

   * - ``V110-01``
     - ``FETCH`` without ``INTO`` (the row is returned).

   * - ``V111``
     - ``CLOSE`` (see :doc:`close`).

   * - ``V111-01``
     - ``CLOSE`` outside of an SQL-client module.

   * - ``V112``
     - ``DELETE`` (see :doc:`delete`).

   * - ``V112-01``
     - ``DELETE ... WHERE CURRENT OF`` outside of an SQL-client module.

   * - ``V112-02``
     - ``DELETE`` with ``RETURNING`` (see :doc:`delete`).

   * - ``V113``
     - ``UPDATE`` (see :doc:`update`).

   * - ``V113-01``
     - ``UPDATE ... WHERE CURRENT OF`` outside of an SQL-client module.

   * - ``V113-02``
     - ``UPDATE`` with ``RETURNING`` (see :doc:`update`).

   * - ``V114``
     - ``START TRANSACTION`` (see :doc:`start-transaction`).

   * - ``V114-01``
     - ``BEGIN`` instead of ``START TRANSACTION``.

   * - ``V115``
     - ``COMMIT`` (see :doc:`commit`).

   * - ``V115-01``
     - ``COMMIT TRANSACTION`` instead of ``COMMIT``.

   * - ``V115-02``
     - ``END`` instead of ``COMMIT``.

   * - ``V116``
     - ``ROLLBACK`` (see :doc:`rollback`).

   * - ``V116-01``
     - ``ROLLBACK TRANSACTION`` instead of ``ROLLBACK``.

   * - ``V116-02``
     - ``ABORT`` instead of ``ROLLBACK``.

   * - ``V117``
     - ``PREPARE`` (see :doc:`sql-client-modules`).

   * - ``V117-01``
     - ``PREPARE`` from a literal, rather than a host parameter.

   * - ``V118``
     - ``EXECUTE IMMEDIATE``.

   * - ``V118-01``
     - ``EXECUTE IMMEDIATE`` of a literal, rather than a host parameter.

   * - ``V119``
     - ``DROP VIEW`` (see :doc:`drop-view`).

   * - ``V119-01``
     - ``DROP VIEW`` without ``CASCADE`` or ``RESTRICT`` (it is ``RESTRICT``).

   * - ``V120``
     - ``DROP CAST`` (see :doc:`drop-cast`).

   * - ``V120-01``
     - ``DROP CAST`` without ``CASCADE`` or ``RESTRICT`` (it is ``RESTRICT``).

   * - ``V121``
     - ``CREATE CAST`` (see :doc:`create-cast`).

   * - ``V121-01``
     - ``CREATE CAST`` between predefined types.

   * - ``V121-02``
     - ``CREATE TEMPORARY CAST``.

   * - ``V122``
     - ``CREATE FUNCTION`` (see :doc:`create-function`).

   * - ``V122-01``
     - ``CREATE OR REPLACE FUNCTION``.

   * - ``V122-02``
     - ``CREATE TEMPORARY FUNCTION`` (see :doc:`create-function`).

   * - ``V123``
     - ``CREATE VIEW``.

   * - ``V123-01``
     - ``CREATE TEMPORARY VIEW`` (see :doc:`create-view`).

   * - ``V124``
     - ``CREATE DOMAIN`` (see :doc:`create-domain`).

   * - ``V124-01``
     - ``CREATE TEMPORARY DOMAIN`` (see :doc:`create-domain`).

   * - ``V124-02``
     - ``NOT NULL`` as a constraint of a domain (see :doc:`create-domain`).

   * - ``V125``
     - ``CREATE COLLATION``.

   * - ``V125-01``
     - ``CREATE TEMPORARY COLLATION`` (see :doc:`create-collation`).

   * - ``V126``
     - ``CREATE CHARACTER SET``.

   * - ``V126-01``
     - ``CREATE TEMPORARY CHARACTER SET`` (see :doc:`create-character-set`).

   * - ``V127``
     - ``ALTER DOMAIN``.

   * - ``V127-01``
     - ``ALTER DOMAIN ... SET NOT NULL`` (see :doc:`alter-domain`).

   * - ``V127-02``
     - ``ALTER DOMAIN ... DROP NOT NULL`` (see :doc:`alter-domain`).

   * - ``V128``
     - ``CREATE TRANSLATION``.

   * - ``V128-01``
     - ``CREATE TEMPORARY TRANSLATION`` (see :doc:`create-translation`).

   * - ``V129``
     - ``INSERT`` (see :doc:`insert`).

   * - ``V129-01``
     - ``INSERT`` with ``RETURNING``.

   * - ``V129-02``
     - ``INSERT`` with ``ON CONFLICT``.

V101: CREATE SCHEMA
-------------------

The ``CREATE SCHEMA`` of the standard always creates the schema. vsql can also
skip it when the schema already exists, or create a schema for only one
connection.

**Conformance Rules**

1. Without Feature V101-01, "``CREATE SCHEMA IF NOT EXISTS``", conforming SQL
   language shall not contain a ``<schema definition>`` that contains
   ``IF NOT EXISTS``.

   .. code-block:: sql

      CREATE SCHEMA IF NOT EXISTS shop;

2. Without Feature V101-02, "``CREATE TEMPORARY SCHEMA``", conforming SQL language
   shall not contain a ``<schema definition>`` that contains ``TEMPORARY``.

   .. code-block:: sql

      CREATE TEMPORARY SCHEMA tmp;

V102: DROP SCHEMA
-----------------

The ``DROP SCHEMA`` of the standard always drops the schema. vsql can also skip
it when the schema does not exist. ``DROP SCHEMA`` always needs ``CASCADE`` or
``RESTRICT``, the same as in the standard.

**Conformance Rules**

1. Without Feature V102-01, "``DROP SCHEMA IF EXISTS``", conforming SQL
   language shall not contain a ``<drop schema statement>`` that contains
   ``IF EXISTS``.

   .. code-block:: sql

      DROP SCHEMA IF EXISTS shop RESTRICT;

V103: CREATE TABLE
------------------

vsql can skip a table that already exists. A ``CREATE TABLE`` with ``AS`` (the
``<as subquery clause>``) also has a shorter form than the standard.

**Conformance Rules**

1. Without Feature V103-01, "``CREATE TABLE IF NOT EXISTS``", conforming SQL
   language shall not contain a ``<table definition>`` that contains
   ``IF NOT EXISTS``.

   .. code-block:: sql

      CREATE TABLE IF NOT EXISTS products (id INT, title VARCHAR(100));

   The ``AS`` form is flagged too, such as
   ``CREATE TABLE IF NOT EXISTS u AS (SELECT x FROM t) WITH DATA``.

2. Without Feature V103-02, "``CREATE TABLE AS`` with a query that is not in
   parentheses", conforming SQL language shall not contain an
   ``<as subquery clause>`` that contains a ``<query expression>`` that is not a
   ``<table subquery>``.

   .. code-block:: sql

      CREATE TABLE u AS SELECT x FROM t WITH NO DATA;

   ``CREATE TABLE u AS (SELECT x FROM t) WITH NO DATA`` is the same in standard
   SQL.

3. Without Feature V103-03, "``CREATE TABLE AS`` without ``WITH DATA`` or
   ``WITH NO DATA`` (it is ``WITH DATA``)", conforming SQL language shall not
   contain an ``<as subquery clause>`` that does not contain a
   ``<with or without data>``.

   .. code-block:: sql

      CREATE TABLE v AS (SELECT x FROM t);

   ``CREATE TABLE v AS (SELECT x FROM t) WITH DATA`` is the same in standard
   SQL. ``CREATE TABLE v AS SELECT x FROM t`` is flagged with V103-02 and
   V103-03.

4. Without Feature V103-04, "``CREATE TEMPORARY TABLE``", conforming SQL language
   shall not contain a ``<table definition>`` that contains ``TEMPORARY`` without
   a ``<global or local>``.

   .. code-block:: sql

      CREATE TEMPORARY TABLE basket (id INT);

V104: DROP TABLE
----------------

The ``DROP TABLE`` of the standard always needs ``CASCADE`` or ``RESTRICT``,
and always drops the table. ``CASCADE`` is not flagged with V104 (it needs
F032).

**Conformance Rules**

1. Without Feature V104-01, "``DROP TABLE`` without ``CASCADE`` or
   ``RESTRICT`` (it is ``RESTRICT``)", conforming SQL language shall not contain
   a ``<drop table statement>`` that does not contain a ``<drop behavior>``.

   .. code-block:: sql

      DROP TABLE products;

   ``DROP TABLE products RESTRICT`` is the same in standard SQL.

2. Without Feature V104-02, "``DROP TABLE IF EXISTS``", conforming SQL language
   shall not contain a ``<drop table statement>`` that contains ``IF EXISTS``.

   .. code-block:: sql

      DROP TABLE IF EXISTS products RESTRICT;

   ``DROP TABLE IF EXISTS products`` is also flagged with V104-01.

V105: ALTER TABLE
-----------------

In the standard, a ``DROP COLUMN`` or ``DROP CONSTRAINT`` of an ``ALTER TABLE``
always needs ``CASCADE`` or ``RESTRICT``. The other actions of ``ALTER TABLE``
are not flagged with V105.

**Conformance Rules**

1. Without Feature V105-01, "``DROP COLUMN`` without ``CASCADE`` or
   ``RESTRICT`` (it is ``RESTRICT``)", conforming SQL language shall not contain
   a ``<drop column definition>`` that does not contain a ``<drop behavior>``.

   .. code-block:: sql

      ALTER TABLE products DROP COLUMN price;

   ``ALTER TABLE products DROP COLUMN price RESTRICT`` is the same in standard
   SQL. ``DROP price`` (without ``COLUMN``) is flagged the same way.

2. Without Feature V105-02, "``DROP CONSTRAINT`` without ``CASCADE`` or
   ``RESTRICT`` (it is ``RESTRICT``)", conforming SQL language shall not contain
   a ``<drop table constraint definition>`` that does not contain a
   ``<drop behavior>``.

   .. code-block:: sql

      ALTER TABLE products DROP CONSTRAINT positive_price;

   ``ALTER TABLE products DROP CONSTRAINT positive_price RESTRICT`` is the same
   in standard SQL.

V106: CREATE SEQUENCE
---------------------

The ``CREATE SEQUENCE`` of the standard always creates the sequence. vsql can
also skip it when the sequence already exists.

**Conformance Rules**

1. Without Feature V106-01, "``CREATE SEQUENCE IF NOT EXISTS``", conforming SQL
   language shall not contain a ``<sequence generator definition>`` that
   contains ``IF NOT EXISTS``.

   .. code-block:: sql

      CREATE SEQUENCE IF NOT EXISTS order_numbers;

2. Without Feature V106-02, "``CREATE TEMPORARY SEQUENCE``", conforming SQL
   language shall not contain a ``<sequence generator definition>`` that
   contains ``TEMPORARY``.

   .. code-block:: sql

      CREATE TEMPORARY SEQUENCE line_numbers;

V107: DROP SEQUENCE
-------------------

The ``DROP SEQUENCE`` of the standard always needs ``CASCADE`` or ``RESTRICT``,
and always drops the sequence.

**Conformance Rules**

1. Without Feature V107-01, "``DROP SEQUENCE`` without ``CASCADE`` or
   ``RESTRICT`` (it is ``RESTRICT``)", conforming SQL language shall not contain
   a ``<drop sequence generator statement>`` that does not contain a
   ``<drop behavior>``.

   .. code-block:: sql

      DROP SEQUENCE order_numbers;

   ``DROP SEQUENCE order_numbers RESTRICT`` is the same in standard SQL.

2. Without Feature V107-02, "``DROP SEQUENCE IF EXISTS``", conforming SQL
   language shall not contain a ``<drop sequence generator statement>`` that
   contains ``IF EXISTS``.

   .. code-block:: sql

      DROP SEQUENCE IF EXISTS order_numbers RESTRICT;

   ``DROP SEQUENCE IF EXISTS order_numbers`` is also flagged with V107-01.

V108: DECLARE CURSOR
--------------------

In the standard, a cursor is only in an SQL-client module or an embedded SQL
program. vsql also has cursors in direct SQL, such as in the CLI or a
connection of a client. vsql compiles an embedded SQL program into a module,
so V108 to V113 are not flagged in a module or an embedded SQL program.

**Conformance Rules**

1. Without Feature V108-01, "``DECLARE CURSOR`` outside of an SQL-client
   module", conforming SQL language shall not contain a ``<declare cursor>``
   that is not in an ``<SQL-client module definition>`` or an
   ``<embedded SQL host program>``.

   .. code-block:: sql

      DECLARE c CURSOR FOR SELECT * FROM products;

V109: OPEN
----------

``OPEN`` of a cursor in direct SQL is an extension, the same as
``DECLARE CURSOR`` (see V108).

**Conformance Rules**

1. Without Feature V109-01, "``OPEN`` outside of an SQL-client module",
   conforming SQL language shall not contain an ``<open statement>`` that is not
   in an ``<SQL-client module definition>`` or an
   ``<embedded SQL host program>``.

   .. code-block:: sql

      OPEN c;

V110: FETCH
-----------

In the standard, a ``FETCH`` always puts the values of the row into targets
with ``INTO``. In direct SQL, vsql returns the row instead. A ``FETCH`` in an
SQL-client module or an embedded SQL program always has ``INTO``, so it is not
flagged with V110.

**Conformance Rules**

1. Without Feature V110-01, "``FETCH`` without ``INTO`` (the row is
   returned)", conforming SQL language shall not contain a ``<fetch statement>``
   that does not contain ``INTO <fetch target list>``.

   .. code-block:: sql

      FETCH NEXT FROM c;

   ``FETCH c`` and ``FETCH FROM c`` are flagged the same way.

V111: CLOSE
-----------

``CLOSE`` of a cursor in direct SQL is an extension, the same as
``DECLARE CURSOR`` (see V108).

**Conformance Rules**

1. Without Feature V111-01, "``CLOSE`` outside of an SQL-client module",
   conforming SQL language shall not contain a ``<close statement>`` that is not
   in an ``<SQL-client module definition>`` or an
   ``<embedded SQL host program>``.

   .. code-block:: sql

      CLOSE c;

V112: DELETE
------------

A ``DELETE`` with ``WHERE CURRENT OF`` uses a cursor. In direct SQL, it is an
extension, the same as ``DECLARE CURSOR`` (see V108). A ``DELETE`` with a
search condition and without ``RETURNING`` is not flagged with V112.

**Conformance Rules**

1. Without Feature V112-01, "``DELETE ... WHERE CURRENT OF`` outside of an
   SQL-client module", conforming SQL language shall not contain a
   ``<delete statement: positioned>`` that is not in an
   ``<SQL-client module definition>`` or an ``<embedded SQL host program>``.

   .. code-block:: sql

      DELETE FROM products WHERE CURRENT OF c;

2. Without Feature V112-02, "``DELETE`` with ``RETURNING``", conforming SQL
   language shall not contain a ``<delete statement: searched>`` that contains
   ``RETURNING``.

   .. code-block:: sql

      DELETE FROM products WHERE price > 10 RETURNING id;

V113: UPDATE
------------

An ``UPDATE`` with ``WHERE CURRENT OF`` uses a cursor. In direct SQL, it is an
extension, the same as ``DECLARE CURSOR`` (see V108). An ``UPDATE`` with a
search condition and without ``RETURNING`` is not flagged with V113.

**Conformance Rules**

1. Without Feature V113-01, "``UPDATE ... WHERE CURRENT OF`` outside of an
   SQL-client module", conforming SQL language shall not contain an
   ``<update statement: positioned>`` that is not in an
   ``<SQL-client module definition>`` or an ``<embedded SQL host program>``.

   .. code-block:: sql

      UPDATE products SET price = 0 WHERE CURRENT OF c;

2. Without Feature V113-02, "``UPDATE`` with ``RETURNING``", conforming SQL
   language shall not contain an ``<update statement: searched>`` that contains
   ``RETURNING``.

   .. code-block:: sql

      UPDATE products SET price = price * 2 WHERE price > 10 RETURNING id, price;

V114: START TRANSACTION
-----------------------

``BEGIN`` is an alias of ``START TRANSACTION``. It is also flagged with T241,
the same as ``START TRANSACTION``.

**Conformance Rules**

1. Without Feature V114-01, "``BEGIN`` instead of ``START TRANSACTION``",
   conforming SQL language shall not contain a
   ``<start transaction statement>`` that contains ``BEGIN``.

   .. code-block:: sql

      BEGIN;

   ``START TRANSACTION`` is the same in standard SQL. ``BEGIN TRANSACTION`` and
   ``BEGIN WORK`` are flagged the same way. A ``BEGIN`` can have transaction
   modes, such as ``BEGIN ISOLATION LEVEL SERIALIZABLE``.

V115: COMMIT
------------

``COMMIT TRANSACTION`` and ``END`` are aliases of ``COMMIT``. ``COMMIT WORK``
is in the standard, so it is not flagged with V115.

**Conformance Rules**

1. Without Feature V115-01, "``COMMIT TRANSACTION`` instead of ``COMMIT``",
   conforming SQL language shall not contain a ``<commit statement>`` that
   contains ``TRANSACTION``.

   .. code-block:: sql

      COMMIT TRANSACTION;

   ``COMMIT`` is the same in standard SQL. ``COMMIT TRANSACTION`` cannot have
   ``AND CHAIN``.

2. Without Feature V115-02, "``END`` instead of ``COMMIT``", conforming SQL
   language shall not contain a ``<commit statement>`` that contains ``END``.

   .. code-block:: sql

      END;

   ``COMMIT`` is the same in standard SQL. ``END TRANSACTION`` and ``END WORK``
   are flagged the same way.

V116: ROLLBACK
--------------

``ROLLBACK TRANSACTION`` and ``ABORT`` are aliases of ``ROLLBACK``.
``ROLLBACK WORK`` is in the standard, so it is not flagged with V116.

**Conformance Rules**

1. Without Feature V116-01, "``ROLLBACK TRANSACTION`` instead of
   ``ROLLBACK``", conforming SQL language shall not contain a
   ``<rollback statement>`` that contains ``TRANSACTION``.

   .. code-block:: sql

      ROLLBACK TRANSACTION;

   ``ROLLBACK`` is the same in standard SQL. ``ROLLBACK TRANSACTION`` cannot
   have ``AND CHAIN`` or a ``<savepoint clause>``.

2. Without Feature V116-02, "``ABORT`` instead of ``ROLLBACK``", conforming SQL
   language shall not contain a ``<rollback statement>`` that contains
   ``ABORT``.

   .. code-block:: sql

      ABORT;

   ``ROLLBACK`` is the same in standard SQL. ``ABORT TRANSACTION`` and
   ``ABORT WORK`` are flagged the same way.

V117: PREPARE
-------------

``PREPARE`` is a statement of an SQL-client module or an embedded SQL program
(see :doc:`sql-client-modules`). In the standard, the statement to prepare is
in a host parameter. vsql also takes a literal. ``PREPARE`` is also flagged
with B031.

**Conformance Rules**

1. Without Feature V117-01, "``PREPARE`` from a literal, rather than a host
   parameter", conforming SQL language shall not contain a
   ``<prepare statement>`` that contains a ``<literal>``.

   .. code-block:: sql

      PROCEDURE prepare_one (SQLSTATE);
        PREPARE one FROM 'VALUES 1';

   ``PREPARE one FROM :sql``, with ``:sql`` a ``CHARACTER VARYING`` host
   parameter, is the same in standard SQL.

V118: EXECUTE IMMEDIATE
-----------------------

``EXECUTE IMMEDIATE`` is a statement of an SQL-client module or an embedded SQL
program (see :doc:`sql-client-modules`). In the standard, the statement to
execute is in a host parameter. vsql also takes a literal. ``EXECUTE
IMMEDIATE`` is also flagged with B031.

**Conformance Rules**

1. Without Feature V118-01, "``EXECUTE IMMEDIATE`` of a literal, rather than a
   host parameter", conforming SQL language shall not contain an
   ``<execute immediate statement>`` that contains a ``<literal>``.

   .. code-block:: sql

      PROCEDURE commit_now (SQLSTATE);
        EXECUTE IMMEDIATE 'COMMIT';

   ``EXECUTE IMMEDIATE :sql``, with ``:sql`` a ``CHARACTER VARYING`` host
   parameter, is the same in standard SQL.

V119: DROP VIEW
---------------

The ``DROP VIEW`` of the standard always needs ``CASCADE`` or ``RESTRICT``.
``CASCADE`` is not flagged with V119 (it needs F032).

**Conformance Rules**

1. Without Feature V119-01, "``DROP VIEW`` without ``CASCADE`` or
   ``RESTRICT`` (it is ``RESTRICT``)", conforming SQL language shall not contain
   a ``<drop view statement>`` that does not contain a ``<drop behavior>``.

   .. code-block:: sql

      DROP VIEW cheap_products;

   ``DROP VIEW cheap_products RESTRICT`` is the same in standard SQL.

V120: DROP CAST
---------------

The ``DROP CAST`` of the standard always needs ``CASCADE`` or ``RESTRICT``.
``CASCADE`` needs F032, not V120.

**Conformance Rules**

1. Without Feature V120-01, "``DROP CAST`` without ``CASCADE`` or
   ``RESTRICT`` (it is ``RESTRICT``)", conforming SQL language shall not contain
   a ``<drop user-defined cast statement>`` that does not contain a
   ``<drop behavior>``.

   .. code-block:: sql

      DROP CAST (CHARACTER VARYING AS INTEGER);

   ``DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT`` is the same in
   standard SQL.

V121: CREATE CAST
-----------------

In the standard, one of the two types of a cast must have a user-defined type
(ISO/IEC 9075-2:2023, 11.63, Syntax Rule 4). vsql does not have user-defined
types. The ``CREATE CAST`` of the standard always creates a cast for all
connections.

**Conformance Rules**

1. Without Feature V121-01, "``CREATE CAST`` between predefined types",
   conforming SQL language shall not contain a ``<user-defined cast
   definition>`` between predefined types.

   .. code-block:: sql

      CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";

2. Without Feature V121-02, "``CREATE TEMPORARY CAST``", conforming SQL language
   shall not contain a ``<user-defined cast definition>`` that contains
   ``TEMPORARY``.

   .. code-block:: sql

      CREATE TEMPORARY CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";

V122: CREATE FUNCTION
---------------------

The ``CREATE FUNCTION`` of the standard always creates the function. vsql can
also replace a function that already exists.

**Conformance Rules**

1. Without Feature V122-01, "``CREATE OR REPLACE FUNCTION``", conforming SQL
   language shall not contain a ``<schema function>`` that contains ``OR
   REPLACE``.

   .. code-block:: sql

      CREATE OR REPLACE FUNCTION add_tax(amount NUMERIC(10, 2))
        RETURNS NUMERIC(10, 2) CONTAINS SQL RETURN amount * 1.1;

   In standard SQL, ``DROP FUNCTION add_tax RESTRICT`` and then ``CREATE
   FUNCTION`` is the same, if no view or function calls ``add_tax``.

2. Without Feature V122-02, "``CREATE TEMPORARY FUNCTION``", conforming SQL
   language shall not contain a ``<schema function>`` that contains
   ``TEMPORARY``.

   .. code-block:: sql

      CREATE TEMPORARY FUNCTION add_tax(amount NUMERIC(10, 2))
        RETURNS NUMERIC(10, 2) CONTAINS SQL RETURN amount * 1.1;

V123: CREATE VIEW
-----------------

The ``CREATE VIEW`` of the standard always creates a view for all connections.

**Conformance Rules**

1. Without Feature V123-01, "``CREATE TEMPORARY VIEW``", conforming SQL language
   shall not contain a ``<view definition>`` that contains ``TEMPORARY``.

   .. code-block:: sql

      CREATE TEMPORARY VIEW cheap AS SELECT name FROM products WHERE price < 5;

V124: CREATE DOMAIN
-------------------

The ``CREATE DOMAIN`` of the standard always creates a domain for all
connections. Its only ``<domain constraint>`` is ``CHECK``, but vsql also has
``NOT NULL``.

**Conformance Rules**

1. Without Feature V124-01, "``CREATE TEMPORARY DOMAIN``", conforming SQL
   language shall not contain a ``<domain definition>`` that contains
   ``TEMPORARY``.

   .. code-block:: sql

      CREATE TEMPORARY DOMAIN email AS VARCHAR(100);

2. Without Feature V124-02, "``NOT NULL`` as a constraint of a domain",
   conforming SQL language shall not contain a ``<domain definition>`` or an
   ``<alter domain statement>`` that contains a ``NOT NULL`` constraint.

   .. code-block:: sql

      CREATE DOMAIN age AS INTEGER NOT NULL;

   In standard SQL, ``CHECK (VALUE IS NOT NULL)`` has the same effect.

V125: CREATE COLLATION
----------------------

The ``CREATE COLLATION`` of the standard always creates a collation for all
connections.

**Conformance Rules**

1. Without Feature V125-01, "``CREATE TEMPORARY COLLATION``", conforming SQL
   language shall not contain a ``<collation definition>`` that contains
   ``TEMPORARY``.

   .. code-block:: sql

      CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci;

V126: CREATE CHARACTER SET
--------------------------

The ``CREATE CHARACTER SET`` of the standard always creates a character set for
all connections.

**Conformance Rules**

1. Without Feature V126-01, "``CREATE TEMPORARY CHARACTER SET``", conforming SQL
   language shall not contain a ``<character set definition>`` that contains
   ``TEMPORARY``.

   .. code-block:: sql

      CREATE TEMPORARY CHARACTER SET latin GET utf8;

V127: ALTER DOMAIN
------------------

The ``ALTER DOMAIN`` of the standard adds and removes a constraint only with
``ADD`` and ``DROP CONSTRAINT``.

**Conformance Rules**

1. Without Feature V127-01, "``ALTER DOMAIN ... SET NOT NULL``", conforming SQL
   language shall not contain an ``<alter domain statement>`` that contains ``SET
   NOT NULL``.

   .. code-block:: sql

      ALTER DOMAIN age SET NOT NULL;

   In standard SQL, ``ADD CHECK (VALUE IS NOT NULL)`` has the same effect.

2. Without Feature V127-02, "``ALTER DOMAIN ... DROP NOT NULL``", conforming SQL
   language shall not contain an ``<alter domain statement>`` that contains ``DROP
   NOT NULL``.

   .. code-block:: sql

      ALTER DOMAIN age DROP NOT NULL;

V128: CREATE TRANSLATION
------------------------

The ``CREATE TRANSLATION`` of the standard always creates a translation for all
connections.

**Conformance Rules**

1. Without Feature V128-01, "``CREATE TEMPORARY TRANSLATION``", conforming SQL
   language shall not contain a ``<transliteration definition>`` that contains
   ``TEMPORARY``.

   .. code-block:: sql

      CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM uppercase;

V129: INSERT
------------

An ``INSERT`` without ``RETURNING`` or ``ON CONFLICT`` is not flagged with V129.

**Conformance Rules**

1. Without Feature V129-01, "``INSERT`` with ``RETURNING``", conforming SQL
   language shall not contain an ``<insert statement>`` that contains
   ``RETURNING``.

   .. code-block:: sql

      INSERT INTO products (id, price) VALUES (1, 9.99) RETURNING *;

2. Without Feature V129-02, "``INSERT`` with ``ON CONFLICT``", conforming SQL
   language shall not contain an ``<insert statement>`` that contains
   ``ON CONFLICT``.

   .. code-block:: sql

      INSERT INTO products (id, price) VALUES (1, 9.99)
      ON CONFLICT (id) DO UPDATE SET price = EXCLUDED.price;
