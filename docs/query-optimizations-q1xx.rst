Q1XX: Rewrites
==============

.. contents::
   :local:
   :depth: 1

The optimizations of expressions, subqueries and functions. See
:doc:`query-optimizations` for the codes, and for the tables of the examples.

.. list-table::
   :header-rows: 1

   * - Code
     - Description

   * - ``Q101``
     - Constant expressions.

   * - ``Q101-01``
     - A constant number is calculated one time.

   * - ``Q101-02``
     - A constant character string is calculated one time.

   * - ``Q101-03``
     - A constant binary string is calculated one time.

   * - ``Q101-04``
     - A constant datetime or interval is calculated one time.

   * - ``Q101-05``
     - A constant condition is calculated one time.

   * - ``Q101-06``
     - A ``CAST`` of a constant is calculated one time.

   * - ``Q101-07``
     - A constant ``JSON`` value is calculated one time.

   * - ``Q101-08``
     - A call of a ``DETERMINISTIC`` function that you created is calculated
       one time when its arguments are constants.

   * - ``Q102``
     - Unused columns.

   * - ``Q102-01``
     - A view or derived table does not calculate a column that the query does
       not use.

   * - ``Q103``
     - Subqueries.

   * - ``Q103-01``
     - A subquery without an outer reference is evaluated one time for each
       statement.

   * - ``Q103-02``
     - A correlated ``EXISTS`` reads its rows one time for each statement,
       into a hash table.

   * - ``Q103-03``
     - An ``IN`` subquery without an outer reference finds the value in a hash
       table of its rows.

   * - ``Q103-04``
     - An ``IN`` subquery without an outer reference reads a range of a key for
       each of its values.

   * - ``Q103-05``
     - A correlated subquery is evaluated one time for each value of its outer
       references.

   * - ``Q103-06``
     - A subquery that compares a column of a ``WITH`` query with an outer
       reference finds the rows in a hash table of the result.

   * - ``Q104``
     - Functions.

   * - ``Q104-01``
     - A ``DETERMINISTIC`` function that you created is calculated one time for
       each set of values of its arguments.

   * - ``Q104-02``
     - An SQL function without ``DETERMINISTIC`` or ``NOT DETERMINISTIC`` is
       optimized as ``DETERMINISTIC`` when its body is deterministic.

Q101: Constant Expressions
--------------------------

A constant expression is calculated one time. Each code of Q101 is for a kind
of constant expression, so the rules of this section are for each of them:

1. A constant expression has only literals, parameters, and operations on them
   that use only their operands, such as ``1 + 2``, ``CAST(:x AS INT)`` or
   ``ABS(-3)``. A literal or a parameter alone is not an operation, so it is not
   calculated. A string function, such as ``LOWER('B')`` or ``SUBSTRING('abc'
   FROM 2)``, and a concatenation are also operations on their operands.
   So is a call of a function that you created with ``DETERMINISTIC``, such
   as ``vat(100)`` (see Q101-08).
2. vsql calculates it when it compiles the expression, and each row then uses
   that value. The value keeps its data type, so ``1.5 + 1.5`` is still a
   ``NUMERIC``.
3. An error of the expression (such as ``1 / 0``) is not raised when vsql
   compiles it. The expression raises the same error each time that vsql
   evaluates it. Thus, the error occurs only if there is a row, the same as
   without the optimization.
4. A warning of the expression (such as of ``CAST('abc' AS VARCHAR(1))``)
   is not added when vsql compiles it. The expression adds the same warnings
   each time that vsql evaluates it. Thus, there is a warning for each row, the
   same as without the optimization.
5. A constant expression that uses a parameter of a plan that vsql kept (see
   :doc:`query-optimizations-q5xx`) is calculated again each time that the plan
   runs.
6. The code is on the ``FILTER`` step of a ``WHERE`` clause that has a constant
   expression. vsql also calculates a constant expression one time in the
   other parts of a query, but those steps do not show the code.
