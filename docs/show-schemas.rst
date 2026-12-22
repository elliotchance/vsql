.. vernacular: checked

SHOW SCHEMAS
============

.. code-block:: text

  SHOW SCHEMAS [ LIKE <pattern> ]

``SHOW SCHEMAS`` gives the ``SCHEMA_NAME`` of each schema of the current
catalog, also the ``INFORMATION_SCHEMA`` and ``VSQL`` schemas. It is a query of
``INFORMATION_SCHEMA.SCHEMATA`` (see :doc:`information-schema`). It cannot have
``IN``, because a schema is not in a schema.

``SHOW SCHEMAS`` is a vsql extension, not standard SQL. For ``LIKE`` and the
other rules, see :doc:`show-tables`.

Its flag is ``V008-01``, and the flag of ``LIKE`` is ``V008-02``.

.. code-block:: sql

   CREATE SCHEMA s1;

   SHOW SCHEMAS;
   -- SCHEMA_NAME: INFORMATION_SCHEMA
   -- SCHEMA_NAME: PUBLIC
   -- SCHEMA_NAME: S1
   -- SCHEMA_NAME: VSQL

   SHOW SCHEMAS LIKE 'p%';
   -- SCHEMA_NAME: PUBLIC
