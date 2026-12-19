.. vernacular: checked

SHOW OPTIMIZATIONS
==================

.. code-block:: text

  SHOW OPTIMIZATIONS

``SHOW OPTIMIZATIONS`` gives the code and description of each query
optimization that the ``OPTIMIZATIONS`` column of ``EXPLAIN()`` and
``VSQL.LAST_EXPLAIN`` can show (see :doc:`explain` and
:doc:`query-optimizations`). A code without ``-YY`` is a group. ``IS_ENABLED``
is ``YES`` or ``NO`` for a code (see :doc:`set-optimizations`), and ``NULL`` for
a group. It is a query of ``VSQL.OPTIMIZATIONS`` (see :doc:`vsql-schema`):

.. code-block:: sql

   SELECT code, description, is_enabled
   FROM vsql.optimizations
   ORDER BY code

It cannot have ``IN`` or ``LIKE``. Its flag is ``V016-01``.

.. code-block:: sql

   SHOW OPTIMIZATIONS;
   -- CODE: Q101 DESCRIPTION: Constant expressions. IS_ENABLED: NULL
   -- CODE: Q101-01 DESCRIPTION: A constant number is calculated one time. IS_ENABLED: YES
   -- CODE: Q101-02 DESCRIPTION: A constant character string is calculated one time. IS_ENABLED: YES
   -- ...
