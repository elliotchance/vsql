.. vernacular: checked

Q3XX: Joins
===========

.. contents::
   :local:
   :depth: 1

The optimizations of joins. See :doc:`query-optimizations` for the codes, and
for the tables of the examples.

A join reads every row of one side (the outer side), which is the left side,
or the right side of a ``RIGHT JOIN`` (and of some ``INNER JOIN``\ s, see
Q305-01). For each of them, it finds the rows of the other side (the inner
side) that can match it.

.. list-table::
   :header-rows: 1

   * - Code
     - Description

   * - ``Q301``
     - Hash join.

   * - ``Q301-01``
     - A join compares only the rows with the same hash value.

   * - ``Q302``
     - Index join.

   * - ``Q302-01``
     - A join finds the inner rows of each outer row by the ``PRIMARY KEY``.

   * - ``Q302-02``
     - A join finds the inner rows of each outer row by an index.

   * - ``Q303``
     - Filter before a join.

   * - ``Q303-01``
     - A condition of the ``WHERE`` that uses one table removes its rows before
       the join.

   * - ``Q303-02``
     - A condition of the ``WHERE`` that compares a column of each side is added
       to the join condition.

   * - ``Q304``
     - Early stop of a join.

   * - ``Q304-01``
     - ``FETCH FIRST`` stops a join when it has its rows.

   * - ``Q305``
     - Join order.

   * - ``Q305-01``
     - An ``INNER JOIN`` reads the right side first when only that side has a
       key for the ``WHERE`` clause.

   * - ``Q305-02``
     - An ``INNER JOIN`` reads the right side first when it has fewer estimated
       rows.

   * - ``Q305-03``
     - A comma join reads first the table that has a key for the ``WHERE``
       clause, then the tables that it finds by a key.

   * - ``Q306``
     - Join in the order of the sort keys.

   * - ``Q306-01``
     - A join with ``ORDER BY`` and ``FETCH FIRST`` reads the rows in the order
       of the sort keys, and stops when it has the rows.

Q301: Hash Join
---------------

**Q301-01**: A join compares only the rows with the same hash value.

1. The join condition compares a column of each side with ``=``, joined by
   ``AND`` to the rest of the condition. A test with ``IS`` or ``NOT`` is not
   used. A ``WHERE`` equality can be part of the join condition too (see
   Q303-02).
2. The inner side cannot find its rows with a key (see Q302).
3. vsql makes a hash table of the rows of the inner side, by the values of
   those columns. Each row of the outer side is then compared only with the
   rows that have the same hash value, instead of with each row.
4. The whole join condition is still applied to each pair of rows, so the
   result is the same as comparing each pair.
5. When the join runs, and the outer side has fewer rows, the hash table is of
   the outer side instead. The plan and the order of the joined rows are the
   same.
6. A value that has no hash value (such as a ``DECIMAL`` that is too large for
   a ``DOUBLE PRECISION``) is compared with each row of the other side.
7. The code is on the ``HASH_BUILD`` and ``HASH_JOIN`` steps.
8. When Q301-01 is off, each row of the outer side is compared with each row of
   the inner side. A join that finds its rows by a key (see Q302) does not
   change to a hash table when it runs. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01
   -- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.X OPTIMIZATIONS: Q301-01
   -- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL

Q302: Index Join
----------------

**Q302-01**: A join finds the inner rows of each outer row by the ``PRIMARY
KEY``.

1. The inner side is a table, and the join condition makes a range of its
   ``PRIMARY KEY`` in the same way as a ``WHERE`` clause (see
   :doc:`query-optimizations-q2xx`). The values that the columns of the key
   are compared with can also use the columns of the outer side. A ``WHERE``
   equality can be part of the join condition too (see Q303-02).
2. An ``OR`` in the join condition can be true for any row, so it cannot make a
   range.
3. For each row of the outer side, vsql reads only the rows of the range. A
   row of the outer side with a ``NULL`` in one of the values cannot match any
   row, so vsql reads none for it.
4. The whole join condition is still applied to each pair of rows.
5. When the join runs, and the outer side has 256 or more rows, vsql reads up
   to that many rows of the inner side first. If the inner side has fewer rows
   than the outer side, vsql uses a hash table for the join (see Q301-01). The plan
   and the order of the joined rows are the same.
6. The code is on the ``INDEX_NL_JOIN`` step. The step that reads the range has
   Q201-01.
7. When Q302-01 is off, the join does not find its rows by the ``PRIMARY KEY``.
   It uses a hash table (see Q301-01) or compares each pair of rows. A
   ``WHERE`` can still use the ``PRIMARY KEY`` (Q201-01). See
   :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id');
   -- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01
   -- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q302-01
   -- STEP: 4 DESCRIPTION: Calculate ID, Y from step 3 OPTIMIZATIONS: NULL