7. A ``CAST`` has code Q101-06, and a call of a function that you created has
   code Q101-08. Each other constant expression has the code
   of the data type of its value, also when it is a function, such as
   ``ABS(-3)`` (Q101-01). A constant expression can be in a larger constant
   expression, such as ``1 + 2`` in ``CAST(1 + 2 AS BIGINT)``. Then vsql
   calculates the larger one, so the code is for the larger one (Q101-06).
8. The description of the ``FILTER`` step shows the value instead of the
   expression, such as ``X = 20`` for ``x = 10 + 10``. The description of a
   range of a key (see :doc:`query-optimizations-q2xx`) also shows the value.
   An expression that uses
   a parameter of a plan that vsql kept, or that raises an error, is shown as
   it is.
9. When a code of Q101 is off, a constant expression of its kind is calculated
   again for each row, and the description shows the expression. A constant
   expression in it can still be calculated one time, if its own code is on.
   For example, when Q101-06 is off, ``CAST(1 + 2 AS BIGINT)`` is calculated
   for each row, but ``1 + 2`` is calculated one time (Q101-01). Also, a
   constant expression of a kind that is off can be in a larger constant
   expression of a kind that is on. vsql calculates the larger one one time.
   For example,
   when Q101-06 is off, ``CAST(1 + 2 AS BIGINT) * 10`` is still calculated one
   time (Q101-01). See :doc:`set-optimizations`.

**Q101-01**: A constant number is calculated one time.

1. The value is a ``SMALLINT``, ``INTEGER``, ``BIGINT``, ``REAL``, ``DOUBLE
   PRECISION``, ``DECIMAL``, ``NUMERIC`` or ``DECFLOAT``.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = 10 + 10');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-01
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q101-02**: A constant character string is calculated one time.

1. The value is a ``CHARACTER``, ``CHARACTER VARYING`` or ``CHARACTER LARGE
   OBJECT``.
2. A function that can add a warning, such as ``UPPER`` (which can truncate
   its result), is also calculated one time. Its warnings are added for each
   row (see rule 4 of Q101).

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE y = ''a'' || ''b''');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'ab' OPTIMIZATIONS: Q101-02
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q101-03**: A constant binary string is calculated one time.

1. The value is a ``BINARY``, ``BINARY VARYING`` or ``BINARY LARGE OBJECT``.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE HEX_TO_BINARY(y) = X''01'' || X''02''');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where HEX_TO_BINARY(Y) = X'0102' OPTIMIZATIONS: Q101-03
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q101-04**: A constant datetime or interval is calculated one time.

1. The value is a ``DATE``, ``TIME``, ``TIMESTAMP`` (with or without a time
   zone) or ``INTERVAL``.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t
   WHERE DATE ''2020-01-01'' + x * INTERVAL ''1'' DAY < DATE ''2020-01-01'' + INTERVAL ''1'' MONTH');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where DATE '2020-01-01' + X * INTERVAL '1' DAY(2) < DATE '2020-02-01' OPTIMIZATIONS: Q101-04
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q101-05**: A constant condition is calculated one time.

1. The value is a ``BOOLEAN``, such as a comparison of constants.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = 10 OR 1 = 2');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 OR FALSE OPTIMIZATIONS: Q101-05
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q101-06**: A ``CAST`` of a constant is calculated one time.

1. A ``CAST`` to a character or binary string is also calculated one time,
   when it truncates the value. Its warning is added for each row (see rule 4
   of Q101).
2. A ``CAST`` with a ``FORMAT`` is not constant.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = CAST(''20'' AS INT)');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-06
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q101-07**: A constant ``JSON`` value is calculated one time.

1. The value is a ``JSON``, such as ``JSON('[1, 2]')``, which is parsed one
   time.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE JSON(y) = JSON(''[1, 2]'')');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where JSON(Y) = JSON('[1,2]') OPTIMIZATIONS: Q101-07
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q101-08**: A call of a ``DETERMINISTIC`` function that you created is
calculated one time when its arguments are constants.

