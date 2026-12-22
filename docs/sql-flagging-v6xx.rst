.. vernacular: checked

V6XX: Objects of the Database
=============================

.. contents::
   :local:
   :depth: 1

An object in the database that is not in the standard, such as a view of the
``VSQL`` schema. Also, a change to an object of the standard, such as a new
view of ``INFORMATION_SCHEMA``. Each ``VXXX`` is the objects of one subject,
such as the views of ``VACUUM``. See :doc:`sql-flagging` for how the language is
flagged.

A view of the ``VSQL`` schema (see :doc:`vsql-schema`) is flagged when a
``<table reference>`` references it, at catalog lookup. It is not flagged when a
statement changes it, such as a ``VACUUM`` that changes ``VSQL.LAST_VACUUM``.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V601``
     - The views of the functions in the ``VSQL`` schema (see
       :doc:`vsql-schema`).

   * - ``V601-01``
     - ``VSQL.FUNCTIONS``.

   * - ``V601-02``
     - ``VSQL.FUNCTION_PARAMETERS``.

   * - ``V602``
     - The views of ``VACUUM`` in the ``VSQL`` schema (see :doc:`vacuum`).

   * - ``V602-01``
     - ``VSQL.LAST_VACUUM``.

   * - ``V602-02``
     - ``VSQL.LAST_VACUUM_ANALYZE``.

   * - ``V603``
     - The views of ``EXPLAIN`` in the ``VSQL`` schema (see
       :ref:`explain:After a Statement Runs`).

   * - ``V603-01``
     - ``VSQL.LAST_EXPLAIN``.

   * - ``V603-02``
     - ``VSQL.OPTIMIZATIONS``.

   * - ``V604``
     - The views of the costs in the ``VSQL`` schema (see :doc:`set-costs`).

   * - ``V604-01``
     - ``VSQL.COSTS``.

   * - ``V604-02``
     - ``VSQL.LAST_CALIBRATION``.

   * - ``V605``
     - The view of the extensions in the ``VSQL`` schema (see
       :doc:`show-extensions`).

   * - ``V605-01``
     - ``VSQL.EXTENSIONS``.

   * - ``V606``
     - The views of the properties of the objects in the ``VSQL`` schema (see
       :doc:`vsql-schema`).

   * - ``V606-01``
     - ``VSQL.OBJECT_PROPERTIES``.

   * - ``V606-02``
     - ``VSQL.OBJECT_PROPERTY_TYPES``.

V601: Functions
---------------

The views of the functions that can be called, and their parameters (see
:doc:`vsql-schema`). ``SHOW FUNCTIONS`` reads ``VSQL.FUNCTIONS``, but it is
flagged only with V007 (see :doc:`sql-flagging-v0xx`).

**Conformance Rules**

1. Without Feature V601-01, "``VSQL.FUNCTIONS``", conforming SQL language shall
   not contain a ``<table reference>`` that references the view
   ``VSQL.FUNCTIONS``.

   .. code-block:: sql

      SELECT * FROM vsql.functions WHERE routine_name = 'GCD';

2. Without Feature V601-02, "``VSQL.FUNCTION_PARAMETERS``", conforming SQL
   language shall not contain a ``<table reference>`` that references the view
   ``VSQL.FUNCTION_PARAMETERS``.

   .. code-block:: sql

      SELECT * FROM vsql.function_parameters WHERE specific_name = 'GCD_1';

   The name ``FUNCTION_PARAMETERS`` is longer than 18 characters, so it is also
   flagged with F391.

V602: VACUUM
------------

The views of the results of the last ``VACUUM`` and ``VACUUM ANALYZE`` (see
:doc:`vacuum`). The ``VACUUM`` statement is flagged with V004 (see
:doc:`sql-flagging-v0xx`).

**Conformance Rules**

