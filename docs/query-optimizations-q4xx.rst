Q4XX: Aggregation and Sorting
=============================

.. contents::
   :local:
   :depth: 1

The optimizations of ``GROUP BY``, aggregate functions, ``DISTINCT`` and
``ORDER BY``. See :doc:`query-optimizations` for the codes, and for the tables
of the examples.

.. list-table::
   :header-rows: 1

   * - Code
     - Description

   * - ``Q401``
     - Key order.

   * - ``Q401-01``
     - An ``ORDER BY`` uses the order of the ``PRIMARY KEY``, without a sort.

   * - ``Q401-02``
     - An ``ORDER BY`` uses the order of an index, without a sort.

Q401: Key Order
---------------

The rows are read in the order of a key, so they don't need a sort. Each code
of Q401 is for a kind of key, so the rules of this section are for each of
them:

1. The query reads one table, without a correlation name, ``GROUP BY`` or
   aggregate function. Only a ``WHERE`` clause or ``DISTINCT`` can be between
   the read of the table and the ``ORDER BY``.
2. Each sort key is a column of the table, in the same position as in the key,
   and in the same direction as its column of the key. A ``PRIMARY KEY`` is
   always ``ASC``.
3. A column of the key that the ``WHERE`` clause compares with ``=`` (and that
   the range uses, see :doc:`query-optimizations-q2xx`) has the same value in
   each row. Thus, the sort keys can leave it out, or it can be a sort key in
   either direction.
4. A ``NULL`` is first in an ``ASC`` key and last in a ``DESC`` key, the same
   as an ``ORDER BY`` without ``NULLS FIRST`` or ``NULLS LAST``. A sort key with
   the other order of ``NULL`` values needs a sort.
5. Rows that are equal for each sort key are in the order of the other columns
   of the key. That order is implementation-dependent, so it can be different
   from the order of a sort.
6. There's no ``SORT`` step. The code is on the step that reads the rows.
7. When the code of a key is off, vsql doesn't use the order of that key. If
   no other key has the order, the rows are sorted. Rows that have the same
   values in the ``ORDER BY`` can then be in a different order. See
   :doc:`set-optimizations`.

**Q401-01**: An ``ORDER BY`` uses the order of the ``PRIMARY KEY``, without a
sort.

1. The rows are read from the table, which is in the order of its ``PRIMARY
   KEY``. The read can be all of the table, or a range of its ``PRIMARY KEY``
   (see :doc:`query-optimizations-q2xx`).

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY id');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q401-01
   -- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL

**Q401-02**: An ``ORDER BY`` uses the order of an index, without a sort.

1. The rows are read from a range of an index (see
   :doc:`query-optimizations-q2xx`), which is in the order of the index.
2. When the query reads all of the table, and an index has the order, vsql
   reads all of the index instead. If the ``PRIMARY KEY`` also has the order,
   vsql reads the table instead (Q401-01).

.. code-block:: sql

   CREATE INDEX t_x ON t (x);
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY x');
   -- STEP: 1 DESCRIPTION: Read T by index T_X OPTIMIZATIONS: Q401-02
   -- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL
