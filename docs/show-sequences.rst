SHOW SEQUENCES
==============

.. code-block:: text

  SHOW SEQUENCES [ IN <schema> ] [ LIKE <pattern> ]

``SHOW SEQUENCES`` returns the ``SEQUENCE_NAME`` of each sequence of a schema.
It's a query of ``INFORMATION_SCHEMA.SEQUENCES`` (see :doc:`information-schema`).
For ``IN`` and ``LIKE``, see :doc:`show-tables`.

``SHOW SEQUENCES`` is a vsql extension, not standard SQL. It's a query, so it
can be prepared, and :doc:`explain` shows the plan of its query. Its rows are
sorted. The features of its query aren't flagged, because the statement doesn't
have the query in it. The options can be in any order, but each one only one
time.

It's flagged as ``V009-01``, ``LIKE`` as ``V009-02`` and ``IN`` as
``V009-03``.

.. code-block:: sql

   CREATE SEQUENCE seq2;
   CREATE SEQUENCE seq1;
   CREATE SEQUENCE s1.seq3;

   SHOW SEQUENCES;
   -- SEQUENCE_NAME: SEQ1
   -- SEQUENCE_NAME: SEQ2

   SHOW SEQUENCES IN s1;
   -- SEQUENCE_NAME: SEQ3
