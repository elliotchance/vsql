.. vernacular: checked

Q2XX: Access Paths
==================

.. contents::
   :local:
   :depth: 1

The optimizations of how vsql reads the rows of a table. See
:doc:`query-optimizations` for the codes, and for the tables of the examples.

.. list-table::
   :header-rows: 1

   * - Code
     - Description

   * - ``Q201``
     - Primary key.

   * - ``Q201-01``
     - Read only the rows in a range of the ``PRIMARY KEY``.

   * - ``Q202``
     - Index.

   * - ``Q202-01``
     - Read only the rows in a range of an index.

   * - ``Q202-02``
     - A scan is used instead of an index when reading the index takes more
       work.

   * - ``Q202-03``
     - An ``OR`` reads the rows of a key for each of its sides, without
       duplicate rows.

   * - ``Q203``
     - Covered conditions.

   * - ``Q203-01``
     - A condition that the range of a key covers is not checked again.

   * - ``Q204``
     - Early stop of a scan.

   * - ``Q204-01``
     - ``FETCH FIRST`` stops the read of a table when it has its rows.

   * - ``Q205``
     - Prefix of a string.

   * - ``Q205-01``
     - ``LIKE`` reads only the rows in the range of a key that starts with the
       prefix of the pattern.

   * - ``Q205-02``
     - ``STARTS_WITH`` reads only the rows in the range of a key that starts
       with the prefix.

Q201: Primary Key
-----------------

**Q201-01**: Read only the rows in a range of the ``PRIMARY KEY``.

1. The ``WHERE`` clause compares a column of the ``PRIMARY KEY`` with a value
   that is the same for each row, with ``=``, ``<``, ``<=``, ``>``, ``>=`` or
   ``BETWEEN``. The value can be on either side. The comparisons are joined by
   ``AND``. An ``OR`` makes a range only as in 3. The column can also have an
   integer constant added or subtracted, such as ``5 + b = 1005`` (which is
   ``b = 1000``), when the column and the value are also integers. That
   comparison is always applied again (see 8). ``LIKE`` and ``STARTS_WITH`` can
   also make a range (see Q205-01 and Q205-02).
2. ``NOT BETWEEN`` is not one range, and ``BETWEEN SYMMETRIC`` can have its
   bounds either way around, so neither makes a range.
3. An ``IN`` list, such as ``id IN (1, 2)``, reads a range for each of its
   values, in the order of the key. A value that is in the list more than one
   time is read one time, and a ``NULL`` is not read. A column compared with
   ``=`` uses the ``=``, and only the first ``IN`` list of the key is used. If
   a value cannot be used (see 6), the other conditions make the range.
   ``NOT IN`` does not make a range. An ``IN`` subquery makes a range only with
   Q103-04 (see :doc:`query-optimizations-q1xx`). An ``OR`` of ``=`` (or ``IN``
   lists) on the same column, such as ``id = 1 OR id = 2``, is the same as an
   ``IN`` list. An ``OR`` with a different column, or with another comparison,
   does not make a range, but each of its sides can have a key (see Q202-03).
4. With a ``PRIMARY KEY`` of more than one column, the columns compared with
   ``=`` must be the first ones. Then the next column can have a range.
5. The value can use literals, parameters, and the columns of a query that
   contains it (in a subquery, an outer reference has one value each time that
   the subquery runs).
6. A value that the column cannot hold exactly (such as ``1.5`` for an
   ``INTEGER``), or a value that fails (such as ``1 / 0``), is not used for the
   range. When it is the only condition, the step reads all of the rows. A
   ``NULL`` makes a range without rows, because a comparison with ``NULL`` is
   never true. When there is more than one bound on the same side, the tightest
   one is used.
7. A bound of ``>`` or ``<`` does not read the rows that are equal to it.
8. The ``WHERE`` clause is still applied to each row that is read, except for
   the comparisons that the range covers (see Q203-01). An ``IN`` list (or an
   ``OR``) is always applied again.
9. In a join, the ``WHERE`` clause also makes a range of a table that is never
   ``NULL``-extended. These tables are each side of an ``INNER JOIN``, the
   left side of a ``LEFT JOIN`` and the right side of a ``RIGHT JOIN``. The
   condition of a join
   makes a range of the other side (see :doc:`query-optimizations-q3xx`).
10. The code is on the ``PK_RANGE`` step.
11. When Q201-01 is off, vsql reads all of the rows of the table (or uses an
    index, see Q202-01), and the conditions are applied to each row. Q302-01
    needs Q201-01, so a join does not find its rows by the ``PRIMARY KEY``
    either. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT x FROM t WHERE id = 2');
   -- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01, Q203-01
   -- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL

Q202: Index
-----------

**Q202-01**: Read only the rows in a range of an index.

1. An index (see :doc:`create-index`) makes a range in the same way as the
   ``PRIMARY KEY`` (see Q201-01), for its columns, also for an ``IN`` list or
   an ``OR``. The rows are read in the order of the index. A range that reads
   more rows than a scan is not read (see Q202-02).