**Q302-02**: A join finds the inner rows of each outer row by an index.

1. The same as Q302-01, for an index of the inner table. The ``PRIMARY KEY``
   or index is chosen in the same way as for a ``WHERE`` clause (see Q202-01).
   A ``WHERE`` equality can be part of the join condition too (see Q303-02).
2. The join with a hash table when the join runs (rule 5 of Q302-01) is only
   for the ``PRIMARY KEY``.
3. The code is on the ``INDEX_NL_JOIN`` step. The step that reads the range has
   Q202-01.
4. When Q302-02 is off, the join does not find its rows by an index. It uses a
   hash table (see Q301-01) or compares each pair of rows. See
   :doc:`set-optimizations`.

.. code-block:: sql

   CREATE INDEX t_x ON t (x);
   SELECT step, description, optimizations FROM EXPLAIN('SELECT u.id, t.id FROM u JOIN t ON t.x = u.t_id');
   -- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Read T by index T_X where T.X = U.T_ID OPTIMIZATIONS: Q202-01
   -- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by index T_X where T.X = U.T_ID OPTIMIZATIONS: Q302-02
   -- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3 OPTIMIZATIONS: NULL

Q303: Filter Before a Join
--------------------------

**Q303-01**: A condition of the ``WHERE`` that uses one table removes its rows
before the join.

1. A condition is one of the parts of the ``WHERE`` clause that are joined by
   ``AND``.
2. The condition uses only the columns of one table of the join, and that
   table is never ``NULL``-extended. These tables are each side of an
   ``INNER JOIN``, the left side of a ``LEFT JOIN`` and the right side of a
   ``RIGHT JOIN``. A row that the condition is not true for cannot then be in
   the result.
3. vsql uses the condition only when it has the same value for a row before
   and after the join. Thus, the condition must use a column, and it must not
   have:

   - a subquery
   - a parameter
   - a column of a query that contains it
   - an aggregate function
   - a function that can have a different value each time
4. A condition that a range of the table covers (see Q203-01) is not used again.
5. The table can be a view or derived table. Its query then also applies the
   conditions that compare one of its columns with a value, as for a query
   without a join. vsql calculates its select list only for the rows that it
   keeps.
