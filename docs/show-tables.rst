.. vernacular: checked

SHOW TABLES
===========

.. code-block:: text

  SHOW TABLES [ IN <schema> ] [ LIKE <pattern> ]

``SHOW TABLES`` gives the ``TABLE_NAME`` of each base table of a schema, also of
the temporary tables of the connection. A view is not a base table (see
:doc:`show-views`). It is a query of ``INFORMATION_SCHEMA.TABLES`` (see
:doc:`information-schema`).

.. list-table::
  :header-rows: 1

  * - Option
    - Result

  * - ``IN <schema>``
    - The tables of a different schema. ``<schema>`` is a schema name or
      ``CURRENT_SCHEMA``. Without ``IN``, the result is the tables of the
      current schema (see :doc:`set-schema`).

  * - ``LIKE <pattern>``
    - Only the names that match the pattern, which is a string (see
      :ref:`expressions:LIKE`). Uppercase and lowercase letters are the same,
      as for ``ILIKE``. Thus, ``'artists%'`` matches a table with the name
      ``ARTISTS``.

``SHOW TABLES`` is a vsql extension, not standard SQL. It is a query. Thus, you
can prepare it, and :doc:`explain` shows the plan of its query. Its rows are in
sequence. vsql does not flag the features of its query, because the statement
does not contain the query.

The options can be in any sequence, but each option only one time. The other ``SHOW`` statements that are queries have the same
rules.

For example, ``SHOW TABLES IN s1 LIKE 'a%'`` is the same as this query:

.. code-block:: sql

   SELECT table_name
   FROM information_schema.tables
   WHERE table_catalog = CURRENT_CATALOG
     AND table_schema = 'S1'
     AND table_type IN ('BASE TABLE', 'LOCAL TEMPORARY')
     AND table_name ILIKE 'a%'
   ORDER BY table_name

Its flag is ``V010-01``. The flag of ``LIKE`` is ``V010-02``, and of ``IN`` is
``V010-03``.

.. code-block:: sql

   CREATE TABLE artists (id INT PRIMARY KEY, name VARCHAR(100));
   CREATE TABLE artist_albums (artist_id INT, album_id INT);
   CREATE TABLE albums (id INT PRIMARY KEY, title VARCHAR(100));

   SHOW TABLES;
   -- TABLE_NAME: ALBUMS
   -- TABLE_NAME: ARTISTS
   -- TABLE_NAME: ARTIST_ALBUMS

   SHOW TABLES LIKE 'artist%';
   -- TABLE_NAME: ARTISTS
   -- TABLE_NAME: ARTIST_ALBUMS
