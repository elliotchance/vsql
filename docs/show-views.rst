.. vernacular: checked

SHOW VIEWS
==========

.. code-block:: text

  SHOW VIEWS [ IN <schema> ] [ LIKE <pattern> ]

``SHOW VIEWS`` gives the ``TABLE_NAME`` of each view of a schema. It is a query
of ``INFORMATION_SCHEMA.TABLES`` (see :doc:`information-schema`).

``SHOW VIEWS`` is a vsql extension, not standard SQL. For ``IN``, ``LIKE`` and
the other rules, see :doc:`show-tables`.

Its flag is ``V011-01``. The flag of ``LIKE`` is ``V011-02``, and of ``IN`` is
``V011-03``.

.. code-block:: sql

   CREATE TABLE t1 (x INT);
   CREATE VIEW v2 AS SELECT * FROM t1;
   CREATE VIEW v1 AS SELECT * FROM t1;

   SHOW VIEWS;
   -- TABLE_NAME: V1
   -- TABLE_NAME: V2
