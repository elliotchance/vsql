V7XX: Data Types
================

.. contents::
   :local:
   :depth: 1

A data type that isn't in the standard, or another name for one. Each ``VXXX``
is one type or a group of aliases of the same kind. See :doc:`sql-flagging` for
how the language is flagged.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V701``
     - ``BOOLEAN`` (see :doc:`booleans`).

   * - ``V701-01``
     - ``BOOL`` as an alias for ``BOOLEAN``.

   * - ``V702``
     - Integer type aliases (see :doc:`data-types`).

   * - ``V702-01``
     - ``INT2`` as an alias for ``SMALLINT``.

   * - ``V702-02``
     - ``INT4`` as an alias for ``INTEGER``.

   * - ``V702-03``
     - ``INT8`` as an alias for ``BIGINT``.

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

V702: Integer Type Aliases
--------------------------

``INT2``, ``INT4`` and ``INT8`` are the names of ``SMALLINT``, ``INTEGER`` and
``BIGINT`` in PostgreSQL. They are the same type, so a column declared with one
of them is shown with the name of the standard type (such as in the
``INFORMATION_SCHEMA``). They are non-reserved words, so a column named
``int2`` is still a regular identifier.

**Conformance Rules**

1. Without Feature V702-01, "``INT2`` as an alias for ``SMALLINT``", conforming
   SQL language shall not contain a ``<data type>`` that is ``INT2``.

   .. code-block:: sql

      CREATE TABLE t (x INT2);

   ``CREATE TABLE t (x SMALLINT)`` is the same in standard SQL.

2. Without Feature V702-02, "``INT4`` as an alias for ``INTEGER``", conforming
   SQL language shall not contain a ``<data type>`` that is ``INT4``.

   .. code-block:: sql

      CREATE TABLE t (x INT4);

   ``CREATE TABLE t (x INTEGER)`` is the same in standard SQL.

3. Without Feature V702-03, "``INT8`` as an alias for ``BIGINT``", conforming
   SQL language shall not contain a ``<data type>`` that is ``INT8``.

   .. code-block:: sql

      CREATE TABLE t (x INT8);

   ``CREATE TABLE t (x BIGINT)`` is the same in standard SQL. ``BIGINT`` also
   needs Feature T071.
