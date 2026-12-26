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

   * - ``V704``
     - Datetime types (see :doc:`dates-times`).

   * - ``V704-01``
     - ``DATETIME``, which is an alias for ``TIMESTAMP WITHOUT TIME ZONE``.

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

V704: Datetime Types
--------------------

MySQL and SQLite have a ``DATETIME`` type, which is a timestamp without a time
zone. vsql accepts it as another name for ``TIMESTAMP WITHOUT TIME ZONE``,
including the optional fractional seconds precision, such as ``DATETIME(3)``.

**Conformance Rules**

1. Without Feature V704-01, "``DATETIME``", conforming SQL language shall not
   contain a ``<data type>`` that is ``DATETIME`` or ``DATETIME(p)``.

   .. code-block:: sql

      CREATE TABLE events (at DATETIME(3));

   ``TIMESTAMP(3) WITHOUT TIME ZONE`` is the same in standard SQL.
