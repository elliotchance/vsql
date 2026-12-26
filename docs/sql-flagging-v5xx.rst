.. vernacular: checked

V5XX: PostgreSQL Compatibility
==============================

.. contents::
   :local:
   :depth: 1

The functions and tables that PostgreSQL clients use, such as to describe the
database. Only the connections of the clients of the server have them (see
:doc:`server`). Thus, SQL language with them cannot run on another connection.
Each ``VXXX`` is the section of the PostgreSQL docs that has them. See
:doc:`sql-flagging` for how the language is flagged.

``vsql server`` removes ``pg_catalog.`` before a name, so
``pg_catalog.pg_class`` and ``pg_catalog.version()`` are flagged the same as
``pg_class`` and ``version()``. The connection can already have a table with
the same name, or a function with the same name and parameters. Then the server
does not replace it, and vsql does not flag it.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V501``
     - Session Information Functions.

   * - ``V501-01``
     - ``current_database()``.

   * - ``V501-02``
     - ``version()``.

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

   * - ``V504-01``
     - ``pg_stat_get_numscans()``.

   * - ``V504-02``
     - ``pg_statio_user_tables``.

   * - ``V505``
     - System Catalog Information Functions.

   * - ``V505-01``
     - ``format_type()``.

   * - ``V505-02``
     - ``pg_encoding_to_char()``.

   * - ``V505-03``
     - ``pg_get_constraintdef()``.

   * - ``V505-04``
     - ``pg_get_expr()``.

   * - ``V505-05``
     - ``pg_get_function_identity_arguments()``.

   * - ``V505-06``
     - ``pg_get_indexdef()``.

   * - ``V505-07``
     - ``pg_get_ruledef()``.

   * - ``V505-08``
     - ``pg_get_userbyid()``.

   * - ``V505-09``
     - ``pg_tablespace_location()``.

   * - ``V506``
     - Comment Information Functions.

   * - ``V506-01``
     - ``obj_description()``.

   * - ``V506-02``
     - ``shobj_description()``.

   * - ``V507``
     - Configuration Settings Functions.

   * - ``V507-01``
     - ``current_setting()``.

   * - ``V508``
     - Database Object Size Functions.

   * - ``V508-01``
     - ``pg_database_size()``.

   * - ``V508-02``
     - ``pg_indexes_size()``.

   * - ``V508-03``
     - ``pg_relation_size()``.

   * - ``V508-04``
     - ``pg_table_size()``.

   * - ``V508-05``
     - ``pg_total_relation_size()``.

V501: Session Information Functions
-----------------------------------

The functions of "Session Information Functions" in PostgreSQL's docs. vsql
flags a ``<routine invocation>`` when it resolves to one of these functions.

**Conformance Rules**

1. Without Feature V501-01, "``current_database()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``current_database``.

   .. code-block:: sql

      VALUES current_database();

2. Without Feature V501-02, "``version()``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``version``.

   .. code-block:: sql

      VALUES version();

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

The views and functions of the cumulative statistics system, in the "Monitoring
Database Activity" chapter of PostgreSQL's docs. A view is flagged like a table
of V502, and a function like a function of V501. PostgreSQL does not document
``pg_stat_get_numscans``, but it uses it for the ``seq_scan`` column of
``pg_stat_user_tables``.

**Conformance Rules**

1. Without Feature V504-01, "``pg_stat_get_numscans()``", conforming SQL
   language shall not contain a ``<routine invocation>`` of
   ``pg_stat_get_numscans``.

   .. code-block:: sql

      VALUES pg_stat_get_numscans(1);

2. Without Feature V504-02, "``pg_statio_user_tables``", conforming SQL language
   shall not contain a ``<table reference>`` that resolves to
   ``pg_statio_user_tables``.

   .. code-block:: sql

      SELECT * FROM pg_statio_user_tables;

V505: System Catalog Information Functions
------------------------------------------

The functions of "System Catalog Information Functions" in PostgreSQL's docs.
PostgreSQL does not document ``pg_encoding_to_char``, but ``psql`` uses it to
show the encoding of a database. vsql flags a ``<routine invocation>`` when it
resolves to one of these functions.