2. The ``PRIMARY KEY`` or more than one index can make a range. Then vsql uses
   the one with the most leading columns compared with ``=`` (and then a range
   of the next column). When they are the same, vsql uses the ``PRIMARY KEY``,
   then the index that is first by name.
3. A ``NULL`` is never in a range.
4. The code is on the ``INDEX_RANGE`` step. A read of all of an index (for its
   order, see :doc:`query-optimizations-q4xx`) does not have this code.
5. When Q202-01 is off, vsql reads all of the rows of the table (or uses the
   ``PRIMARY KEY``, see Q201-01). Q302-02 needs Q202-01, so a join does not find
   its rows by an index either. See :doc:`set-optimizations`.

.. code-block:: sql

   CREATE INDEX t_x ON t (x);
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = 20');
   -- STEP: 1 DESCRIPTION: Read T by index T_X where X = 20 OPTIMIZATIONS: Q202-01, Q203-01
   -- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL

**Q202-02**: A scan is used instead of an index when reading the index takes
more work.

1. The ``WHERE`` clause makes a range of an index (see Q202-01) of a table.
   The ``PRIMARY KEY`` is not used, because a read of it reads each row one
   time (see Q201-01).
2. Reading a row by an index is twice the work of reading it in a scan: vsql
   reads the index entry and then the row.
3. vsql estimates the rows of the range with the statistics of the table (see
   :doc:`vacuum`). When the estimate is more than half of the rows of the
   table, vsql reads all of the rows of the table instead.
4. The conditions are then applied to each row, as when Q202-01 is off. The
   rows are not in the order of the index. But an ``ORDER BY`` can still use
   the order of the index (see Q401-02), and then the code is not shown.
5. In a join, the same choice is made for the index of the inner side (see
   Q302-02), and then the join does not use the index. The code is not shown
   for a join.
6. The code is on the ``SCAN`` step.
7. When Q202-02 is off, vsql reads the range of the index. See
   :doc:`set-optimizations`.

.. code-block:: sql

   CREATE INDEX t_x ON t (x);
   VACUUM ANALYZE;
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x > 5');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q202-02
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 5 OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q202-03**: An ``OR`` reads the rows of a key for each of its sides, without
duplicate rows.

1. A part of the ``WHERE`` clause (see Q203-01) is an ``OR``, such as ``x = 20
   OR y = 'c'`` or ``id > 1 AND (x = 20 OR y = 'c')``. Also, no key makes a
   range for all of the ``WHERE`` clause (see Q201-01 and Q202-01). An ``OR`` of ``=`` on
   the same column of a key is one range of that key, so it does not need this.
2. Each side of the ``OR`` must make a range of the ``PRIMARY KEY`` or of an
   index, in the same way as a ``WHERE`` clause. A side with ``AND`` uses the
   key of its parts. When a side has no key, vsql reads all of the rows. The
   first such ``OR`` is used.
3. vsql reads the range of each side, one after the other. A row that a side
   before it already read is left out, so each row is there one time. The rows
   are not in the order of a key, so an ``ORDER BY`` sorts them.
4. The ``WHERE`` clause checks each row again.
5. When the ranges of the sides read more rows than a scan, after
   ``VACUUM ANALYZE`` (see Q202-02), vsql reads all of the rows instead.
6. The code is on the ``KEY_UNION`` step, with the code of the range of each
   side (Q201-01 or Q202-01). A join does not use it for the inner side.
7. When Q202-03 is off, vsql reads all of the rows of the table. When Q201-01
   or Q202-01 is off, each side also does not use that key. See
   :doc:`set-optimizations`.

