EXPLAIN
=======

``EXPLAIN`` can be placed before a ``SELECT``, ``VALUES``, ``UPDATE`` or
``DELETE`` to return the plan that the query planner chose, without running
the statement. This is useful for debugging query performance.

.. contents::

Syntax
------

.. code-block:: text

  EXPLAIN <statement>

The plan is a list of steps, in the order that they run. A step that uses the
rows of an earlier step names it by its number, so a join or a subquery is
still one list.

The ``EXPLAIN`` statement is a shorthand for a query of the
:ref:`EXPLAIN table function <functions-diagnostics:EXPLAIN>`, which has all of the
columns of the plan (see `Output`_):

.. code-block:: sql

   SELECT step, description
   FROM EXPLAIN('<statement>')
   ORDER BY step

With ``vsql cli -autocommit=false``, ``EXPLAIN`` starts an SQL-transaction
like the statement it explains would, so it uses up a ``SET TRANSACTION``.
Otherwise (with autocommit, the default) it doesn't, because the statement isn't
run, so the ``SET TRANSACTION`` is still used by the next statement.

Output
------

Each step of the plan is a row with these columns. The ``EXPLAIN`` statement
shows only ``STEP`` and ``DESCRIPTION``. The descriptions are meant for people
to read, and may change between versions. The other columns have a fixed
meaning, so programs can read them:

- ``STEP INTEGER``: the number of the step, in the order that they run.
- ``OPERATOR VARCHAR``: what the step does, such as ``SCAN`` (every row of a
  table), ``PK_RANGE``, ``INDEX_RANGE``, ``KEY_UNION`` (the keys of the
  sides of an ``OR``), ``FILTER``, ``PROJECT``, ``SORT``,
  ``LIMIT``, ``AGGREGATE``, ``HASH_AGGREGATE``, ``WINDOW``, ``DISTINCT``,
  ``NL_JOIN``, ``INDEX_NL_JOIN``, ``HASH_BUILD`` or ``HASH_JOIN``.
- ``INPUT_1 INTEGER`` and ``INPUT_2 INTEGER``: the steps whose rows it uses, or
  ``NULL``.
- ``JOIN_TYPE VARCHAR``: ``INNER``, ``LEFT``, ``RIGHT`` or ``FULL`` for a join.
- ``OBJECT_NAME VARCHAR``: the table or index that it reads.
- ``PREDICATE VARCHAR``: its condition, as SQL.
- ``BLOCKING BOOLEAN``: ``TRUE`` when it must have all of its input rows before
  it can give a row, such as a sort.
- ``DESCRIPTION VARCHAR``: the description that the ``EXPLAIN`` statement
  shows. When the step has an estimate, it ends with the estimated rows and
  cost (see `Estimated Rows`_).
- ``ESTIMATED_ROWS BIGINT``: the number of rows that the step is expected to
  give each time that it runs, from the statistics of the tables (see
  `Estimated Rows`_). It's ``NULL`` without statistics.
- ``ESTIMATED_LOOPS BIGINT``, ``ESTIMATED_ROWS_READ BIGINT``,
  ``ESTIMATED_PAGES_READ BIGINT``, ``ESTIMATED_EVALUATIONS BIGINT``,
  ``ESTIMATED_HASH_PROBES BIGINT`` and ``ESTIMATED_COST DOUBLE PRECISION``:
  the loops, work and cost that the step is expected to have, to compare with
  the ``ACTUAL_`` columns (see `Estimated Work and Cost`_).
- ``ESTIMATE_SOURCE VARCHAR``: ``STATISTICS`` when ``ESTIMATED_ROWS`` comes
  from the statistics, ``DEFAULT`` when part of it is a guess, or ``NULL``
  without an estimate (see `Estimated Rows`_).
- ``ESTIMATE_ERROR DOUBLE PRECISION``: how far ``ESTIMATED_ROWS`` was from the
  rows that the step gave (see `After a Statement Runs`_). It's always
  ``NULL`` in ``EXPLAIN()``.
