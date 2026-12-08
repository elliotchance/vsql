SHOW VIEWS
==========

.. code-block:: text

  SHOW VIEWS [ IN <schema> ] [ LIKE <pattern> ]

``SHOW VIEWS`` returns the ``TABLE_NAME`` of each view of a schema. It's a
query of ``INFORMATION_SCHEMA.TABLES`` (see :doc:`information-schema`). For
``IN`` and ``LIKE``, see :doc:`show-tables`.

``SHOW VIEWS`` is a vsql extension, not standard SQL. It's a query, so it can
be prepared, and :doc:`explain` shows the plan of its query. Its rows are
sorted. The features of its query aren't flagged, because the statement doesn't
have the query in it. The options can be in any order, but each one only one
time.

It's flagged as ``V011-01``, ``LIKE`` as ``V011-02`` and ``IN`` as
``V011-03``.

.. code-block:: sql

   CREATE TABLE t1 (x INT);
   CREATE VIEW v2 AS SELECT * FROM t1;
   CREATE VIEW v1 AS SELECT * FROM t1;

   SHOW VIEWS;
   -- TABLE_NAME: V1
   -- TABLE_NAME: V2