.. code-block:: sql

   CREATE INDEX t_x ON t (x);
   CREATE INDEX t_y ON t (y);
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = 20 OR y = ''c''');
   -- STEP: 1 DESCRIPTION: Read T by index T_X where X = 20, then by index T_Y where Y = 'c', without a row that was already read OPTIMIZATIONS: Q202-01, Q202-03
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OR Y = 'c' OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

Q203: Covered Conditions
------------------------

**Q203-01**: A condition that the range of a key covers is not checked again.

1. A condition is one of the parts of the ``WHERE`` clause that are joined by
   ``AND``.
2. The range of the ``PRIMARY KEY`` (Q201-01) or of an index (Q202-01) covers a
   condition exactly when all of these are true:

   - The condition is ``=``, ``<``, ``<=``, ``>``, ``>=`` or ``BETWEEN`` of an
     integer column (``SMALLINT``, ``INTEGER`` or ``BIGINT``) with an integer
     value.
   - The column can hold the value.
   - The value uses only literals and parameters.
   - The range uses the condition.

   A ``<`` or ``>`` range does not read the keys that are equal to its bound
   (see Q201-01), so it is covered too.
3. The ``WHERE`` clause does not check a covered condition for each row. When
   each condition is covered, there is no ``FILTER`` step.
4. Other conditions are still checked. The values of the other data types
   (such as approximate numbers) are not always compared in the same way as
   their keys.
5. The code is on the ``PK_RANGE`` or ``INDEX_RANGE`` step.
6. When Q203-01 is off, each condition is checked again for each row that the
   range reads. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT x FROM t WHERE id >= 2 AND id < 3');
   -- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 AND ID < 3 OPTIMIZATIONS: Q201-01, Q203-01
   -- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL

Q204: Early Stop of a Scan
--------------------------

**Q204-01**: ``FETCH FIRST`` stops the read of a table when it has its rows.

1. The query reads all of a table (not a range of a key, a view or a derived
   table), then has only a ``WHERE`` clause and the select list, then a
   ``FETCH FIRST`` (with or without ``OFFSET``). There is no join, ``GROUP BY``,
   ``DISTINCT`` or ``ORDER BY`` before the ``FETCH FIRST``.
2. A ``FETCH FIRST`` with ``PERCENT`` or ``WITH TIES`` needs all of the rows, so
   it cannot stop the read.
3. vsql reads 1024 rows at a time, and sends them through the ``WHERE`` clause
   and the select list. It stops at the end of the batch that has the rows of
   the ``OFFSET`` and the ``FETCH FIRST``. Thus, it can read more rows than it
   needs, but not more than 1023 more.
4. A count that is not valid, or that is larger than the most rows that vsql can
   have, reads all of the rows. The ``FETCH FIRST`` then raises the same
   exception as without the optimization.
5. The code is on the ``SCAN`` step.
6. When Q204-01 is off, the table is read to its end, and ``FETCH FIRST`` keeps
   the first rows. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE y <> ''a'' FETCH FIRST 2 ROWS ONLY');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q204-01
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y <> 'a' OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 2 OPTIMIZATIONS: NULL
   -- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL

Q205: Prefix of a String
------------------------

Each predicate or function that has a prefix has its own code, because vsql
finds the prefix in a different way.

**Q205-01**: ``LIKE`` reads only the rows in the range of a key that starts
with the prefix of the pattern.

1. The ``WHERE`` clause has a ``LIKE`` of a column of the ``PRIMARY KEY`` (see
   Q201-01) or of an index (see Q202-01), such as ``s LIKE 'ab%'``. The column
   is a character string or a binary string.
2. The prefix is the characters of the pattern before the first wildcard. For
   example, it is ``ab`` for ``'ab%'``, ``'ab_d%'`` and ``'ab'``. A wildcard
   that is escaped with ``ESCAPE`` is a character of the prefix.
3. The pattern and the ``ESCAPE`` can use only literals and parameters.
4. vsql reads the keys that start with the prefix. The range can include other
   rows, because the trailing spaces of the prefix are not in the key. Thus,
   the ``WHERE`` clause always checks the condition again.
5. The condition is a range of its column. Thus, with a key of more than one
   column, the columns before it must be compared with ``=``.
6. These conditions do not make a range:

   - A pattern that starts with a wildcard, such as ``'%ab'``, or that has only
     spaces before its first wildcard.
   - ``NOT LIKE`` and ``ILIKE``.
   - ``LIKE`` of a column with a case-insensitive collation. ``LIKE`` matches
     ``ß`` with ``ss``, but the key of ``ß`` does not start with ``ss``.
   - A pattern with a different collation from the column.

7. A kept plan (see Q501-01) with a parameter uses the key also when the new
   value of the parameter has no prefix. Then vsql reads all of the key.
8. The code is on the ``PK_RANGE``, ``INDEX_RANGE`` or ``KEY_UNION`` step, with
   the code of the range (Q201-01 or Q202-01).
9. When Q205-01 is off, ``LIKE`` does not make a range. See
   :doc:`set-optimizations`.

.. code-block:: sql

   CREATE INDEX t_y ON t (y);
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE y LIKE ''b%''');
   -- STEP: 1 DESCRIPTION: Read T by index T_Y where Y LIKE 'b%' OPTIMIZATIONS: Q202-01, Q205-01
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y LIKE 'b%' OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q205-02**: ``STARTS_WITH`` reads only the rows in the range of a key that
starts with the prefix.

1. The ``WHERE`` clause has a ``STARTS_WITH`` of a column of the ``PRIMARY KEY``
   or of an index, such as ``STARTS_WITH(s, 'ab')``. The column is the first
   argument. It is a character string or a binary string.
2. The prefix is the second argument. It has no wildcards, and it can use only
   literals and parameters.
3. The range is the same as in Q205-01 (see 4, 5, 7 and 8 there).
4. These conditions do not make a range:

   - A prefix that is empty or has only spaces.
   - A prefix with a different collation from the column. But the column can
     have a case-insensitive collation, which is different from ``LIKE``.
   - An SQL function that is also named ``STARTS_WITH``.

5. When Q205-02 is off, ``STARTS_WITH`` does not make a range. See
   :doc:`set-optimizations`.

.. code-block:: sql

   CREATE INDEX t_y ON t (y);
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE STARTS_WITH(y, ''b'')');
   -- STEP: 1 DESCRIPTION: Read T by index T_Y where STARTS_WITH(Y, 'b') OPTIMIZATIONS: Q202-01, Q205-02
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where STARTS_WITH(Y, 'b') OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