- ``OPTIMIZATIONS VARCHAR``: the codes of the query optimizations of the step,
  sorted and separated by ``,`` (such as ``Q201-01, Q203-01``), or ``NULL``
  when it has none. Each code always means the same optimization (see
  :doc:`query-optimizations`).
- ``ACTUAL_ROWS BIGINT``, ``ACTUAL_LOOPS BIGINT``, ``ACTUAL_TIME DOUBLE
  PRECISION``, ``ACTUAL_WAIT_TIME DOUBLE PRECISION`` and the ``BIGINT`` columns of the work of the step
  (``ACTUAL_ROWS_READ`` to ``ACTUAL_ALLOCATED_BYTES``) and ``ACTUAL_COST DOUBLE
  PRECISION``: what happened when the step ran (see `After a Statement Runs`_).
  They're always ``NULL`` in ``EXPLAIN()``, because it doesn't run the statement.
- ``STATEMENT_TIME DOUBLE PRECISION``, ``PLAN_TIME DOUBLE PRECISION``,
  ``LOCK_WAIT_TIME DOUBLE PRECISION``, ``IO_WAIT_TIME DOUBLE PRECISION`` and
  ``SLEEP_TIME DOUBLE PRECISION``: the times of the statement (see `After a
  Statement Runs`_). They're always ``NULL`` in ``EXPLAIN()``.
- ``ERROR_CODE VARCHAR`` and ``ERROR_MESSAGE VARCHAR``: the error of the
  statement (see `After a Statement Runs`_). They're always ``NULL`` in
  ``EXPLAIN()``.

.. code-block:: sql

   SELECT step, operator, input_1, object_name
   FROM EXPLAIN('SELECT name FROM products WHERE price > 10 ORDER BY name');
   -- STEP: 1 OPERATOR: INDEX_RANGE INPUT_1: NULL OBJECT_NAME: ":memory:".PUBLIC.PRODUCTS_PRICE
   -- STEP: 2 OPERATOR: FILTER INPUT_1: 1 OBJECT_NAME: NULL
   -- STEP: 3 OPERATOR: SORT INPUT_1: 2 OBJECT_NAME: NULL
   -- STEP: 4 OPERATOR: PROJECT INPUT_1: 3 OBJECT_NAME: NULL

Examples
--------

These examples use this table:

.. code-block:: sql

   CREATE TABLE products (
     product_id INT NOT NULL,
     name VARCHAR(50),
     price NUMERIC(10, 2),
     PRIMARY KEY (product_id)
   );

Without a key that the ``WHERE`` clause can use, every row of the table is
read:

.. code-block:: sql

   EXPLAIN SELECT name FROM products
   WHERE price > 10
   ORDER BY name
   FETCH FIRST 2 ROWS ONLY;
   -- STEP: 1 DESCRIPTION: Read all of PRODUCTS
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where PRICE > 10
   -- STEP: 3 DESCRIPTION: Sort the rows of step 2 by NAME ASC
   -- STEP: 4 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 3
   -- STEP: 5 DESCRIPTION: Calculate NAME from step 4

A ``PRIMARY KEY`` only reads the rows in a range of the key. It's used when
the ``WHERE`` clause compares columns of the key with a value that's the same for
every row (such as ``=``, ``<``, ``>=`` or ``BETWEEN``), and those comparisons are
joined by ``AND``. With a ``PRIMARY KEY`` of more than one column, the columns
compared with ``=`` must be the first ones, then the next column can have a range.
The ``WHERE`` clause is still applied to each row that's read, without the
comparisons that the range already covers exactly. Those are only comparisons
with ``=``, ``<``, ``<=``, ``>``, ``>=`` or ``BETWEEN`` of an integer column
(``SMALLINT``, ``INTEGER`` or ``BIGINT``) with an integer value that the column
can hold, that only uses literals and parameters, and that's used for the
range. Other types (such as strings or approximate numbers) aren't always
compared in the same way as their keys, so they're always applied again:

.. code-block:: sql

   EXPLAIN DELETE FROM products
   WHERE product_id >= 100 AND product_id < 200 AND price > 10;
   -- STEP: 1 DESCRIPTION: Read PRODUCTS by its primary key where PRODUCT_ID >= 100 AND PRODUCT_ID < 200
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where PRICE > 10

An ``INDEX`` (see :doc:`create-index`) is used in the same way, for its columns.
It reads the range of the index, then the row of each entry, in the order of the
index:

.. code-block:: sql

   CREATE INDEX products_price ON products (price);
   EXPLAIN SELECT name FROM products
   WHERE price BETWEEN 10 AND 20;
   -- STEP: 1 DESCRIPTION: Read PRODUCTS by index PRODUCTS_PRICE where PRICE >= 10 AND PRICE <= 20
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where PRICE BETWEEN 10 AND 20
   -- STEP: 3 DESCRIPTION: Calculate NAME from step 2

In a subquery, the value can also be a column of a query that contains it,
such as ``p.price`` below. The subquery runs again for each row of
``products``, so it only reads the rows of the index that have that price. The
column must have the name of its table (or correlation name) before it, and
that name can't also be a table of the subquery:

.. code-block:: sql

   SELECT p.name, (SELECT COUNT(*) FROM products WHERE products.price = p.price)
   FROM products AS p;

A ``WHERE`` clause on a view or a derived table can also use a key of the table
that its query reads. Each comparison (joined by ``AND``) of a column of the view
with a value is also applied in the query of the view, when that column is a
column of the table (not an expression). A comparison can be ``=``, ``<>``,
``<``, ``>``, ``<=``, ``>=``, ``BETWEEN``, ``IN`` with a list of values,
``LIKE``, ``ILIKE``, ``SIMILAR TO`` or ``IS NULL``, also with ``NOT`` (such as
``NOT LIKE``).
Thus, only those rows are calculated, which is faster when the view has a
subquery in its select list, even when no key can be used.
This works when the query reads one table, without ``GROUP BY``, ``HAVING``,
``DISTINCT``, an aggregate function, ``OFFSET`` or ``FETCH``. The whole
``WHERE`` clause is still applied to the rows of the view:

.. code-block:: sql

   CREATE VIEW product_names AS
   SELECT p.product_id AS id, UPPER(p.name) AS upper_name FROM products AS p;
   EXPLAIN SELECT * FROM product_names WHERE id = 100;
   -- STEP: 1 DESCRIPTION: Read PRODUCTS by its primary key where P.PRODUCT_ID = 100
   -- STEP: 2 DESCRIPTION: Use the rows of step 1 as P
   -- STEP: 3 DESCRIPTION: Calculate ID, UPPER_NAME from step 2
   -- STEP: 4 DESCRIPTION: Use the rows of step 3 as PRODUCT_NAMES
   -- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID = 100
   -- STEP: 6 DESCRIPTION: Calculate ID, UPPER_NAME from step 5

