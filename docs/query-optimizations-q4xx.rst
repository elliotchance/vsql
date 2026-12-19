.. vernacular: checked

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

   * - ``Q402``
     - Ends of a key.

   * - ``Q402-01``
     - ``MIN`` and ``MAX`` of the first column of the ``PRIMARY KEY`` read only
       its first and last rows.

   * - ``Q402-02``
     - ``MIN`` and ``MAX`` of the first column of an index read only its first
       and last entries that are not ``NULL``.

   * - ``Q403``
     - Count without rows.

   * - ``Q403-01``
     - ``COUNT(*)`` of a table counts its rows without reading them.

Q401: Key Order
---------------

The rows are read in the order of a key, so they do not need a sort. Each code
of Q401 is for a kind of key, so the rules of this section are for each of
them:

1. The query reads one table, without a correlation name, ``GROUP BY`` or
   aggregate function. Only a ``WHERE`` clause or ``DISTINCT`` can be between
   the read of the table and the ``ORDER BY``. For a join, see the paragraph
   after the rules.
2. Each sort key is a column of the table, in the same position as in the key.
   It has the same direction as its column of the key. A ``PRIMARY KEY`` is
   always ``ASC``. If each sort key has the other direction instead, vsql reads
   the key in reverse order. For example, ``ORDER BY id DESC`` for the
   ``PRIMARY KEY``, or ``ORDER BY x, y DESC`` for an index on ``(x DESC, y)``.
   ``EXPLAIN`` then has "in reverse order" on the step that reads the key.
3. A column of the key that the ``WHERE`` clause compares with ``=`` (and that
   the range uses, see :doc:`query-optimizations-q2xx`) has the same value in
   each row. Thus, the sort keys can leave it out, or it can be a sort key in
   either direction.
4. A ``NULL`` is first in an ``ASC`` key and last in a ``DESC`` key, the same
   as an ``ORDER BY`` without ``NULLS FIRST`` or ``NULLS LAST``. In reverse
   order, a ``NULL`` is at the other end, which is also the default for the
   other direction. A sort key can have the other order of ``NULL`` values,
   such as ``DESC NULLS FIRST`` for an ``ASC`` key. Then it needs a sort.
5. Rows that are equal for each sort key are in the order of the other columns
   of the key. When vsql reads the key in reverse order, they are in the
   reverse order. That order is implementation-dependent, so it can be different
   from the order of a sort.
6. There is no ``SORT`` step. The code is on the step that reads the rows, or
   on the join step of a join. For a hash join, that is the ``HASH_JOIN``
   step, not the ``HASH_BUILD`` step.
7. When the code of a key is off, vsql does not use the order of that key. If
   no other key has the order, the rows are sorted. Rows that have the same
   values in the ``ORDER BY`` can then be in a different order. See
   :doc:`set-optimizations`.

A query can also be a join. Then the rows are in the order of the outer side of
the join. The outer side is the left side of an ``INNER`` or ``LEFT`` join (see
Q305-01). The code is on the join step. Rules 1 to 5 are for the left side,
with these changes:

- The left side is one table, without a correlation name, and only a ``WHERE``
  clause is after it.
- Each sort key is a column of that table.
- vsql does not read the left side in reverse order. Thus, each sort key has
  the same direction as its column of the key.
- A ``LEFT`` join also keeps the rows of the left side that have no match in
  that order.

**Q401-01**: An ``ORDER BY`` uses the order of the ``PRIMARY KEY``, without a
sort.

1. The rows are read from the table, which is in the order of its ``PRIMARY
   KEY``. The read can be all of the table, or a range of its ``PRIMARY KEY``
   (see :doc:`query-optimizations-q2xx`).

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY id');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q401-01
   -- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t ORDER BY id DESC');
   -- STEP: 1 DESCRIPTION: Read all of T in reverse order OPTIMIZATIONS: Q401-01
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

