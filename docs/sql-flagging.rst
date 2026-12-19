SQL Flagging
============

An SQL Flagger (ISO/IEC 9075-1, 9.6) finds the SQL that isn't portable, so that
it can be changed before moving to another database. vsql flags the language
that's outside of Core SQL, and also says which optional feature of ISO/IEC
9075-2:2023 each one needs ("SQL Feature Flagging"). The flagger itself isn't a
feature in SQL:2023, which dropped Features F812 ("Basic flagging") and F813
("Extended flagging").

``features()`` on a prepared statement returns the Feature IDs (see
:doc:`sql-compliance`) that the statement uses, sorted and without duplicates.
A statement that only uses Core SQL returns an empty array:

.. code-block:: v

   mut stmt := db.prepare('SELECT * FROM (VALUES 1) AS t (x) FETCH FIRST 1 ROW ONLY')!
   println(stmt.features()) // ['F591', 'F641', 'F661', 'F857']

   stmt = db.prepare('SELECT name FROM people WHERE age > 20')!
   println(stmt.features()) // []

The statement isn't executed. Most of the features are found from the Conformance
Rules of ISO/IEC 9075-2 that can be checked from the syntax alone (the "Syntax
Only" extent of checking), and the rules that depend on the data type of an
expression aren't checked.

The rules that depend on what a name refers to are found with the tables in the
catalog when ``features()`` is called (the "Catalog Lookup" extent of checking),
such as the same table in the subquery of a ``DELETE`` (F781), a ``FOREIGN
KEY`` whose columns have different data types than the columns it references
(T201), or a view of the ``INFORMATION_SCHEMA`` (or one of its columns) that
needs a feature, such as ``KEY_COLUMN_USAGE`` (F341) or ``COLUMNS.IS_UPDATABLE``
(T111). These names are only resolved in a query, a cursor, a ``DELETE``, an
``INSERT`` from a query, an ``UPDATE``, a ``CREATE TABLE`` or an ``ALTER
TABLE``. Nothing is flagged for a
name that can't be resolved yet, such as for a table that doesn't exist, or
anything after a dynamic parameter (which doesn't have a value yet).

SQL-client Modules, Embedded SQL and Direct SQL
-----------------------------------------------

The language that can't be prepared has the same flagging, and is only compiled
or parsed:

.. code-block:: v

   m := vsql.compile_module(source, 'name')!
   println(m.features) // ['B031', 'B112']

   p := vsql.precompile_c(source, 'program.sqc')!
   println(p.features) // ['B012']

   println(vsql.direct_features('SELECT CURRENT_SCHEMA FROM t;')!) // ['B021', 'F763']

``features`` of a ``CompiledModule`` and of a
``PrecompiledProgram`` are found from everything in the source, which includes
the features of each statement, cursor and host parameter data type.

``direct_features`` is for a statement of ``Connection.direct`` and
``Agent.direct``, which has the same errors if it isn't one statement that ends
with a semicolon, or if it has a parameter. Unlike those, it doesn't execute the
statement, so it doesn't need a connection.

The SQL given to ``PREPARE`` or ``EXECUTE IMMEDIATE`` isn't flagged, since it's
usually not known until the module is executed.

vsql Extensions
---------------

The language that only vsql has is flagged with a Feature ID whose letter is
``V``, which the standard reserves for implementation-defined features. Each
Feature ID is ``VXXX-YY``: ``VXXX`` is what's extended and ``YY`` is each extension
of it. The first digit of ``VXXX`` is the kind of thing that's extended:

- ``V0XX``: A statement that isn't in the standard, such as ``EXPLAIN`` (see
  :doc:`sql-flagging-v0xx`).
- ``V1XX``: A statement of the standard, other than a query, such as
  ``DROP TABLE`` (see :doc:`sql-flagging-v1xx`).
- ``V2XX``: A query, by its clause, such as ``ORDER BY`` (see
  :doc:`sql-flagging-v2xx`).
- ``V3XX``: An operator or predicate (see :doc:`sql-flagging-v3xx`).
- ``V4XX``: A function, by its category in :doc:`functions` (see
  :doc:`sql-flagging-v4xx`).
- ``V5XX``: PostgreSQL compatibility, which only the clients of the server have
  (see :doc:`server`), by its section of PostgreSQL's docs, such as the system
  catalogs (see :doc:`sql-flagging-v5xx`).
- ``V6XX``: An object in the database that isn't in the standard, such as a
  view of the ``VSQL`` schema, or a change to an object of the standard (see
  :doc:`sql-flagging-v6xx`).
- ``V7XX``: A data type that isn't in the standard, such as an alias of one
  (see :doc:`sql-flagging-v7xx`).

Each page has a table of its Feature IDs, and then the Conformance Rules of
each ``VXXX``, like the Conformance Rules of ISO/IEC 9075-2. A rule says what
conforming SQL language can't contain without the feature, so it's the
language that the flagger flags with that Feature ID.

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
