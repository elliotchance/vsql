V5XX: PostgreSQL Compatibility
==============================

.. contents::
   :local:
   :depth: 1

The tables that PostgreSQL clients use to describe the database, and
``current_database()``. Only the connections of the clients of the server have
them (see :doc:`server`). The types and the other functions that PostgreSQL
clients use are in the extension ``pg`` (see :doc:`set-extensions`). vsql does
not flag them, the same as those of all other extensions.

Each ``VXXX`` is the section of the PostgreSQL docs that has them. See
:doc:`sql-flagging` for how the language is flagged.

``vsql server`` removes ``pg_catalog.`` before a name, so
``pg_catalog.pg_class`` is flagged the same as ``pg_class``. The connection can
already have a table with the same name, or its own ``current_database()``. Then
the server does not replace it, and vsql does not flag it.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V501``
     - Session Information Functions.

   * - ``V501-01``
     - ``current_database()``.

   * - ``V502``
     - System Catalogs.

   * - ``V502-01``
     - ``pg_aggregate``.

   * - ``V502-02``
     - ``pg_am``.

   * - ``V502-03``
     - ``pg_attrdef``.

   * - ``V502-04``
     - ``pg_attribute``.

   * - ``V502-05``
     - ``pg_class``.

   * - ``V502-06``
     - ``pg_collation``.

   * - ``V502-07``
     - ``pg_constraint``.

   * - ``V502-08``
     - ``pg_conversion``.

   * - ``V502-09``
     - ``pg_database``.

   * - ``V502-10``
     - ``pg_default_acl``.

   * - ``V502-11``
     - ``pg_depend``.

   * - ``V502-12``
     - ``pg_description``.

   * - ``V502-13``
     - ``pg_enum``.

   * - ``V502-14``
     - ``pg_event_trigger``.

   * - ``V502-15``
     - ``pg_extension``.

   * - ``V502-16``
     - ``pg_foreign_data_wrapper``.

   * - ``V502-17``
     - ``pg_foreign_server``.

   * - ``V502-18``
     - ``pg_index``.

   * - ``V502-19``
     - ``pg_inherits``.

   * - ``V502-20``
     - ``pg_language``.

   * - ``V502-21``
     - ``pg_namespace``.

   * - ``V502-22``
     - ``pg_proc``.

   * - ``V502-23``
     - ``pg_rewrite``.

   * - ``V502-24``
     - ``pg_shdescription``.

   * - ``V502-25``
     - ``pg_tablespace``.

   * - ``V502-26``
     - ``pg_trigger``.

   * - ``V502-27``
     - ``pg_type``.

   * - ``V503``
     - System Views.

   * - ``V503-01``
     - ``pg_available_extensions``.

   * - ``V503-02``
     - ``pg_roles``.

   * - ``V503-03``
     - ``pg_settings``.

   * - ``V504``
     - Statistics.

   * - ``V504-02``
     - ``pg_statio_user_tables``.

V501: Session Information Functions
-----------------------------------

A function of "Session Information Functions" in PostgreSQL's docs. vsql flags a
``<routine invocation>`` when it resolves to this function.

**Conformance Rules**

1. Without Feature V501-01, "``current_database()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``current_database``.

   .. code-block:: sql

      VALUES current_database();

V502: System Catalogs
---------------------

The tables of the "System Catalogs" chapter of PostgreSQL's docs. vsql flags a
``<table reference>`` when its ``<table name>`` resolves to one of these tables.
They are virtual tables in the default schema.

**Conformance Rules**

1. Without Feature V502-01, "``pg_aggregate``", conforming SQL language shall
   not contain a ``<table reference>`` that resolves to ``pg_aggregate``.

   .. code-block:: sql

      SELECT * FROM pg_aggregate;

2. Without Feature V502-02, "``pg_am``", conforming SQL language shall not
   contain a ``<table reference>`` that resolves to ``pg_am``.

   .. code-block:: sql

      SELECT * FROM pg_am;

3. Without Feature V502-03, "``pg_attrdef``", conforming SQL language shall not
   contain a ``<table reference>`` that resolves to ``pg_attrdef``.

   .. code-block:: sql

      SELECT * FROM pg_attrdef;

4. Without Feature V502-04, "``pg_attribute``", conforming SQL language shall
   not contain a ``<table reference>`` that resolves to ``pg_attribute``.

   .. code-block:: sql

      SELECT * FROM pg_attribute;

5. Without Feature V502-05, "``pg_class``", conforming SQL language shall not
   contain a ``<table reference>`` that resolves to ``pg_class``.

   .. code-block:: sql

      SELECT * FROM pg_class;

6. Without Feature V502-06, "``pg_collation``", conforming SQL language shall
   not contain a ``<table reference>`` that resolves to ``pg_collation``.

   .. code-block:: sql

      SELECT * FROM pg_collation;

7. Without Feature V502-07, "``pg_constraint``", conforming SQL language shall
   not contain a ``<table reference>`` that resolves to ``pg_constraint``.

   .. code-block:: sql

      SELECT * FROM pg_constraint;

8. Without Feature V502-08, "``pg_conversion``", conforming SQL language shall
   not contain a ``<table reference>`` that resolves to ``pg_conversion``.

   .. code-block:: sql

      SELECT * FROM pg_conversion;

9. Without Feature V502-09, "``pg_database``", conforming SQL language shall not
   contain a ``<table reference>`` that resolves to ``pg_database``.

   .. code-block:: sql

      SELECT * FROM pg_database;

