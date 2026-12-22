.. vernacular: checked

SHOW SEQUENCES
==============

.. code-block:: text

  SHOW SEQUENCES [ IN <schema> ] [ LIKE <pattern> ]

``SHOW SEQUENCES`` gives the ``SEQUENCE_NAME`` of each sequence of a schema. It
is a query of ``INFORMATION_SCHEMA.SEQUENCES`` (see :doc:`information-schema`).

``SHOW SEQUENCES`` is a vsql extension, not standard SQL. For ``IN``, ``LIKE``
and the other rules, see :doc:`show-tables`.

Its flag is ``V009-01``. The flag of ``LIKE`` is ``V009-02``, and of ``IN`` is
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
