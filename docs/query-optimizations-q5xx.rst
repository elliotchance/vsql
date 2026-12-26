.. vernacular: checked

Q5XX: Caching
=============

.. contents::
   :local:
   :depth: 1

The optimizations that keep what vsql did for a statement, so that it does not
do it again when the statement runs again. See :doc:`query-optimizations` for
the codes, and for the tables of the examples.

.. list-table::
   :header-rows: 1

   * - Code
     - Description

   * - ``Q501``
     - Kept plans.

   * - ``Q501-01``
     - A query that runs again uses the plan that vsql kept.

Q501: Kept Plans
----------------

**Q501-01**: A query that runs again uses the plan that vsql kept.

1. Each connection keeps the plans of the last 64 queries that it ran. A query
   uses a kept plan when it has all of these:

   - the same text
   - the same data types of its parameters (and the same parameters that are
     ``NULL``)
   - the same current catalog and schema
2. The statement is a query (such as ``SELECT``), or an ``UPDATE`` or
   ``DELETE`` with a ``WHERE`` that is not ``CURRENT OF`` a cursor. It is not
   longer than 4096 bytes. It is not an ``EXPLAIN``, and it does not use
   ``NEXT VALUE FOR``. It is not used while vsql flags the statement (see
   :doc:`sql-flagging`). The kept plan of an ``UPDATE`` or ``DELETE`` reads the
   rows that it changes. vsql calculates the ``SET`` clauses of an ``UPDATE``
   each time that it runs.
3. vsql does not keep a plan that depends on the values of its parameters, or
   that added a warning when vsql made it.
4. A change of the schema (from any connection), or of something else that
   changes how vsql makes a plan (such as a new function), makes the plan
   again. Thus, a query that runs again uses an index that was made after its
   first run.
5. The parameters of the query that runs again have their new values. A
   constant expression that uses a parameter is calculated again (see
   :doc:`query-optimizations-q1xx`). The select list, aggregate functions and
   ``HAVING`` are also kept, unless they use a parameter, an outer reference or
   a recursive query.
6. The ``ACTUAL_`` columns of ``VSQL.LAST_EXPLAIN`` are only of this run of the
   query.
7. The code is on each step of ``VSQL.LAST_EXPLAIN``. ``EXPLAIN()`` does not use
   a kept plan, so it never has this code.
8. When Q501-01 is off, vsql plans each query each time that it runs, and
   does not keep its plan. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT x FROM t WHERE id = 2;
   SELECT x FROM t WHERE id = 2;
   SELECT step, operator, optimizations FROM vsql.last_explain;
   -- X: 20
   -- X: 20
   -- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01, Q203-01, Q501-01
   -- STEP: 2 OPERATOR: PROJECT OPTIMIZATIONS: Q501-01
