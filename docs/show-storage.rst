SHOW STORAGE
============

.. code-block:: text

  SHOW STORAGE [ FOR { ALL | <kind> [ { , <kind> }... ] } ]
    [ IN { CURRENT_SCHEMA | <schema name> } ] [ LIKE <pattern> ]
    [ ORDER BY <sort key> [ { , <sort key> }... ] ]

  SHOW STORAGE FOR CATALOG

  <kind> ::= TABLES | INDEXES | LARGE OBJECTS

  <sort key> ::= <column> [ ASC | DESC ]

``SHOW STORAGE`` is a vsql extension, not standard SQL. It does a ``VACUUM
ANALYZE`` of the schema (see :doc:`vacuum`), and returns a row for each table
and index, ordered by ``OBJECT_NAME`` and then ``OBJECT_TYPE`` (unless there's
an ``ORDER BY``). The options can be in any order, and each one can only be
there one time:

- ``FOR`` only returns the kinds of object in its list, such as ``FOR TABLES,
  LARGE OBJECTS``. Each kind can only be in the list one time. ``LARGE
  OBJECTS`` are the large values of each table that has any. Without ``FOR``
  (or with ``ALL``), it returns all three kinds.
- ``IN`` and ``LIKE`` are the same as for the other names (see
  :doc:`show-tables`).
- ``ORDER BY`` sorts the rows by the columns in its list (see the columns
  below). It isn't the ``ORDER BY`` of a query: it can only have the names of
  the columns, not expressions, and each column can only be in the list one
  time. Each column is sorted ``ASC`` (from the smallest, the default) or
  ``DESC`` (from the largest). ``TOTAL_SIZE`` and ``RECLAIMABLE`` are sorted by
  their bytes, so ``2 kB`` is after ``512 B``. A ``NULL`` ``ESTIMATED_ROWS`` or
  ``UTILIZATION`` is before any other value for ``ASC``, and after them for
  ``DESC``. The rows that have the same values are then ordered by
  ``OBJECT_NAME`` and ``OBJECT_TYPE``.

``FOR CATALOG`` returns only one row, for the whole current catalog (its file,
see :doc:`catalogs-and-schemas`). Its ``OBJECT_NAME`` is the name of the
catalog, and its ``OBJECT_TYPE`` is ``CATALOG``. It analyzes the whole catalog,
not only one schema. The catalog isn't a table or index, so no other ``FOR``
(not even ``ALL``) returns it, and ``FOR CATALOG`` can't have any other
options (not even ``ORDER BY``).

.. list-table::
   :header-rows: 1

   * - Column
     - Description

   * - ``OBJECT_NAME``, ``OBJECT_TYPE``
     - The table or index, and ``TABLE``, ``INDEX`` or ``LARGE OBJECTS`` (the
       large values of a table). Or the catalog and ``CATALOG``.

   * - ``ESTIMATED_ROWS``
     - The rows of a table, or the entries of an index (``VERSIONS`` minus
       ``EXPIRED_VERSIONS``, see :doc:`vacuum`). It's an estimate, because a
       transaction that hasn't committed changes it: its new rows are
       counted, and the rows that it deleted are still counted. ``NULL`` for
       ``LARGE OBJECTS`` and ``CATALOG``. To get the exact number of rows that
       a transaction can see, use ``SELECT COUNT(*)``.

   * - ``TOTAL_SIZE``
     - The size of the pages of the object (see ``FORMAT_SIZE``).

   * - ``UTILIZATION``
     - How much of the pages has data, from ``0`` to ``1`` (to 3 decimal
       places). It's ``NULL`` for an object without pages. A small object can
       share a page with another one, which the page is counted for, so it can
       also be more than ``1``.

   * - ``RECLAIMABLE``
     - The size that ``VACUUM`` (``COMPACT``) can remove from the object.

It reads every page of the schema (or catalog), so it can be slow for a large
file. It doesn't change ``VSQL.LAST_VACUUM_ANALYZE``. ``SHOW STORAGE`` isn't a
query, so it can't be explained. Each kind of object is flagged as its own
extension: ``TABLES`` as ``V006-01``, ``INDEXES`` as ``V006-02``,
``LARGE OBJECTS`` as ``V006-03`` and ``CATALOG`` as ``V006-04``. ``ALL`` (or no
``FOR``) is flagged as all three kinds that it returns. ``LIKE`` is flagged as
``V006-05``, ``IN`` as ``V006-06`` and ``ORDER BY`` as ``V006-07``.

.. code-block:: sql

   SHOW STORAGE FOR TABLES;
   -- OBJECT_NAME: ALBUMS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 54210 TOTAL_SIZE: 9 MB UTILIZATION: 0.902 RECLAIMABLE: 1.2 MB
   -- OBJECT_NAME: ARTISTS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 312 TOTAL_SIZE: 41 kB UTILIZATION: 0.713 RECLAIMABLE: 0 B

   SHOW STORAGE FOR TABLES ORDER BY utilization;
   -- OBJECT_NAME: ARTISTS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 312 TOTAL_SIZE: 41 kB UTILIZATION: 0.713 RECLAIMABLE: 0 B
   -- OBJECT_NAME: ALBUMS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 54210 TOTAL_SIZE: 9 MB UTILIZATION: 0.902 RECLAIMABLE: 1.2 MB
