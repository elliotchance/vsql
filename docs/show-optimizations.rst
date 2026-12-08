SHOW OPTIMIZATIONS
==================

.. code-block:: text

  SHOW OPTIMIZATIONS

``SHOW OPTIMIZATIONS`` returns the code and description of each query
optimization that the ``OPTIMIZATIONS`` column of ``EXPLAIN()`` and
``VSQL.LAST_EXPLAIN`` can show (see :doc:`explain` and
:doc:`query-optimizations`). A code without ``-YY`` is a group. It's a query of
``VSQL.OPTIMIZATIONS`` (see :doc:`vsql-schema`):

.. code-block:: sql

   SELECT code, description
   FROM vsql.optimizations
   ORDER BY code

It can't have ``IN`` or ``LIKE``. It's flagged as ``V016-01``.

.. code-block:: sql

   SHOW OPTIMIZATIONS;
   -- CODE: Q101 DESCRIPTION: Constant expressions.
   -- CODE: Q101-01 DESCRIPTION: A constant number is calculated one time.
   -- CODE: Q101-02 DESCRIPTION: A constant character string is calculated one time.
   -- ...
