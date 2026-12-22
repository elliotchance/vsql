.. vernacular: checked

SHOW STORAGE
============

.. code-block:: text

  SHOW STORAGE [ FOR { ALL | <kind> [ { , <kind> }... ] } ]
    [ IN { CURRENT_SCHEMA | <schema name> } ] [ LIKE <pattern> ]
    [ ORDER BY <sort key> [ { , <sort key> }... ] ]

  SHOW STORAGE FOR CATALOG

  <kind> ::= TABLES | INDEXES | LARGE OBJECTS

  <sort key> ::= <column> [ ASC | DESC ]

``SHOW STORAGE`` is a vsql extension, not standard SQL. It does a
``VACUUM ANALYZE`` of the schema (see :doc:`vacuum`). Then, it gives a row for
each table and index, in the sequence of ``OBJECT_NAME`` and then
``OBJECT_TYPE`` (if there is no ``ORDER BY``). The options can be in any
sequence, but each option only one time:

.. list-table::
  :header-rows: 1

  * - Option
    - Result

  * - ``FOR``
    - Only the types of object in its list, such as
      ``FOR TABLES, LARGE OBJECTS``. Each type can be in the list only one
      time. ``LARGE OBJECTS`` are the large values of each table that has
      them. Without ``FOR`` (or with ``ALL``), the result has the three types.

  * - ``IN``, ``LIKE``
    - The same as for the other names (see :doc:`show-tables`).

  * - ``ORDER BY``
    - Sorts the rows by the columns in its list (see the columns below).

The ``ORDER BY`` of ``SHOW STORAGE`` is not the ``ORDER BY`` of a query:

- It can have only the names of the columns, not expressions.
- Each column can be in the list only one time.
- Each column sorts ``ASC`` (from the smallest, the default) or ``DESC`` (from
  the largest).
- ``TOTAL_SIZE`` and ``RECLAIMABLE`` sort by their bytes. Thus, ``2 kB`` is
  after ``512 B``.
- A ``NULL`` ``ESTIMATED_ROWS`` or ``UTILIZATION`` is before all other values
  for ``ASC``, and after them for ``DESC``.
- Rows with the same values are then in the sequence of ``OBJECT_NAME`` and
  ``OBJECT_TYPE``.

``FOR CATALOG`` gives only one row, for the full current catalog (its file, see
:doc:`catalogs-and-schemas`). Its ``OBJECT_NAME`` is the name of the catalog,
and its ``OBJECT_TYPE`` is ``CATALOG``. It analyzes the full catalog, not only
one schema. The catalog is not a table or index. Thus, no other ``FOR`` (also
not ``ALL``) gives it. ``FOR CATALOG`` cannot have other options (also not
``ORDER BY``).

.. list-table::
   :header-rows: 1

   * - Column
     - Description

   * - ``OBJECT_NAME``, ``OBJECT_TYPE``
     - The table or index, and ``TABLE``, ``INDEX`` or ``LARGE OBJECTS`` (the
       large values of a table). Or the catalog and ``CATALOG``.

   * - ``ESTIMATED_ROWS``
     - The rows of a table, or the entries of an index (``VERSIONS`` minus
       ``EXPIRED_VERSIONS``, see :doc:`vacuum`). It is an estimate, because a
       transaction that did not commit changes it. It counts the new rows of
       the transaction, and also the rows that the transaction deleted. It is
       ``NULL`` for ``LARGE OBJECTS`` and ``CATALOG``. To get the exact number
       of rows that a transaction can see, use ``SELECT COUNT(*)``.

   * - ``TOTAL_SIZE``
     - The size of the pages of the object (see ``FORMAT_SIZE``).

   * - ``UTILIZATION``
     - How much of the pages has data, from ``0`` to ``1`` (to 3 decimal
       places). It is ``NULL`` for an object without pages. A small object can
       share a page with another object that the page counts for. Thus, it can
       also be more than ``1``.

   * - ``RECLAIMABLE``
     - The size that ``VACUUM`` (``COMPACT``) can remove from the object.

It reads each page of the schema (or catalog). Thus, it can be slow for a large
file. It does not change ``VSQL.LAST_VACUUM_ANALYZE``. ``SHOW STORAGE`` is not a
query, thus you cannot use ``EXPLAIN`` with it. Each type of object has its own
flag. ``ALL`` (or no ``FOR``) has the flags of the three types that it gives:

.. list-table::
  :header-rows: 1

  * - Part
    - Flag

  * - ``TABLES``
    - ``V006-01``

  * - ``INDEXES``
    - ``V006-02``

  * - ``LARGE OBJECTS``
    - ``V006-03``

  * - ``CATALOG``
    - ``V006-04``

  * - ``LIKE``
    - ``V006-05``

  * - ``IN``
    - ``V006-06``

  * - ``ORDER BY``
    - ``V006-07``

.. code-block:: sql

   SHOW STORAGE FOR TABLES;
   -- OBJECT_NAME: ALBUMS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 54210 TOTAL_SIZE: 9 MB UTILIZATION: 0.902 RECLAIMABLE: 1.2 MB
   -- OBJECT_NAME: ARTISTS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 312 TOTAL_SIZE: 41 kB UTILIZATION: 0.713 RECLAIMABLE: 0 B

   SHOW STORAGE FOR TABLES ORDER BY utilization;
   -- OBJECT_NAME: ARTISTS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 312 TOTAL_SIZE: 41 kB UTILIZATION: 0.713 RECLAIMABLE: 0 B
   -- OBJECT_NAME: ALBUMS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 54210 TOTAL_SIZE: 9 MB UTILIZATION: 0.902 RECLAIMABLE: 1.2 MB
