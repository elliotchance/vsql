SHOW EXPLAIN
============

.. code-block:: text

  SHOW EXPLAIN

``SHOW EXPLAIN`` returns the steps of the plan of the statement before it,
with the rows, loops and time of each step that ran. It's a query of
``VSQL.LAST_EXPLAIN`` (see :ref:`explain:After a Statement Runs`):

.. code-block:: sql

   SELECT step, description, optimizations, actual_rows, actual_loops,
     actual_time
   FROM vsql.last_explain
   ORDER BY step

``SHOW EXPLAIN`` is a vsql extension, not standard SQL. It's a query, so it can
be prepared, and :doc:`explain` shows the plan of its query. Its rows are
sorted. The features of its query aren't flagged, because the statement doesn't
have the query in it.

It can't have ``IN`` or ``LIKE``. It's flagged as ``V015-01``.

.. code-block:: sql

   SELECT name FROM products WHERE price > 10;
   SHOW EXPLAIN;
   -- STEP: 1 DESCRIPTION: Read all of PRODUCTS OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1 ACTUAL_TIME: 0.000012
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where PRICE > 10 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1 ACTUAL_TIME: 0.000004
   -- STEP: 3 DESCRIPTION: Calculate NAME from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1 ACTUAL_TIME: 0.000003