Q402: Ends of a Key
-------------------

A key has the values of its first column in order. Thus, the smallest and the
largest values are at the two ends of the key. ``MIN`` and ``MAX`` need only
these rows, not all of the rows of the table. Each code of Q402 is for a kind
of key, so the rules of this section are for each of them:

1. The query reads one table, without a correlation name, ``WHERE``, ``GROUP
   BY`` or ``HAVING``.
2. Each aggregate function of the query is ``MIN`` or ``MAX`` (with or without
   ``DISTINCT``) of the same column, which is the first column of the key. An
   aggregate function cannot have a ``FILTER``, and its argument is only the
   column. An aggregate function can be in an expression, such as
   ``MAX(id) + 1``.
3. The select list cannot have a subquery.
4. vsql reads the first and the last visible rows of the key. The aggregate
   functions then use only these rows. A key with one row has only one row to
   read.
5. The code is on the step that reads the rows. The step reads at most 2 rows
   (3 for an index, see Q402-02).
6. When the code of a key is off, vsql reads all of the table.

**Q402-01**: ``MIN`` and ``MAX`` of the first column of the ``PRIMARY KEY`` read
only its first and last rows.

1. The column is the first column of the ``PRIMARY KEY``.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT MIN(id), MAX(id) FROM t');
   -- STEP: 1 DESCRIPTION: Read T by its primary key, only the first and last rows OPTIMIZATIONS: Q402-01
   -- STEP: 2 DESCRIPTION: Calculate MIN(ID), MAX(ID) for all of the rows of step 1 OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Calculate COL1, COL2 from step 2 OPTIMIZATIONS: NULL

**Q402-02**: ``MIN`` and ``MAX`` of the first column of an index read only its
first and last entries that are not ``NULL``.

1. The column is the first column of an index, and not the first column of the
   ``PRIMARY KEY`` (then Q402-01 is used). If more than one index has the
   column first, vsql uses one of them.
2. The ``NULL`` values are at one end of the index (see Q401). vsql reads the
   first and the last entries that are not ``NULL``, and their rows.
3. If the column has a ``NULL`` value, vsql also reads one row with a ``NULL``
   value. Thus, ``MIN`` and ``MAX`` still raise the warning that a ``NULL``
   value was removed (``01003``).

.. code-block:: sql

   CREATE INDEX t_x ON t (x);
   SELECT step, description, optimizations FROM EXPLAIN('SELECT MAX(x) FROM t');
   -- STEP: 1 DESCRIPTION: Read T by index T_X, only the first and last rows OPTIMIZATIONS: Q402-02
   -- STEP: 2 DESCRIPTION: Calculate MAX(X) for all of the rows of step 1 OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Calculate COL1 from step 2 OPTIMIZATIONS: NULL

Q403: Count Without Rows
------------------------

``COUNT(*)`` needs only the number of rows, not their values. Thus, vsql can
count the rows of a table without reading their columns, and without making a
row for each.

**Q403-01**: ``COUNT(*)`` of a table counts its rows without reading them.

1. The query reads all of one table, without a correlation name, ``WHERE`` or
   ``GROUP BY``.
2. Each aggregate function of the query (in the select list, ``HAVING`` and
   ``ORDER BY``) is ``COUNT(*)``, without a ``FILTER``. It can be more than one
   time, and in an expression, such as ``COUNT(*) + 1``.
3. The query uses no column of the table. A subquery that uses no column of the
   table is permitted.
4. vsql counts each row that the transaction can see, the same rows that a read
   of the table gives. The step that counts shows the number of rows that it
   counted.
5. When the code is off, vsql reads all of the rows of the table.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT COUNT(*) FROM t');
   -- STEP: 1 DESCRIPTION: Count the rows of T OPTIMIZATIONS: Q403-01
   -- STEP: 2 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 1 OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Calculate COL1 from step 2 OPTIMIZATIONS: NULL
