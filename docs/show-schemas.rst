SHOW SCHEMAS
============

.. code-block:: text

  SHOW SCHEMAS [ LIKE <pattern> ]

``SHOW SCHEMAS`` returns the ``SCHEMA_NAME`` of each schema of the current
catalog, also the ``INFORMATION_SCHEMA`` and ``VSQL`` schemas. It's a query of
``INFORMATION_SCHEMA.SCHEMATA`` (see :doc:`information-schema`). For ``LIKE``,
see :doc:`show-tables`. It can't have ``IN``, because a schema isn't in a
schema.

``SHOW SCHEMAS`` is a vsql extension, not standard SQL. It's a query, so it can
be prepared, and :doc:`explain` shows the plan of its query. Its rows are
sorted. The features of its query aren't flagged, because the statement doesn't
have the query in it.

It's flagged as ``V008-01``, and ``LIKE`` as ``V008-02``.

.. code-block:: sql

   CREATE SCHEMA s1;

   SHOW SCHEMAS;
   -- SCHEMA_NAME: INFORMATION_SCHEMA
   -- SCHEMA_NAME: PUBLIC
   -- SCHEMA_NAME: S1
   -- SCHEMA_NAME: VSQL

   SHOW SCHEMAS LIKE 'p%';
   -- SCHEMA_NAME: PUBLIC
