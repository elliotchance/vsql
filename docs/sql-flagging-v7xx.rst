.. vernacular: checked

V7XX: Data Types
================

.. contents::
   :local:
   :depth: 1

A data type that is not in the standard, or another name for one. Each ``VXXX``
is one type. See :doc:`sql-flagging` for how the language is flagged.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V701``
     - ``BOOLEAN`` (see :doc:`booleans`).

   * - ``V701-01``
     - ``BOOL`` as an alias for ``BOOLEAN``.

V701: BOOLEAN
-------------

``BOOL`` is another name for the ``BOOLEAN`` type, as it is in PostgreSQL and
MySQL. It is also flagged with T031, which is the ``BOOLEAN`` data type itself.

``BOOL`` is not a reserved word, so you can still use ``bool`` as the name of a
column, table or other object.

**Conformance Rules**

1. Without Feature V701-01, "``BOOL`` as an alias for ``BOOLEAN``", conforming
   SQL language shall not contain a ``<data type>`` that is ``BOOL``.

   .. code-block:: sql

      CREATE TABLE people (active BOOL);

   ``active BOOLEAN`` is the same in standard SQL.