In the same way, the ``ORDER BY``, ``OFFSET`` and ``FETCH FIRST`` of a query of
a view or a derived table are also applied in the query of the view. Then only
the rows that are kept are calculated. This works when the sort key, and the
expression of each column of the view that it uses, have the same value each
time (they can't use ``RANDOM()``, a subquery or a parameter). The query must not have ``DISTINCT``, ``GROUP BY``, an aggregate
function or ``FETCH FIRST`` with ``PERCENT``, and the query of the view must not
have ``GROUP BY``, ``DISTINCT``, an aggregate function, ``OFFSET``,
``FETCH FIRST`` or ``UNION``. All of the ``WHERE`` clause must also be applied
in the query of the view (see above). The query of the view keeps the rows that
``OFFSET`` skips, which the query then skips:

.. code-block:: sql

   CREATE VIEW product_orders AS
   SELECT p.name, p.price,
     (SELECT COUNT(*) FROM orders o WHERE o.product_id = p.product_id) AS order_count
   FROM products AS p;
   EXPLAIN SELECT * FROM product_orders ORDER BY price DESC FETCH FIRST 3 ROWS ONLY;
   -- STEP: 1 DESCRIPTION: Read all of PRODUCTS
   -- STEP: 2 DESCRIPTION: Use the rows of step 1 as P
   -- STEP: 3 DESCRIPTION: Sort the rows of step 2 by PRICE DESC
   -- STEP: 4 DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 3
   -- STEP: 5 DESCRIPTION: Calculate NAME, PRICE, ORDER_COUNT from step 4
   -- STEP: 6 DESCRIPTION: Use the rows of step 5 as PRODUCT_ORDERS
   -- STEP: 7 DESCRIPTION: Sort the rows of step 6 by PRICE DESC
   -- STEP: 8 DESCRIPTION: Keep FETCH FIRST 3 ROWS ONLY of step 7
   -- STEP: 9 DESCRIPTION: Calculate NAME, PRICE, ORDER_COUNT from step 8

When the ``PRIMARY KEY`` or more than one index could be used, the one with the
most leading columns compared with ``=`` (and then a range of the next column)
is used. The ``PRIMARY KEY`` is used when they're the same, then the index
that's first by name.

There's no sort step in the plan when the rows are already read in that order.
A table is read in the order of its ``PRIMARY KEY``, and an index in the order
of the index. This works when the
query reads one table (without a correlation name, ``GROUP BY`` or aggregate
function) and each sort key is a column of the table, in the same order and
direction as the leading columns of the key. A column that the ``WHERE`` clause
compares with ``=`` (that's used for the range) can be left out. When the
``WHERE`` clause doesn't use a key, an index in the order of the sort keys is
read instead of the table:

.. code-block:: sql

   CREATE INDEX products_price_name ON products (price DESC, name);
   EXPLAIN SELECT name FROM products
   ORDER BY price DESC, name
   FETCH FIRST 2 ROWS ONLY;
   -- STEP: 1 DESCRIPTION: Read PRODUCTS by index PRODUCTS_PRICE_NAME
   -- STEP: 2 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 1
   -- STEP: 3 DESCRIPTION: Calculate NAME from step 2

A join reads every row of one side (the left side, or the right side of a
``RIGHT JOIN``) and, for each of them, the rows of the other side that can match
it. When the other side is a table, its ``PRIMARY KEY`` or an index is used in
the same way, with the join condition instead of the ``WHERE`` clause. The
values that the columns of the key are compared with can also use the columns
of the first side. The whole join condition is still applied to each pair of
rows:

.. code-block:: sql

   CREATE TABLE orders (order_id INT PRIMARY KEY, product_id INT, quantity INT);
   EXPLAIN SELECT name, quantity FROM orders
   JOIN products ON products.product_id = orders.product_id;
   -- STEP: 1 DESCRIPTION: Read all of ORDERS
   -- STEP: 2 DESCRIPTION: Read PRODUCTS by its primary key where PRODUCTS.PRODUCT_ID = ORDERS.PRODUCT_ID
   -- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of PRODUCTS found by its primary key where PRODUCTS.PRODUCT_ID = ORDERS.PRODUCT_ID
   -- STEP: 4 DESCRIPTION: Calculate NAME, QUANTITY from step 3

A row of the first side with a ``NULL`` in one of those values can't match any
row, so none are read for it.

When the other side can't use a key, but the join condition compares a column
of each side with ``=`` (joined by ``AND`` to the rest of the condition), a
hash table of the rows of the other side is built first. Each row of the first
side is then compared only with the rows that have the same values in those
columns, instead of every row. The whole join condition is still applied to
each pair of rows:

.. code-block:: sql

   CREATE TABLE stock (product_id INT, warehouse VARCHAR(10));
   EXPLAIN SELECT name, warehouse FROM products
   JOIN stock ON stock.product_id = products.product_id;
   -- STEP: 1 DESCRIPTION: Read all of PRODUCTS
   -- STEP: 2 DESCRIPTION: Read all of STOCK
   -- STEP: 3 DESCRIPTION: Build a hash table of step 2 by STOCK.PRODUCT_ID
   -- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: STOCK.PRODUCT_ID = PRODUCTS.PRODUCT_ID
   -- STEP: 5 DESCRIPTION: Calculate NAME, WAREHOUSE from step 4

Some choices are made when the join runs, because only then is the number of
rows of each side known. They don't change the plan or the order of the joined
rows:

- When the first side has fewer rows, the hash table is of the first side
  instead, and each row of the other side finds the rows that it matches.
- When the other side uses its ``PRIMARY KEY`` and the first side has 256 or
  more rows, the other side is read first, up to that many rows. If it has
  fewer rows than the first side, it's joined with a hash table instead of a
  key lookup for each row.

The ``WHERE`` clause is applied to the joined rows, but it's also used to read
only some rows of a table in the join, like it is for a single table. For
example, ``WHERE orders.order_id BETWEEN 10 AND 20`` reads only those orders
with the ``PRIMARY KEY`` of ``orders``. That's only for a table whose rows are
never ``NULL``-extended: either side of an ``INNER JOIN``, the left side of a
``LEFT JOIN`` and the right side of a ``RIGHT JOIN``.

A ``GROUP BY`` puts the rows into groups with a hash table of the values of the
grouping columns, then sorts only the groups (one row each), so the groups are
in the order of the grouping columns.

Estimated Rows
--------------

``ESTIMATED_ROWS`` comes from the statistics that ``VACUUM ANALYZE`` collects
for each table (see :ref:`vacuum:Statistics`). It's ``NULL`` for a table
without statistics (such as before its first ``VACUUM ANALYZE``, or a virtual
table), and for each step that uses the rows of that step. The statistics
aren't changed by an ``INSERT``, ``UPDATE`` or ``DELETE``, so the estimates
are only as good as the last ``VACUUM ANALYZE``.

Each condition keeps a part of the rows:

- A column ``=`` a value keeps the rows of one of its distinct values, and
  ``<>`` keeps the others.
- A range of a number (such as ``<``, ``>=`` or ``BETWEEN``) with a value
  that's known before the rows are read keeps the part between the smallest
  and largest values of the column, as if the values were spread evenly
  between them.
- ``IS NULL`` keeps the ``NULL`` values, and ``IS NOT NULL`` the others.
- Otherwise, such as for a value that's only known when the rows are read, or
  a column without statistics, ``=`` keeps 0.5% of the rows, and a range or
  any other condition keeps a third of them.

Conditions joined by ``AND`` keep the product of their parts, and ``OR`` keeps
the sum of their parts (without the rows that both keep). A condition that a
step before already applied (such as the range of a key, or a ``WHERE`` of one
table that's applied again after a join) isn't counted again. This is also
true for a ``WHERE`` on a derived table or a view that's applied before and
after its ``SUBPLAN``. A column keeps its statistics when it gets a new name
(such as ``n AS m``).

A join keeps the part of the pairs of rows that its condition keeps. When the
condition compares a column of each side with ``=``, each row matches the rows
of one value of the column with more distinct values. A ``GROUP BY`` has a
group for each combination of the distinct values of its columns, but not more
than its rows, and ``FETCH FIRST`` and ``OFFSET`` are applied when their values
are known before the rows are read.

When a step has an estimate from the statistics of a table, its
``DESCRIPTION`` (which the ``EXPLAIN`` statement shows) ends with it, such as ``(estimated 20 rows, cost 52.3)``. It
says ``guessed`` instead of ``estimated`` when ``ESTIMATE_SOURCE`` is
``DEFAULT``, and also has the loops when the step runs more than once (see
`Estimated Work and Cost`_):

.. code-block:: text

  EXPLAIN SELECT COUNT(*) FROM big JOIN mid ON mid.big_id = big.id WHERE big.c = 3;
  -- STEP: 1 DESCRIPTION: Read all of BIG (estimated 2000 rows, cost 4675.0)
  -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where BIG.C = 3 (estimated 200 rows, cost 2201.0)
  -- STEP: 3 DESCRIPTION: Read MID by index MID_BIG_ID where MID.BIG_ID = BIG.ID (estimated 1 row in each of 200 loops, cost 3302.7)
  -- ...

``ESTIMATE_SOURCE`` is ``DEFAULT`` when the step used one of the defaults
above (for a condition, a column without statistics, or a ``GROUP BY``
column), or uses the rows of a step that did. Otherwise, it's ``STATISTICS``,
also for a step whose rows are known without statistics (such as the one row
of an ``AGGREGATE``). A ``DEFAULT`` estimate can be far from the real rows,
so a different query or new statistics can make it better.

The rows are for each time that the step runs, so for a step that runs more
than once (such as the other side of a join that finds its rows with a key),
it's ``ACTUAL_ROWS`` divided by ``ACTUAL_LOOPS`` that it estimates. It's rounded,
but it's at least 1 when the step can have any rows.

.. code-block:: sql

   VACUUM ANALYZE ON TABLE products;
   SELECT step, operator, estimated_rows
   FROM EXPLAIN('SELECT name FROM products WHERE price > 10');

Estimated Work and Cost
-----------------------

The other ``ESTIMATED_`` columns are the loops, work and cost that the step is
expected to have. They're the same kind of numbers as the ``ACTUAL_`` columns
with the same names (see `After a Statement Runs`_), and they're also for all
of the loops of the step, so a step's estimate and what happened can be
compared:

- ``ESTIMATED_LOOPS`` is 1, except for the other side of a join that finds its
  rows with a key, and the steps that it reads. They run one time for each row
  of the outer side, so they're ``NULL`` when the outer side has no estimate.
- ``ESTIMATED_ROWS_READ`` is the rows of a table that the step reads. A scan
  reads every row. A key reads the rows of its range, and an index reads each
  of them two times (its entry in the index, then the row).
- ``ESTIMATED_PAGES_READ`` uses the leaf pages of the table, and the depth of
  the B-tree, from ``VACUUM ANALYZE`` (see :ref:`vacuum:Statistics`). A scan
  goes down to the first leaf page, then reads each leaf page. A primary key
  goes down to its range, then reads the leaf pages that its rows are in. An
  index goes down to each row from the top of the B-tree again.
- ``ESTIMATED_EVALUATIONS`` is each expression that the step calculates for
  each row, such as the condition of a ``FILTER``, the columns of a
  ``PROJECT``, the keys of a ``SORT``, ``GROUP BY``, ``DISTINCT`` or hash join,
  and the condition of a join for each pair of rows that it compares.
- ``ESTIMATED_HASH_PROBES`` is each row that looks for its values in a hash
  table: each row of a ``GROUP BY`` or ``DISTINCT``, and each row of the side of
  a hash join that doesn't have the hash table. The hash table is of the side
  with fewer rows.
- ``ESTIMATED_COST`` is the estimated rows, loops and work, with the same
  weights as ``ACTUAL_COST`` (see :doc:`set-costs`). ``EXPLAIN()`` uses the
  weights of the current catalog.

Each is ``NULL`` when the step has no estimate of its rows, or when it needs the
rows of an earlier step that has none. A step that only passes on its rows
(such as ``LIMIT``) does no work. Work that the step does for a subquery isn't
estimated.

An older version of vsql didn't save the pages of the table in its statistics,
so ``ESTIMATED_PAGES_READ`` and ``ESTIMATED_COST`` of a step that
reads it are ``NULL`` until the next ``VACUUM ANALYZE``.

.. code-block:: sql

   SELECT name FROM products WHERE price > 10;
   SELECT step, operator, estimated_cost, actual_cost
   FROM vsql.last_explain;

After a Statement Runs
----------------------

``VSQL.LAST_EXPLAIN`` (see :doc:`vsql-schema`) is the plan of the last
statement of the connection that planned a query, with what happened when each
step ran. There's no need to run the statement again, or to know before it runs
that its plan will be needed. It has the same columns as the ``EXPLAIN()``
table function (see `Output`_), and ``SHOW EXPLAIN`` is a short way to read it
(see :doc:`show-explain`).

For each step that ran:

- ``ACTUAL_ROWS`` is the number of rows that the step returned.
- ``ACTUAL_LOOPS`` is how many times the step ran. That's 1 for most steps,
  but the rows of a table that a join finds with a key are read once for each
  row of the other side.
- ``ACTUAL_TIME`` is the time of the step, in seconds, for all of its
  loops. It doesn't include the time of other steps, such as the two sides of
  a join.
- ``ACTUAL_WAIT_TIME`` is the part of ``ACTUAL_TIME`` that the step waited:
  for the disk (to read pages that aren't in the cache), for ``SLEEP``, or for
  a lock. A faster plan can read fewer pages, but vsql can't make a wait
  itself faster. On a slow disk, a step that reads pages that aren't in the
  cache can have almost all of its time in ``ACTUAL_WAIT_TIME``.

The other ``ACTUAL_`` columns are the work that the step did itself, for all
of its loops. Unlike the time, the work is the same each time that a statement
runs on the same rows, so a test can check it, and a change to vsql that makes
a step do more work shows in them:

- ``ACTUAL_ROWS_READ`` is the number of rows that the step read from a table
  or an index, including the rows that a condition then left out.
- ``ACTUAL_PAGES_READ`` is the number of times that the step read a page of
  the database. A page that it reads again counts again.
- ``ACTUAL_EVALUATIONS`` is the number of times that the step calculated an
  expression for a row, such as a condition, a column of the select list or a
  sort key. An expression with other expressions in it counts one time.
- ``ACTUAL_HASH_PROBES`` is the number of times that the step looked for a
  value in a hash table, such as for a hash join, a ``GROUP BY`` or
  ``DISTINCT``.
- ``ACTUAL_ALLOCATED_BYTES`` is the memory that the step allocated. Unlike the
  other work, it can be different for a different build of vsql, and other
  connections in the same process can add to it.
- ``ACTUAL_COST`` is the total of the work of the step (but not
  ``ACTUAL_ALLOCATED_BYTES``), with a weight for each type of work. A step
  that sorts (``SORT`` and ``HASH_AGGREGATE``) also has the cost of about n ×
  log2(n) comparisons of its n rows. The weight of a row that's read is 1. The
  other weights are relative to it, so the cost is about the same on each
  computer. Use it to find the steps that do the most work. The weights are
  kept in the catalog, and ``SET COSTS`` changes them (see :doc:`set-costs`).

- ``ESTIMATE_ERROR`` is how many times more (or fewer) rows each loop of the
  step gave than ``ESTIMATED_ROWS``. It's 1 for an exact estimate. It's 10
  for an estimate of 5 rows when there were 50, and also for an estimate of
  500 rows when there were 50.
  Each number is at least 1 for this, so a step without rows doesn't divide by
  0. It's ``NULL`` without an estimate. A large ``ESTIMATE_ERROR`` shows where
  the planner had the wrong idea of the rows, such as when the statistics are
  old (see :ref:`vacuum:Statistics`).

They're ``NULL`` for a step that didn't run, such as a step after one that
failed, or the other side of a join that found its rows with a key.

The steps of a subquery aren't in the plan, so the work of a subquery is in
the step that evaluates it, such as the ``FILTER`` step of a ``WHERE`` with an
``EXISTS``. A subquery that is evaluated for each row adds its work each time.
The plan of an ``UPDATE`` has no step for its ``SET``, so the work of the
``SET`` (such as of a subquery) is in the last step of the plan.

.. code-block:: sql

   INSERT INTO products (product_id, name, price)
   VALUES (1, 'Pen', 1.50), (2, 'Desk', 120.00), (3, 'Lamp', 35.00),
     (4, 'Chair', 80.00);
   SELECT name FROM products WHERE price > 10 ORDER BY name;

   SELECT step, operator, actual_rows_read, actual_evaluations
   FROM vsql.last_explain;
   -- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS_READ: 4 ACTUAL_EVALUATIONS: 0
   -- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 4
   -- STEP: 3 OPERATOR: SORT ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 3
   -- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 3

The ``WHERE`` is calculated for each of the 4 rows, and the sort key and the
select list for each of the 3 rows that are left.

.. code-block:: sql

   SELECT name, quantity FROM orders
   JOIN products ON products.product_id = orders.product_id;

   SELECT step, operator, actual_rows, actual_loops
   FROM vsql.last_explain;
   -- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
   -- STEP: 2 OPERATOR: PK_RANGE ACTUAL_ROWS: 3 ACTUAL_LOOPS: 4
   -- STEP: 3 OPERATOR: INDEX_NL_JOIN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
   -- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1

The times of all of the statement are the same in every row. They're in
seconds:

- ``STATEMENT_TIME`` is the time of the statement, from when it started
  until it ended. It doesn't include the time to parse it.
- ``LOCK_WAIT_TIME`` is the time that the statement waited for locks. For
  example, a statement waits for the ``SERIALIZABLE`` transaction of a
  different connection to end (see :doc:`transactions`), or for a different
  connection to finish its change of the file.
- ``IO_WAIT_TIME`` is the time that the statement waited for the database
  file and its log: to read the pages and the header that aren't in the cache,
  and to write and sync its changes when it commits. A read that the operating
  system has in memory is also part of it, but it's much faster than a read
  from the disk. It's always 0 for a database in memory.
- ``SLEEP_TIME`` is the time that ``SLEEP`` waited.
- ``PLAN_TIME`` is the time from the start of the statement until it
  planned its query, without the time that it waited (for locks, the disk or
  ``SLEEP``). That includes the time to read the schema and to compile the
  expressions.

The time that's left (``STATEMENT_TIME`` minus ``PLAN_TIME``,
``LOCK_WAIT_TIME``, ``IO_WAIT_TIME`` and ``SLEEP_TIME``) is the time of the
steps and of the commit of the statement, without the waits. That's the time
that vsql itself takes, which a better plan or a faster version of vsql can
make shorter.

.. code-block:: sql

   SELECT DISTINCT statement_time >= plan_time + lock_wait_time + io_wait_time
     + sleep_time AS ok
   FROM vsql.last_explain;
   -- OK: TRUE

When the statement fails, ``ERROR_CODE`` and ``ERROR_MESSAGE`` are the
SQLSTATE and the message of the error that it returned, in every row.
Otherwise, they're ``NULL``.

Each statement clears it when it starts, and these set it when they plan
their query:

- A query (such as ``SELECT``, ``VALUES`` or a ``SHOW``), ``INSERT`` with a
  query, a searched ``UPDATE`` or ``DELETE``, and ``OPEN`` of a cursor.
- The ``EXPLAIN`` statement, and each call of the ``EXPLAIN()`` table function.
  Their plan didn't run, so its ``ACTUAL_`` columns are ``NULL``. When a query
  calls ``EXPLAIN()`` more than once, the last call is the one that's kept.

Other statements, such as ``CREATE TABLE``, ``COMMIT`` or ``ROLLBACK``, only
clear it. A query of ``VSQL.LAST_EXPLAIN`` sees the plan of the statement
before it, but it's also a query, so it then has its own plan. It's only in
memory, for the connection, and it's not part of a transaction.

See Also
--------

- :doc:`create-index`
- :doc:`delete`
- :doc:`query-optimizations`
- :doc:`select`
- :doc:`update`
- :doc:`values`