6. The whole ``WHERE`` clause is still applied to the joined rows.
7. The code is on the ``FILTER`` step before the join.
8. When Q303-01 is off, the condition is applied to the joined rows, after the
   join. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.y = ''a''');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where T.Y = 'a' OPTIMIZATIONS: Q303-01
   -- STEP: 3 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
   -- STEP: 4 DESCRIPTION: Build a hash table of step 3 by U.T_ID OPTIMIZATIONS: Q301-01
   -- STEP: 5 DESCRIPTION: INNER join step 2 to the hash table of step 4: U.T_ID = T.ID OPTIMIZATIONS: Q301-01
   -- STEP: 6 DESCRIPTION: Keep the rows of step 5 where T.Y = 'a' OPTIMIZATIONS: NULL
   -- STEP: 7 DESCRIPTION: Calculate ID, ID from step 6 OPTIMIZATIONS: NULL

**Q303-02**: A condition of the ``WHERE`` that compares a column of each side
is also a condition of the join.

1. A condition is one of the parts of the ``WHERE`` clause that are joined by
   ``AND``.
2. The join is a comma join or a ``CROSS JOIN``, which is an ``INNER`` join, so
   no side is ``NULL``-extended. A row that the condition is not true for cannot
   then be in the result.
3. The condition is an equality (``=``) of a column of one side with a column
   of the other side.
4. The condition is added to the join condition. Thus, the join can use a key
   or a hash table for it (see Q301-01 and Q302-01), and it does not make every
   pair of rows.
5. The whole ``WHERE`` clause is still applied to the joined rows.
6. The code is on the join step. For a hash join, that is the ``HASH_JOIN``
   step, not the ``HASH_BUILD`` step.
7. When Q303-02 is off, the condition is only in the ``WHERE`` clause, after
   the join. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t, u WHERE u.t_id = t.id');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01
   -- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01, Q303-02
   -- STEP: 5 DESCRIPTION: Keep the rows of step 4 where U.T_ID = T.ID OPTIMIZATIONS: NULL
   -- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL

Q304: Early Stop of a Join
--------------------------

**Q304-01**: ``FETCH FIRST`` stops a join when it has its rows.

1. The query is a join, then has only a ``WHERE`` clause and the select list,
   then a ``FETCH FIRST`` (with or without ``OFFSET``), without ``PERCENT`` or
   ``WITH TIES``.
2. vsql joins the rows of one row of the outer side at a time, and sends them
   through the ``WHERE`` clause and the select list. It stops when it has the
   rows of the ``OFFSET`` and the ``FETCH FIRST``. Thus, only the rows that the
   ``WHERE`` clause keeps count.
3. A count that is not valid, or that is larger than the most rows that vsql can
   have, joins all of the rows.
4. The code is on the join step. The hash table of a hash join (see Q301-01)
   still has all of the rows of its side.
5. When Q304-01 is off, the join makes all of its rows, and ``FETCH FIRST``
   keeps the first rows. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x FETCH FIRST 1 ROW ONLY');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01
   -- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.X OPTIMIZATIONS: Q301-01, Q304-01
   -- STEP: 5 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 4 OPTIMIZATIONS: NULL
   -- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL

Q305: Join Order
----------------

**Q305-01**: An ``INNER JOIN`` reads the right side first when only that side
has a key for the ``WHERE`` clause.

1. The join is an ``INNER JOIN`` of two tables. The ``WHERE`` clause makes a
   range of a key of the right side (see Q201-01 and Q202-01), but not of the
   left side.
2. The join condition makes a range of a key of the left side, with the
   columns of the right side (see Q302).
3. Then vsql reads the rows of the range of the right side first. For each of
   them, it finds the rows of the left side by its key. Thus, it does not read
   all of the left side.
4. The columns of the joined rows are in the same order. The rows are in the
   order of the right side, so a query needs ``ORDER BY`` for an order.
5. The code is on the join step.
6. When Q305-01 is off, vsql reads the left side first. See
   :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE u.id > 1');
   -- STEP: 1 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01
   -- STEP: 2 DESCRIPTION: Read U by its primary key where U.ID > 1 OPTIMIZATIONS: Q201-01, Q203-01
   -- STEP: 3 DESCRIPTION: INNER join each row of step 2 to the rows of T found by its primary key where U.T_ID = T.ID OPTIMIZATIONS: Q302-01, Q305-01
   -- STEP: 4 DESCRIPTION: Keep the rows of step 3 where U.ID > 1 OPTIMIZATIONS: NULL
   -- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL

**Q305-02**: An ``INNER JOIN`` reads the right side first when it has fewer
estimated rows.

1. The join is an ``INNER JOIN`` of two tables, and Q305-01 does not apply.
2. ``VACUUM ANALYZE`` collected the statistics of each table (see
   :doc:`vacuum`). The estimate of the rows of the right side is smaller than
   the estimate for the left side. This estimate is after the conditions of the
   ``WHERE`` clause that use only that side. Without statistics, vsql reads the left
   side first.
3. The join condition makes a range of a key of the left side, with the
   columns of the right side (see Q302).
4. The query has no ``ORDER BY``, ``OFFSET`` or ``FETCH FIRST``, and it is not
   in a query that has one. Other optimizations can use the order of the rows
   of the left side for them (such as Q306-01).
5. Then vsql reads the right side first. For each of its rows, it finds the
   rows of the left side by its key. Thus, the join does fewer lookups.
6. The columns of the joined rows are in the same order. The rows are in the
   order of the right side.
7. The code is on the join step.
8. When Q305-02 is off, vsql reads the left side first. See
   :doc:`set-optimizations`.

.. code-block:: sql

   -- After VACUUM ANALYZE, T has 3 rows and U has 1 row.
   SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id');
   -- STEP: 1 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01
   -- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: INNER join each row of step 2 to the rows of T found by its primary key where U.T_ID = T.ID OPTIMIZATIONS: Q302-01, Q305-02
   -- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3 OPTIMIZATIONS: NULL

**Q305-03**: A comma join reads first the table that has a key for the
``WHERE`` clause, then the tables that it finds by a key.

1. The ``FROM`` clause has three or more tables with commas (or
   ``CROSS JOIN``) between them. Each one is a table, not a view, a derived
   table or a join with ``ON``. Q305-01 and Q305-02 already choose the order
   of two tables.
2. The ``WHERE`` clause makes a range of a key of one or more of the tables
   (see Q201-01 and Q202-01). vsql reads that table first. When more than one
   table has a key, it is the table with the fewest estimated rows (see
   Q305-02). Without statistics, it is the first of them after ``FROM``.
3. Then vsql joins the next table that it can find by a key (see Q302 and
   Q303-02). The key uses the equalities of the ``WHERE`` clause with the
   tables before it. When no table has such a key, the next table is a table
   with such an equality. Then the join uses a hash table (see Q301-01).
   Each other table is joined last, in the order after ``FROM``.
4. The query has no ``ORDER BY``, ``OFFSET`` or ``FETCH FIRST``, and it is not
   in a query that has one (see Q305-02).
5. An ``INNER`` join of tables has the same rows in each order. The columns
   of ``SELECT *`` are in the order after ``FROM``. The rows are in a
   different order, so a query needs ``ORDER BY`` for an order.
6. The code is on the last join step. vsql does not show it when the order
   does not change.
7. When Q305-03 is off, vsql joins the tables in the order after ``FROM``.
   See :doc:`set-optimizations`.

.. code-block:: sql

   -- W is a table with the column ID, which is its PRIMARY KEY.
   SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id, w.id FROM w, t, u WHERE u.t_id = t.id AND w.id = u.id AND u.id > 1');
   -- STEP: 1 DESCRIPTION: Read U by its primary key where U.ID > 1 OPTIMIZATIONS: Q201-01, Q203-01
   -- STEP: 2 DESCRIPTION: Read W by its primary key where W.ID = U.ID OPTIMIZATIONS: Q201-01
   -- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of W found by its primary key where W.ID = U.ID OPTIMIZATIONS: Q302-01, Q303-02
   -- STEP: 4 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01
   -- STEP: 5 DESCRIPTION: INNER join each row of step 3 to the rows of T found by its primary key where U.T_ID = T.ID OPTIMIZATIONS: Q302-01, Q303-02, Q305-03
   -- STEP: 6 DESCRIPTION: Keep the rows of step 5 where U.T_ID = T.ID AND W.ID = U.ID AND U.ID > 1 OPTIMIZATIONS: NULL
   -- STEP: 7 DESCRIPTION: Calculate ID, ID, ID from step 6 OPTIMIZATIONS: NULL

Q306: Join in the Order of the Sort Keys
----------------------------------------

**Q306-01**: A join with ``ORDER BY`` and ``FETCH FIRST`` reads the rows in the
order of the sort keys, and stops when it has the rows.

1. The query sorts the rows of an ``INNER`` or ``LEFT`` join, and keeps the
   first rows with ``FETCH FIRST`` (or ``LIMIT``), and optionally ``OFFSET``.
   ``FETCH FIRST`` must have a number of rows, without ``PERCENT`` or
   ``WITH TIES``. The query can also be a query of a view or a derived table
   (see :doc:`explain`).
2. The join finds the inner rows by the ``PRIMARY KEY`` of the inner table
   (see Q302-01). This key has one column.
3. The outer side starts with a table (the driven table). ``INNER`` or ``LEFT``
   joins that use a key join it to the other tables of the outer side. The ``PRIMARY KEY`` of the driven table starts with the column that
   is equal to the key of the inner table in the join condition.
4. The first sort keys use only the columns of the inner table. The other sort
   keys are the first columns of the ``PRIMARY KEY`` of the driven table, in
   order and ``ASC``.
5. Then vsql reads all of the inner table, and sorts its rows by the first
   sort keys. For each of them, in this order, it reads the rows of the driven
   table by its ``PRIMARY KEY``, and joins them to the other tables. The rows
   are then in the order of the sort keys. vsql stops when it has the rows for
   ``OFFSET`` and ``FETCH FIRST``. The query still sorts them.
6. A ``LEFT`` join also has the rows of the driven table that have no inner
   row. Their sort keys are the same as for an inner row with only ``NULL``\ s.
   vsql can get to an inner row that is not before them in the order. Or it can
   get to the end without all of the rows. Then it joins the rows in the usual
   way. This is also true when the first 64 inner rows show that vsql needs
   more than half of the inner rows.
7. The code is on the join step. The steps of the outer side do not show the
   rows that vsql read for each inner row.
8. When Q306-01 is off, vsql joins all of the rows, and then sorts them. See
   :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT u.id, t.y FROM u JOIN t ON t.id = u.id ORDER BY t.y, u.id FETCH FIRST 2 ROWS ONLY');
   -- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = U.ID OPTIMIZATIONS: Q201-01
   -- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by its primary key where T.ID = U.ID OPTIMIZATIONS: Q302-01, Q306-01
   -- STEP: 4 DESCRIPTION: Sort the rows of step 3 by T.Y ASC, U.ID ASC OPTIMIZATIONS: NULL
   -- STEP: 5 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 4 OPTIMIZATIONS: NULL
   -- STEP: 6 DESCRIPTION: Calculate ID, Y from step 5 OPTIMIZATIONS: NULL
