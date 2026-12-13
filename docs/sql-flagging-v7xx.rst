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

   * - ``V705``
     - Time zone type aliases (see :doc:`dates-times`).

   * - ``V705-01``
     - ``TIMESTAMPTZ``, which is an alias for ``TIMESTAMP WITH TIME ZONE``.

   * - ``V705-02``
     - ``TIMETZ``, which is an alias for ``TIME WITH TIME ZONE``.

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

V705: Time Zone Type Aliases
----------------------------

PostgreSQL has ``TIMESTAMPTZ`` and ``TIMETZ`` types, which are a timestamp with
a time zone and a time with a time zone. vsql accepts them as other names for
``TIMESTAMP WITH TIME ZONE`` and ``TIME WITH TIME ZONE``, including the optional
fractional seconds precision, such as ``TIMESTAMPTZ(3)`` and ``TIMETZ(2)``.

**Conformance Rules**

1. Without Feature V705-01, "``TIMESTAMPTZ``", conforming SQL language shall not
   contain a ``<data type>`` that is ``TIMESTAMPTZ`` or ``TIMESTAMPTZ(p)``.

   .. code-block:: sql

      CREATE TABLE events (at TIMESTAMPTZ(3));

   ``TIMESTAMP(3) WITH TIME ZONE`` is the same in standard SQL.

2. Without Feature V705-02, "``TIMETZ``", conforming SQL language shall not
   contain a ``<data type>`` that is ``TIMETZ`` or ``TIMETZ(p)``.

   .. code-block:: sql

      CREATE TABLE events (at TIMETZ(2));

   ``TIME(2) WITH TIME ZONE`` is the same in standard SQL.