1. The function is one that you created with ``DETERMINISTIC`` (see
   :doc:`create-function`). A function that is ``NOT DETERMINISTIC``, which is
   the default, is calculated for each row.
2. This includes a function of the V API or ``VSQLCreateFunction``. vsql cannot
   check that such a function is really deterministic. If it is not, each row
   gets the value of the call that vsql made when it compiled the statement.
3. vsql compiles the expressions of a statement more than one time, so the
   function can be called a small number of times for one statement. The
   number does not increase with the number of rows.
4. The code is for the call itself, such as ``twice(10)``. A larger constant
   expression that contains the call, such as ``twice(10) + 1``, has its own
   code (Q101-01).
5. When Q101-08 is off, the call is not a constant expression. Thus, a larger
   expression that contains it is not calculated one time, and the function is
   called for each row. This is different from rule 9 of the other codes.

.. code-block:: sql

   CREATE FUNCTION twice(n INT) RETURNS INT CONTAINS SQL DETERMINISTIC RETURN n * 2;
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x = twice(5 + 5)');
   -- msg: CREATE FUNCTION 1
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-08
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

Q102: Unused Columns
--------------------

**Q102-01**: A view or derived table does not calculate a column that the
query does not use.

1. The view or derived table can be the only table in the ``FROM`` clause, or a
   table of a join. A join must not have a ``USING``, a ``NATURAL`` or a
   ``JSON_TABLE``. The table can be the query of a ``WITH`` only when the
   statement reads its name one time. All of the reads of a ``WITH`` query have
   the same result.
2. After the view or the join, the query has only a ``WHERE`` clause, the
   select list, an ``ORDER BY`` and a ``FETCH FIRST``. It can also have a
   ``GROUP BY`` and ``HAVING`` clause, and window functions. A column that none
   of them refer to is not used, unless a join condition refers to it. The
   ``PARTITION BY`` and ``ORDER BY`` of a window function are used, also when the
   query does not use its result. A subquery uses the columns that are its outer
   references, such as ``v.id`` in
   ``(SELECT COUNT(*) FROM u WHERE u.t_id = v.id)``.
3. The query of the view ends with a select list. It has no ``DISTINCT``,
   ``GROUP BY`` or aggregate function, because a different column can make
   different rows. A set operation (such as ``UNION``) does not end with a
   select list.
4. The column is not calculated, so its value is ``NULL``. The query of a view
   that reads a view can then also leave out the columns of that view.
5. **You can see it:** an error that only a column that is not used raises,
   such as a division by zero, does not occur. This is permitted, because the
   order in which vsql evaluates the parts of a query is
   implementation-dependent.
6. The code is on the ``PROJECT`` step of the select list of the view.
7. When Q102-01 is off, each column of the view or derived table is calculated.
   Thus, an error in a column that the query does not use, such as a division
   by zero, is raised. See :doc:`set-optimizations`.

.. code-block:: sql

   CREATE VIEW v AS SELECT id, x / 0 AS z FROM t;
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM v');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: Q102-01
   -- STEP: 3 DESCRIPTION: Use the rows of step 2 as V OPTIMIZATIONS: NULL
   -- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL

Q103: Subqueries
----------------

**Q103-01**: A subquery without an outer reference is evaluated one time for
each statement.

1. A subquery has an outer reference when it (or a subquery in it) refers to a
   column of a query that contains it. A reference to an aggregate function of
   that query is also an outer reference.
2. Some subqueries have no outer reference, and no function that can have a
   different value each time (such as ``RANDOM()``). Such a subquery has the
   same result for each row. vsql evaluates it the first time, and each row
   uses that result.
3. Each statement evaluates it again, so a statement that runs again sees the
   rows of the tables then.
4. The code is on the ``FILTER`` step of a ``WHERE`` clause that has the
   subquery. A subquery in the other parts of a query is also evaluated one
   time, but those steps do not show the code.
