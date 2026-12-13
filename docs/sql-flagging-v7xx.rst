V7XX: Data Types
================

.. contents::
   :local:
   :depth: 1

A data type that isn't in the standard, or another name for one. Each ``VXXX``
is one type. See :doc:`sql-flagging` for how the language is flagged.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V701``
     - ``BOOLEAN`` (see :doc:`booleans`).

   * - ``V701-01``
     - ``BOOL`` as an alias for ``BOOLEAN``.

   * - ``V703``
     - Aliases of the approximate numeric types (see :doc:`numbers`).

   * - ``V703-01``
     - ``FLOAT4`` is ``REAL``.

   * - ``V703-02``
     - ``FLOAT8`` is ``DOUBLE PRECISION``.

   * - ``V703-03``
     - ``DOUBLE`` is ``DOUBLE PRECISION``.

V701: BOOLEAN
-------------

``BOOL`` is another name for the ``BOOLEAN`` type, as it is in PostgreSQL and
MySQL. It's also flagged with T031, which is the ``BOOLEAN`` data type itself.

``BOOL`` is not a reserved word, so a column, table or other object can still
be named ``bool``.

**Conformance Rules**

1. Without Feature V701-01, "``BOOL`` as an alias for ``BOOLEAN``", conforming
   SQL language shall not contain a ``<data type>`` that is ``BOOL``.

   .. code-block:: sql

      CREATE TABLE people (active BOOL);

   ``active BOOLEAN`` is the same in standard SQL.

V703: Approximate Numeric Type Aliases
--------------------------------------

The short names of the approximate numeric types that PostgreSQL and others
also have (see :doc:`numbers`), which are not in the standard. ``DOUBLE
PRECISION`` with both words is standard SQL, so it's not flagged.

FLOAT4 and FLOAT8 are not reserved words, so they can still be names, such as a
column name (see :doc:`keywords`). DOUBLE is a reserved word, since ``DOUBLE
PRECISION`` is standard SQL.

**Conformance Rules**

1. Without Feature V703-01, "``FLOAT4`` is ``REAL``", conforming SQL language
   shall not contain ``FLOAT4`` as a data type.

   .. code-block:: sql

      CREATE TABLE t (x FLOAT4);

2. Without Feature V703-02, "``FLOAT8`` is ``DOUBLE PRECISION``", conforming SQL
   language shall not contain ``FLOAT8`` as a data type.

   .. code-block:: sql

      CREATE TABLE t (x FLOAT8);

3. Without Feature V703-03, "``DOUBLE`` is ``DOUBLE PRECISION``", conforming SQL
   language shall not contain ``DOUBLE`` as a data type, unless it is followed
   by ``PRECISION``.

   .. code-block:: sql

      CREATE TABLE t (x DOUBLE);