**Conformance Rules**

1. Without Feature V505-01, "``format_type()``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``format_type``.

   .. code-block:: sql

      VALUES format_type(23, -1);

2. Without Feature V505-02, "``pg_encoding_to_char()``", conforming SQL
   language shall not contain a ``<routine invocation>`` of
   ``pg_encoding_to_char``.

   .. code-block:: sql

      VALUES pg_encoding_to_char(6);

3. Without Feature V505-03, "``pg_get_constraintdef()``", conforming SQL
   language shall not contain a ``<routine invocation>`` of
   ``pg_get_constraintdef``.

   .. code-block:: sql

      VALUES pg_get_constraintdef(1);

   It is the same with a second argument, such as
   ``pg_get_constraintdef(1, TRUE)``.

4. Without Feature V505-04, "``pg_get_expr()``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``pg_get_expr``.

   .. code-block:: sql

      VALUES pg_get_expr('x', 1);

   It is the same with a third argument, such as
   ``pg_get_expr('x', 1, TRUE)``.

5. Without Feature V505-05, "``pg_get_function_identity_arguments()``",
   conforming SQL language shall not contain a ``<routine invocation>`` of
   ``pg_get_function_identity_arguments``.

   .. code-block:: sql

      VALUES pg_get_function_identity_arguments(0);

6. Without Feature V505-06, "``pg_get_indexdef()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``pg_get_indexdef``.

   .. code-block:: sql

      VALUES pg_get_indexdef(1, 0, TRUE);

7. Without Feature V505-07, "``pg_get_ruledef()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``pg_get_ruledef``.

   .. code-block:: sql

      VALUES pg_get_ruledef(1);

8. Without Feature V505-08, "``pg_get_userbyid()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``pg_get_userbyid``.

   .. code-block:: sql

      VALUES pg_get_userbyid(10);

9. Without Feature V505-09, "``pg_tablespace_location()``", conforming SQL
   language shall not contain a ``<routine invocation>`` of
   ``pg_tablespace_location``.

   .. code-block:: sql

      VALUES pg_tablespace_location(1663);

V506: Comment Information Functions
-----------------------------------

The functions of "Comment Information Functions" in PostgreSQL's docs. vsql
flags a ``<routine invocation>`` when it resolves to one of these functions.

**Conformance Rules**

1. Without Feature V506-01, "``obj_description()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``obj_description``.

   .. code-block:: sql

      VALUES obj_description(1, 'pg_class');

2. Without Feature V506-02, "``shobj_description()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``shobj_description``.

   .. code-block:: sql

      VALUES shobj_description(1, 'pg_database');

V507: Configuration Settings Functions
--------------------------------------

The functions of "Configuration Settings Functions" in PostgreSQL's docs. vsql
flags a ``<routine invocation>`` when it resolves to one of these functions.

**Conformance Rules**

1. Without Feature V507-01, "``current_setting()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``current_setting``.

   .. code-block:: sql

      VALUES current_setting('server_version_num');

V508: Database Object Size Functions
------------------------------------

The functions of "Database Object Size Functions" in PostgreSQL's docs. vsql
flags a ``<routine invocation>`` when it resolves to one of these functions.

**Conformance Rules**

1. Without Feature V508-01, "``pg_database_size()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``pg_database_size``.

   .. code-block:: sql

      VALUES pg_database_size(1);

2. Without Feature V508-02, "``pg_indexes_size()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``pg_indexes_size``.

   .. code-block:: sql

      VALUES pg_indexes_size(1);

3. Without Feature V508-03, "``pg_relation_size()``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``pg_relation_size``.

   .. code-block:: sql

      VALUES pg_relation_size(1);

4. Without Feature V508-04, "``pg_table_size()``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``pg_table_size``.

   .. code-block:: sql

      VALUES pg_table_size(1);

5. Without Feature V508-05, "``pg_total_relation_size()``", conforming SQL
   language shall not contain a ``<routine invocation>`` of
   ``pg_total_relation_size``.

   .. code-block:: sql

      VALUES pg_total_relation_size(1);