5. When Q103-01 is off, the subquery is evaluated again for each row. See
   :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x > (SELECT MIN(t_id) FROM u)');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT MIN(T_ID) FROM U) OPTIMIZATIONS: Q103-01
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q103-02**: A correlated ``EXISTS`` reads its rows one time for each
statement, into a hash table.

1. The ``EXISTS`` is ``EXISTS (SELECT ... FROM ... WHERE ...)``, where each
   outer reference is in a comparison with ``=`` to a column of the subquery,
   such as ``u.t_id = t.id``.
2. The subquery has a select list of ``*``, or of only columns and literals. It
   has no ``GROUP BY``, ``HAVING``, aggregate function, ``ORDER BY``,
   ``OFFSET`` or ``FETCH FIRST``.
3. The ``WHERE`` of the subquery is only comparisons joined by ``AND``. Each
   comparison that is not with an outer reference uses only columns of the
   subquery and literals.
4. Each column of the subquery that is compared with an outer reference must
   have the same hash value as the outer reference for equal values. Its data
   type gives the hash value.
5. vsql reads the rows of the subquery one time for each statement, without the
   comparisons with the outer references. It keeps their values in a hash
   table. Each row of the query then finds its values in the hash table. The
   result is the same as the subquery.
6. It is not used while vsql flags the statement (see :doc:`sql-flagging`).
7. The code is on the ``FILTER`` step of the ``WHERE`` clause that has the
   ``EXISTS``.
8. When Q103-02 is off, the subquery of the ``EXISTS`` is evaluated again for
   each row. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id = t.id)');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID) OPTIMIZATIONS: Q103-02
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q103-03**: An ``IN`` subquery without an outer reference finds the value in a
hash table of its rows.

1. The subquery is evaluated one time for each statement (see Q103-01).
2. For equal values, each column of the subquery must have the same hash value
   as the value that ``IN`` compares with it. The hash value comes from the
   data type.
3. vsql puts the rows of the subquery in a hash table one time for each
   statement. Each row of the query then compares its value only with the rows
   that have the same hash value. It also compares it with the rows that have
   a ``NULL``. Thus, the result is the same, also when it is ``UNKNOWN``.
4. A value that has a ``NULL`` is compared with all of the rows.
5. It is also used for ``NOT IN``.
6. The code is on the ``FILTER`` step of the ``WHERE`` clause that has the
   ``IN``.
7. When Q103-03 is off, the value is compared with each row of the subquery.
   See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x IN (SELECT t_id * 10 FROM u)');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IN (SELECT T_ID * 10 FROM U) OPTIMIZATIONS: Q103-01, Q103-03
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q103-04**: An ``IN`` subquery without an outer reference reads a range of a
key for each of its values.

1. The ``WHERE`` clause has ``column IN (SELECT ...)``, where the column is a
   column of the ``PRIMARY KEY`` or of an index. It makes a range in the same
   way as an ``IN`` list (see :doc:`query-optimizations-q2xx`). The subquery
   must be evaluated one time for each statement (see Q103-01).
2. vsql evaluates the subquery before it reads the table. Then it reads the
   range of each value of the subquery, in the order of the key, the same as
   for an ``IN`` list (see Q201-01). A value that is in the subquery more than
   one time is read one time, and a ``NULL`` is not read.
3. A row that vsql does not read has a value that is not equal to a value of
   the subquery. Thus, ``IN`` is ``FALSE`` or ``UNKNOWN`` for it. The ``WHERE`` clause
   keeps only the rows where it is ``TRUE``, so the result is the same.
4. If the key cannot use a value exactly, or the subquery fails, vsql reads the
   one range of the other conditions. The ``WHERE`` clause always checks the
   ``IN`` again, so it raises the error of the subquery.
5. ``NOT IN`` does not make a range.
6. The rows that the subquery reads are in the ``PK_RANGE`` or ``INDEX_RANGE``
   step. The code is on that step.