1. Without Feature V602-01, "``VSQL.LAST_VACUUM``", conforming SQL language
   shall not contain a ``<table reference>`` that references the view
   ``VSQL.LAST_VACUUM``.

   .. code-block:: sql

      SELECT * FROM vsql.last_vacuum;

2. Without Feature V602-02, "``VSQL.LAST_VACUUM_ANALYZE``", conforming SQL
   language shall not contain a ``<table reference>`` that references the view
   ``VSQL.LAST_VACUUM_ANALYZE``.

   .. code-block:: sql

      SELECT * FROM vsql.last_vacuum_analyze;

   The name ``LAST_VACUUM_ANALYZE`` is longer than 18 characters, so it is also
   flagged with F391.

V603: EXPLAIN
-------------

The view of the plan of the last statement that planned a query, with what
occurred when each step ran (see :ref:`explain:After a Statement Runs`). Also,
the view of the codes of the query optimizations (see
:doc:`query-optimizations`). The ``EXPLAIN`` statement is flagged with V001,
``SHOW EXPLAIN`` with V015 and ``SHOW OPTIMIZATIONS`` with V016 (see
:doc:`sql-flagging-v0xx`).

**Conformance Rules**

1. Without Feature V603-01, "``VSQL.LAST_EXPLAIN``", conforming SQL language
   shall not contain a ``<table reference>`` that references the view
   ``VSQL.LAST_EXPLAIN``.

   .. code-block:: sql

      SELECT step, description, actual_rows FROM vsql.last_explain;

2. Without Feature V603-02, "``VSQL.OPTIMIZATIONS``", conforming SQL language
   shall not contain a ``<table reference>`` that references the view
   ``VSQL.OPTIMIZATIONS``.

   .. code-block:: sql

      SELECT code, description FROM vsql.optimizations;

V604: Costs
-----------

The views of the weights of the costs of the catalog, and of the last
calibration (see :doc:`set-costs`). ``SET COSTS`` is flagged with V018, and
``SHOW COSTS`` with V019 (see :doc:`sql-flagging-v0xx`).

**Conformance Rules**

1. Without Feature V604-01, "``VSQL.COSTS``", conforming SQL language shall not
   contain a ``<table reference>`` that references the view ``VSQL.COSTS``.

   .. code-block:: sql

      SELECT name, weight FROM vsql.costs;

2. Without Feature V604-02, "``VSQL.LAST_CALIBRATION``", conforming SQL
   language shall not contain a ``<table reference>`` that references the view
   ``VSQL.LAST_CALIBRATION``.

   .. code-block:: sql

      SELECT * FROM vsql.last_calibration;

V605: Extensions
----------------

The view of the extensions that are active on the connection (see
:doc:`show-extensions`). ``SHOW EXTENSIONS`` is flagged with V021 (see
:doc:`sql-flagging-v0xx`).

**Conformance Rules**

1. Without Feature V605-01, "``VSQL.EXTENSIONS``", conforming SQL language
   shall not contain a ``<table reference>`` that references the view
   ``VSQL.EXTENSIONS``.

   .. code-block:: sql

      SELECT name, version FROM vsql.extensions;

V606: Object Properties
-----------------------

The views of the properties of the objects of the catalog, such as when a
function was created (see :doc:`vsql-schema`).

**Conformance Rules**

1. Without Feature V606-01, "``VSQL.OBJECT_PROPERTIES``", conforming SQL
   language shall not contain a ``<table reference>`` that references the view
   ``VSQL.OBJECT_PROPERTIES``.

   .. code-block:: sql

      SELECT object_name, property_name, timestamp_value FROM vsql.object_properties;

2. Without Feature V606-02, "``VSQL.OBJECT_PROPERTY_TYPES``", conforming SQL
   language shall not contain a ``<table reference>`` that references the view
   ``VSQL.OBJECT_PROPERTY_TYPES``.

   .. code-block:: sql

      SELECT * FROM vsql.object_property_types;