10. Without Feature V502-10, "``pg_default_acl``", conforming SQL language shall
    not contain a ``<table reference>`` that resolves to ``pg_default_acl``.

    .. code-block:: sql

       SELECT * FROM pg_default_acl;

11. Without Feature V502-11, "``pg_depend``", conforming SQL language shall not
    contain a ``<table reference>`` that resolves to ``pg_depend``.

    .. code-block:: sql

       SELECT * FROM pg_depend;

12. Without Feature V502-12, "``pg_description``", conforming SQL language shall
    not contain a ``<table reference>`` that resolves to ``pg_description``.

    .. code-block:: sql

       SELECT * FROM pg_description;

13. Without Feature V502-13, "``pg_enum``", conforming SQL language shall not
    contain a ``<table reference>`` that resolves to ``pg_enum``.

    .. code-block:: sql

       SELECT * FROM pg_enum;

14. Without Feature V502-14, "``pg_event_trigger``", conforming SQL language
    shall not contain a ``<table reference>`` that resolves to
    ``pg_event_trigger``.

    .. code-block:: sql

       SELECT * FROM pg_event_trigger;

15. Without Feature V502-15, "``pg_extension``", conforming SQL language shall
    not contain a ``<table reference>`` that resolves to ``pg_extension``.

    .. code-block:: sql

       SELECT * FROM pg_extension;

16. Without Feature V502-16, "``pg_foreign_data_wrapper``", conforming SQL
    language shall not contain a ``<table reference>`` that resolves to
    ``pg_foreign_data_wrapper``.

    .. code-block:: sql

       SELECT * FROM pg_foreign_data_wrapper;

17. Without Feature V502-17, "``pg_foreign_server``", conforming SQL language
    shall not contain a ``<table reference>`` that resolves to
    ``pg_foreign_server``.

    .. code-block:: sql

       SELECT * FROM pg_foreign_server;

18. Without Feature V502-18, "``pg_index``", conforming SQL language shall not
    contain a ``<table reference>`` that resolves to ``pg_index``.

    .. code-block:: sql

       SELECT * FROM pg_index;

19. Without Feature V502-19, "``pg_inherits``", conforming SQL language shall
    not contain a ``<table reference>`` that resolves to ``pg_inherits``.

    .. code-block:: sql

       SELECT * FROM pg_inherits;

20. Without Feature V502-20, "``pg_language``", conforming SQL language shall
    not contain a ``<table reference>`` that resolves to ``pg_language``.

    .. code-block:: sql

       SELECT * FROM pg_language;

21. Without Feature V502-21, "``pg_namespace``", conforming SQL language shall
    not contain a ``<table reference>`` that resolves to ``pg_namespace``.

    .. code-block:: sql

       SELECT * FROM pg_namespace;

22. Without Feature V502-22, "``pg_proc``", conforming SQL language shall not
    contain a ``<table reference>`` that resolves to ``pg_proc``.

    .. code-block:: sql

       SELECT * FROM pg_proc;

23. Without Feature V502-23, "``pg_rewrite``", conforming SQL language shall not
    contain a ``<table reference>`` that resolves to ``pg_rewrite``.

    .. code-block:: sql

       SELECT * FROM pg_rewrite;

24. Without Feature V502-24, "``pg_shdescription``", conforming SQL language
    shall not contain a ``<table reference>`` that resolves to
    ``pg_shdescription``.

    .. code-block:: sql

       SELECT * FROM pg_shdescription;

25. Without Feature V502-25, "``pg_tablespace``", conforming SQL language shall
    not contain a ``<table reference>`` that resolves to ``pg_tablespace``.

    .. code-block:: sql

       SELECT * FROM pg_tablespace;

26. Without Feature V502-26, "``pg_trigger``", conforming SQL language shall not
    contain a ``<table reference>`` that resolves to ``pg_trigger``.

    .. code-block:: sql

       SELECT * FROM pg_trigger;

27. Without Feature V502-27, "``pg_type``", conforming SQL language shall not
    contain a ``<table reference>`` that resolves to ``pg_type``.

    .. code-block:: sql

       SELECT * FROM pg_type;

V503: System Views
------------------

The views of the "System Views" chapter of PostgreSQL's docs. vsql flags a
``<table reference>`` when its ``<table name>`` resolves to one of these views.
They are virtual tables in the default schema.

**Conformance Rules**

1. Without Feature V503-01, "``pg_available_extensions``", conforming SQL
   language shall not contain a ``<table reference>`` that resolves to
   ``pg_available_extensions``.

   .. code-block:: sql

      SELECT * FROM pg_available_extensions;

2. Without Feature V503-02, "``pg_roles``", conforming SQL language shall not
   contain a ``<table reference>`` that resolves to ``pg_roles``.

   .. code-block:: sql

      SELECT * FROM pg_roles;

3. Without Feature V503-03, "``pg_settings``", conforming SQL language shall
   not contain a ``<table reference>`` that resolves to ``pg_settings``.

   .. code-block:: sql

      SELECT * FROM pg_settings;

V504: Statistics
----------------

The views of the cumulative statistics system, in the "Monitoring Database
Activity" chapter of PostgreSQL's docs. A view is flagged like a table of
V502.

**Conformance Rules**

1. Without Feature V504-02, "``pg_statio_user_tables``", conforming SQL language
   shall not contain a ``<table reference>`` that resolves to
   ``pg_statio_user_tables``.

   .. code-block:: sql

      SELECT * FROM pg_statio_user_tables;