7. When Q103-04 is off, an ``IN`` subquery does not make a range. See
   :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT x FROM t WHERE id IN (SELECT t_id FROM u)');
   -- STEP: 1 DESCRIPTION: Read T by its primary key where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-04, Q201-01
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-01, Q103-03
   -- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL

**Q103-05**: A correlated subquery is evaluated one time for each value of its
outer references.

1. A correlated subquery has an outer reference (see Q103-01). The outer
   references are the columns of the queries that contain it, also when they
   are in a subquery in it. Two rows with the same values in those columns
   have the same result of the subquery.
2. vsql evaluates the subquery the first time for each set of values, and
   keeps the result. A row with the same values then uses that result. A
   ``NULL`` is a value here, so two rows with ``NULL`` use the same result.
   Two values are the same only when they have the same data type and the
   same text. For example, ``'a'`` and ``'A'`` are different values, also when
   a collation makes them equal.
3. vsql evaluates the subquery again for each row when it has a function that
   can have a different value each time (such as ``RANDOM()``). This is also
   true for an aggregate function of a query that contains the subquery.
4. Each statement evaluates it again. A statement keeps at most 10,000 results,
   and at most 100,000 rows in them, for each subquery. After that, a new set
   of values evaluates the subquery, but vsql does not keep the result.
5. The code is on the ``FILTER`` step of a ``WHERE`` clause that has the
   subquery. A subquery in the other parts of a query also uses this
   optimization, but those steps do not show the code.
6. When Q103-05 is off, the subquery is evaluated again for each row. See
   :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE x > (SELECT COUNT(*) FROM u WHERE u.t_id = t.x)');
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT COUNT(*) FROM U WHERE U.T_ID = T.X) OPTIMIZATIONS: Q103-05
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q103-06**: A subquery that compares a column of a ``WITH`` query with an
outer reference finds the rows in a hash table of the result.

1. The subquery reads only the ``WITH`` query, such as ``FROM m AS b``. Its
   ``WHERE`` clause compares a column of the ``WITH`` query with ``=`` to an
   outer reference, such as ``b.t_id = a.t_id``. ``AND`` joins this comparison
   to the rest of the ``WHERE`` clause. The outer reference has the rules of a
   key (see :doc:`explain`). Equal values of its data type and of the column
   must have the same hash value.
2. vsql runs the query of a ``WITH`` one time for each statement. All of the
   names that read it share the result (see :doc:`select`). But the subquery
   runs again for each row of the query that contains it.
3. The first time that the subquery runs, vsql puts the rows of the result in a
   hash table by the values of those columns. Each time that the subquery runs,
   it reads only the rows with the hash value of the outer references. Two
   reads that compare different columns have different hash tables.
4. A row that is not read has a value that is not equal to the outer reference,
   or a ``NULL``. Thus, ``=`` is not ``TRUE`` for it. The ``WHERE`` clause is
   still applied to each row that is read, so the result is the same. An outer
   reference that is ``NULL`` reads no rows.
5. When vsql cannot make the hash value (such as for a ``DECIMAL`` that is too
   large for a ``DOUBLE PRECISION``), the subquery reads all of the rows.
6. The steps of a subquery are not in the plan. The code is on the ``FILTER``
   step of the ``WHERE`` clause that has the subquery.
7. When Q103-06 is off, the subquery reads all of the rows of the result each
   time that it runs. See :doc:`set-optimizations`.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('WITH m AS (SELECT id, t_id FROM u) SELECT id FROM m AS a WHERE (SELECT COUNT(*) FROM m AS b WHERE b.t_id = a.t_id) > 1');
   -- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Calculate ID, T_ID from step 1 OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Use the rows of step 2 as A OPTIMIZATIONS: NULL
   -- STEP: 4 DESCRIPTION: Keep the rows of step 3 where (SELECT COUNT(*) FROM (SELECT ID, T_ID FROM U) AS B WHERE B.T_ID = A.T_ID) > 1 OPTIMIZATIONS: Q103-05, Q103-06
   -- STEP: 5 DESCRIPTION: Calculate ID from step 4 OPTIMIZATIONS: NULL

