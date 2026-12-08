SHOW TABLES
===========

.. code-block:: text

  SHOW TABLES [ IN <schema> ] [ LIKE <pattern> ]

``SHOW TABLES`` returns the ``TABLE_NAME`` of each base table of a schema. A
view isn't a base table (see :doc:`show-views`). It's a query of
``INFORMATION_SCHEMA.TABLES`` (see :doc:`information-schema`).

- ``IN <schema>`` returns the tables of a different schema. ``<schema>`` is a
  schema name or ``CURRENT_SCHEMA``. Without ``IN``, they're the tables of the
  current schema (see :doc:`set-schema`).
- ``LIKE <pattern>`` only returns the names that match the pattern, which is a
  string (see :ref:`expressions:LIKE`). It ignores the case of the letters,
  like ``ILIKE``, so ``'artists%'`` matches a table named ``ARTISTS``.

``SHOW TABLES`` is a vsql extension, not standard SQL. It's a query, so it can
be prepared, and :doc:`explain` shows the plan of its query. Its rows are
sorted. The features of its query aren't flagged, because the statement doesn't
have the query in it. The options can be in any order, but each one only one
time.

For example, ``SHOW TABLES IN s1 LIKE 'a%'`` is the same as this query:

.. code-block:: sql

   SELECT table_name
   FROM information_schema.tables
   WHERE table_catalog = CURRENT_CATALOG
     AND table_schema = 'S1'
     AND table_type = 'BASE TABLE'
     AND table_name ILIKE 'a%'
   ORDER BY table_name

It's flagged as ``V010-01``, ``LIKE`` as ``V010-02`` and ``IN`` as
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
