.. vernacular: checked

SQL Flagging
============

An SQL Flagger (ISO/IEC 9075-1, 9.6) finds the SQL that is not portable. Thus,
you can change it before you move to another database. vsql flags the language
that is outside of Core SQL. It also says which optional feature of ISO/IEC
9075-2:2023 each one needs ("SQL Feature Flagging"). The flagger itself is not a
feature in SQL:2023, which removed Features F812 ("Basic flagging") and F813
("Extended flagging").

``features()`` on a prepared statement returns the Feature IDs (see
:doc:`sql-compliance`) that the statement uses, sorted and without duplicates.
A statement that only uses Core SQL returns an empty array:

.. code-block:: v

   mut stmt := db.prepare('SELECT * FROM (VALUES 1) AS t (x) FETCH FIRST 1 ROW ONLY')!
   println(stmt.features()) // ['F591', 'F641', 'F661', 'F857']

   stmt = db.prepare('SELECT name FROM people WHERE age > 20')!
   println(stmt.features()) // []

vsql does not execute the statement. Most of the features come from the
Conformance Rules of ISO/IEC 9075-2 that vsql can examine from the syntax alone
(the "Syntax Only" extent of checking). vsql does not examine the rules that
depend on the data type of an expression.

Some rules depend on what a name refers to. vsql uses the tables in the catalog
for them when you call ``features()`` (the "Catalog Lookup" extent of
checking). Examples of these rules are:

- the same table in the subquery of a ``DELETE`` (F781)
- a ``FOREIGN KEY`` whose columns have different data types than the columns
  that it references (T201)
- a view of the ``INFORMATION_SCHEMA`` (or one of its columns) that needs a
  feature, such as ``KEY_COLUMN_USAGE`` (F341) or ``COLUMNS.IS_UPDATABLE``
  (T111)

vsql finds what these names refer to only in these statements: a query, a
cursor, ``DELETE``, ``INSERT`` from a query, ``UPDATE``, ``CREATE TABLE`` and
``ALTER TABLE``. vsql flags nothing for a name that it cannot find yet, such as
a table that does not exist. It also flags nothing after a dynamic parameter,
which does not have a value yet.

SQL-client Modules, Embedded SQL and Direct SQL
-----------------------------------------------

The language that you cannot prepare has the same flagging. vsql only compiles
or parses it:

.. code-block:: v

   m := vsql.compile_module(source, 'name')!
   println(m.features) // ['B031', 'B112']

   p := vsql.precompile_c(source, 'program.sqc')!
   println(p.features) // ['B012']

   println(vsql.direct_features('SELECT CURRENT_SCHEMA FROM t;')!) // ['B021', 'F763']

The ``features`` of a ``CompiledModule`` and of a ``PrecompiledProgram`` come
from all of the source. This includes the features of each statement, cursor
and host parameter data type.

``direct_features`` is for a statement of ``Connection.direct`` and
``Agent.direct``. It has the same errors as they do. Thus, the SQL must be one
statement that ends with a semicolon, and it cannot have a parameter. But it does
not execute the statement, so it does not need a connection.

vsql does not flag the SQL that you give to ``PREPARE`` or
``EXECUTE IMMEDIATE``, because it is usually not known until the module runs.

vsql Extensions
---------------

vsql flags the language that only vsql has with a Feature ID that starts with
``V``. The standard keeps this letter for implementation-defined features. Each
Feature ID is ``VXXX-YY``. ``VXXX`` is what vsql extends, and ``YY`` is each
extension of it. The first digit of ``VXXX`` is the kind of thing that vsql
extends:

- ``V0XX``: A statement that is not in the standard, such as ``EXPLAIN`` (see
  :doc:`sql-flagging-v0xx`).
- ``V1XX``: A statement of the standard, other than a query, such as
  ``DROP TABLE`` (see :doc:`sql-flagging-v1xx`).
- ``V2XX``: A query, by its clause, such as ``ORDER BY`` (see
  :doc:`sql-flagging-v2xx`).
- ``V3XX``: An operator or predicate (see :doc:`sql-flagging-v3xx`).
- ``V4XX``: A function, by its category in :doc:`functions` (see
  :doc:`sql-flagging-v4xx`).
- ``V5XX``: PostgreSQL compatibility, which only the clients of the server have
  (see :doc:`server`). It is grouped by the section of the PostgreSQL docs,
  such as the system catalogs (see :doc:`sql-flagging-v5xx`).
- ``V6XX``: An object in the database that is not in the standard, such as a
  view of the ``VSQL`` schema. Also, a change to an object of the standard (see
  :doc:`sql-flagging-v6xx`).
- ``V7XX``: A data type (see :doc:`sql-flagging-v7xx`).

Each page has a table of its Feature IDs, and then the Conformance Rules of
each ``VXXX``, like the Conformance Rules of ISO/IEC 9075-2. A rule says what
conforming SQL language cannot contain without the feature. Thus, the flagger
flags that language with that Feature ID.

.. toctree::
   :hidden:

   sql-flagging-v0xx.rst
   sql-flagging-v1xx.rst
   sql-flagging-v2xx.rst
   sql-flagging-v3xx.rst
   sql-flagging-v4xx.rst
   sql-flagging-v5xx.rst
   sql-flagging-v6xx.rst
   sql-flagging-v7xx.rst