Q104: Functions
---------------

**Q104-01**: A ``DETERMINISTIC`` function that you created is calculated one
time for each set of values of its arguments.

1. The function is one that you created with ``DETERMINISTIC`` (see
   :doc:`create-function`). This includes a function of the V API or
   ``VSQLCreateFunction``. vsql cannot check that such a function is really
   deterministic. If it is not, a row can get the result of an earlier row.
2. vsql calculates the function the first time for each set of values of its
   arguments, and keeps the result. A call with the same values then uses that
   result. A ``NULL`` is a value here. Two values are the same only when they
   have the same data type and the same text. For example, ``'a'`` and ``'A'``
   are different values, also when a collation makes them equal.
3. All of the calls of the function in a statement use the same results. Thus,
   ``SELECT twice(x), twice(x) + 1`` calculates the function one time for each
   row.
4. vsql does not keep a result that adds a warning, so each row adds the
   warning. It also does not keep an error.
5. Each statement calculates the function again. A statement keeps at most
   10,000 results for each function, and at most 1,000,000 octets of arguments
   and results. After that, a new set of values calculates the function, but
   vsql does not keep the result.
6. vsql counts how many of the first 1,000 calls of a function found a result.
   If it is less than 1 of each 8, vsql does not keep more results of that
   function in the statement. Most of the rows then have different values, and
   to look for a result is only more work.
7. A call with constant arguments is a constant expression (Q101-08), which
   does not use this optimization.
8. The code is on the ``FILTER`` step of a ``WHERE`` clause that has the
   function. A function in the other parts of a query also uses this
   optimization, but those steps do not show the code.
9. When Q104-01 is off, the function is calculated for each row. See
   :doc:`set-optimizations`.

.. code-block:: sql

   CREATE FUNCTION twice(n INT) RETURNS INT CONTAINS SQL DETERMINISTIC RETURN n * 2;
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE twice(x) = 20');
   -- msg: CREATE FUNCTION 1
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where TWICE(X) = 20 OPTIMIZATIONS: Q104-01
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

**Q104-02**: An SQL function without ``DETERMINISTIC`` or ``NOT DETERMINISTIC``
is optimized as ``DETERMINISTIC`` when its body is deterministic.

1. ``NOT DETERMINISTIC`` is the default of ``CREATE FUNCTION``, so most
   functions do not say that they are deterministic. vsql checks the body of
   such a function in the same way as for ``DETERMINISTIC``. The body cannot
   have a source of non-determinism, such as ``CURRENT_TIMESTAMP``,
   ``RANDOM()`` or a function that is not deterministic (see
   :doc:`create-function`).
2. If the body is deterministic, the optimizations of a ``DETERMINISTIC``
   function (Q101-08 and Q104-01) apply to the function. Two calls with the
   same arguments are also the same expression.
3. The body can call a function that this optimization also applies to.
4. The function is still ``NOT DETERMINISTIC``. Thus, a ``CHECK`` constraint,
   a generated column, a view with ``CHECK OPTION`` and a ``DETERMINISTIC``
   function cannot call it, and ``IS_DETERMINISTIC`` is ``NO``.
5. A function with an explicit ``NOT DETERMINISTIC`` does not use this
   optimization, also when its body is deterministic.
6. It is not for a function of the V API or ``VSQLCreateFunction``, because
   vsql cannot check those.
7. The code is on the ``FILTER`` step of a ``WHERE`` clause that calls the
   function. A call that vsql calculated one time shows only Q101-08.
8. When Q104-02 is off, the function is calculated for each row. See
   :doc:`set-optimizations`.

.. code-block:: sql

   CREATE FUNCTION half(n INT) RETURNS INT CONTAINS SQL RETURN n / 2;
   SELECT step, description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE half(x) = 10');
   -- msg: CREATE FUNCTION 1
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where HALF(X) = 10 OPTIMIZATIONS: Q104-01, Q104-02
   -- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
