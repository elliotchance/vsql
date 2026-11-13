EXPLAIN
=======

Put ``EXPLAIN`` before a ``SELECT``, ``VALUES``, ``UPDATE``, ``DELETE`` or
``MERGE`` to see the plan that the query planner selected. ``EXPLAIN`` does not
run the statement. Use it to find why a query is slow.

.. contents::

Syntax
------

.. code-block:: text

  EXPLAIN <statement>

The plan is a list of steps, in the sequence that they run. A step that uses the
rows of an earlier step refers to it by its number. Thus, a join or a subquery
is also one list.

The ``EXPLAIN`` statement is a short form of a query of the
:ref:`EXPLAIN table function <functions-diagnostics:EXPLAIN>`. The table
function has all of the columns of the plan (see `Output`_):

.. code-block:: sql

   SELECT step, description
   FROM EXPLAIN('<statement>')
   ORDER BY step

With ``vsql cli -autocommit=false``, ``EXPLAIN`` starts an SQL-transaction, the
same as the statement that it explains. Thus, the transaction of the
``EXPLAIN`` gets the characteristics of a ``SET TRANSACTION``. With autocommit
(the default), ``EXPLAIN`` does not start a transaction, because the statement
does not run. Thus, the ``SET TRANSACTION`` is for the next statement.

Output
------

Each step of the plan is a row with these columns. The ``EXPLAIN`` statement
shows only ``STEP`` and ``DESCRIPTION``. The descriptions are for people to
read, and can change in a new version. The meanings of the other
columns do not change, thus programs can read them:

.. list-table::
  :header-rows: 1

  * - Column
    - Type
    - Value

  * - ``STEP``
    - ``INTEGER``
    - The number of the step, in the sequence that the steps run.

  * - ``OPERATOR``
    - ``VARCHAR``
    - What the step does (see the table below).

  * - ``INPUT_1``, ``INPUT_2``
    - ``INTEGER``
    - The steps that give their rows to this step, or ``NULL``.

  * - ``JOIN_TYPE``
    - ``VARCHAR``
    - ``INNER``, ``LEFT``, ``RIGHT`` or ``FULL`` for a join.

  * - ``OBJECT_NAME``
    - ``VARCHAR``
    - The table or index that the step reads.

  * - ``PREDICATE``
    - ``VARCHAR``
    - The condition of the step, as SQL.

  * - ``BLOCKING``
    - ``BOOLEAN``
    - ``TRUE`` when the step must have all of its input rows before it can give
      a row, such as a sort.

  * - ``DESCRIPTION``
    - ``VARCHAR``
    - The text that the ``EXPLAIN`` statement shows. When the step has an
      estimate, the text ends with the estimated rows and cost (see
      `Estimated Rows`_).

  * - ``ESTIMATED_ROWS``
    - ``BIGINT``
    - The number of rows that the step will probably give each time that it
      runs (see `Estimated Rows`_). It is ``NULL`` without statistics.

  * - ``ESTIMATED_LOOPS``, ``ESTIMATED_ROWS_READ``,
      ``ESTIMATED_PAGES_READ``, ``ESTIMATED_EVALUATIONS``,
      ``ESTIMATED_HASH_PROBES``
    - ``BIGINT``
    - The loops and work that the step will probably have, to compare with the
      ``ACTUAL_`` columns (see `Estimated Work and Cost`_).

  * - ``ESTIMATED_COST``
    - ``DOUBLE PRECISION``
    - The cost that the step will probably have (see
      `Estimated Work and Cost`_).

  * - ``ESTIMATE_SOURCE``
    - ``VARCHAR``
    - ``STATISTICS`` when ``ESTIMATED_ROWS`` comes from the statistics,
      ``DEFAULT`` when a part of it is a guess, or ``NULL`` without an estimate
      (see `Estimated Rows`_).

  * - ``ESTIMATE_ERROR``
    - ``DOUBLE PRECISION``
    - How far ``ESTIMATED_ROWS`` was from the rows that the step gave (see
      `After a Statement Runs`_).

  * - ``OPTIMIZATIONS``
    - ``VARCHAR``
    - The codes of the query optimizations of the step, in sequence and with
      ``,`` between them (such as ``Q201-01, Q203-01``). It is ``NULL`` when
      the step has no optimizations. Each code is always the same optimization
      (see :doc:`query-optimizations`).

  * - ``ACTUAL_ROWS``, ``ACTUAL_LOOPS``
    - ``BIGINT``
    - What occurred when the step ran (see `After a Statement Runs`_).

  * - ``ACTUAL_TIME``, ``ACTUAL_WAIT_TIME``
    - ``DOUBLE PRECISION``
    - The times of the step (see `After a Statement Runs`_).

  * - ``ACTUAL_ROWS_READ`` to ``ACTUAL_ALLOCATED_BYTES``
    - ``BIGINT``
    - The work of the step (see `After a Statement Runs`_).

  * - ``ACTUAL_COST``
    - ``DOUBLE PRECISION``
    - The cost of the work of the step (see `After a Statement Runs`_).

  * - ``STATEMENT_TIME``, ``PLAN_TIME``, ``LOCK_WAIT_TIME``,
      ``IO_WAIT_TIME``, ``SLEEP_TIME``
    - ``DOUBLE PRECISION``
    - The times of the statement (see `After a Statement Runs`_).

  * - ``ERROR_CODE``, ``ERROR_MESSAGE``
    - ``VARCHAR``
    - The error of the statement (see `After a Statement Runs`_).

``EXPLAIN()`` does not run the statement. Thus, ``ESTIMATE_ERROR`` and all of
the ``ACTUAL_``, time and error columns are always ``NULL`` in ``EXPLAIN()``.

The operators are:

.. list-table::
  :header-rows: 1

  * - ``OPERATOR``
    - What the step does

  * - ``SCAN``
    - Reads all rows of a table.

  * - ``VIRTUAL_TABLE``
    - Reads all rows of a virtual table.

  * - ``PK_RANGE``
    - Reads a range of the ``PRIMARY KEY`` of a table.

  * - ``INDEX_RANGE``
    - Reads a range of an index.

  * - ``KEY_UNION``
    - Reads the keys of the sides of an ``OR``.

  * - ``FILTER``
    - Keeps the rows where a condition is true.

  * - ``PROJECT``
    - Calculates the columns of the result.

  * - ``SORT``
    - Sorts the rows.

  * - ``LIMIT``
    - Applies the ``OFFSET`` and ``FETCH FIRST``.

  * - ``AGGREGATE``
    - Calculates the aggregate functions for all of the rows.

  * - ``HASH_AGGREGATE``
    - Puts the rows into groups with a hash table, then sorts the groups.

  * - ``DISTINCT``
    - Removes the duplicate rows.

  * - ``SINGLE_ROW``
    - Makes one row without columns (a ``SELECT`` without ``FROM``).

  * - ``NL_JOIN``
    - Joins each row of one step to each row of another step.

  * - ``INDEX_NL_JOIN``
    - Joins each row of one step to the rows that a key of a table finds.

  * - ``HASH_BUILD``
    - Makes a hash table of the rows of a step, for a ``HASH_JOIN``.

  * - ``HASH_JOIN``
    - Joins each row of one step to the rows of a hash table.

  * - ``SUBPLAN``
    - Uses the rows of an earlier step as a view, a derived table or a query of
      a ``WITH``.

  * - ``UNION``, ``EXCEPT``, ``INTERSECT``
    - Combines the rows of two steps.

  * - ``DATA_CHANGE``
    - Runs the statement of a ``FINAL``, ``NEW`` or ``OLD TABLE``.

Other steps, such as ``VALUES``, have the first word of their description as
their operator.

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

If the ``WHERE`` clause cannot use a key, the step reads all rows of the table:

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

With a ``PRIMARY KEY``, the step can read only the rows in a range of the key.
The planner uses the key when the ``WHERE`` clause:

- Compares columns of the key with a value that is the same for all rows (such
  as with ``=``, ``<``, ``>=`` or ``BETWEEN``).
- Joins those comparisons with ``AND``.

With a ``PRIMARY KEY`` of more than one column, the columns that the ``WHERE``
compares with ``=`` must be the first columns. Then, the next column can have a
range.

vsql applies the ``WHERE`` clause to each row that the step reads, but not the
comparisons that the range covers exactly. A comparison that the range covers
exactly:

- Uses ``=``, ``<``, ``<=``, ``>``, ``>=`` or ``BETWEEN``.
- Compares an integer column (``SMALLINT``, ``INTEGER`` or ``BIGINT``) with an
  integer value that the column can hold.
- Uses only literals and parameters.
- Is part of the range.

vsql does not always compare other types (such as strings or approximate
numbers) in the same way as their keys. Thus, it always applies them again:

.. code-block:: sql

   EXPLAIN DELETE FROM products
   WHERE product_id >= 100 AND product_id < 200 AND price > 10;
   -- STEP: 1 DESCRIPTION: Read PRODUCTS by its primary key where PRODUCT_ID >= 100 AND PRODUCT_ID < 200
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where PRICE > 10

The planner uses an ``INDEX`` (see :doc:`create-index`) in the same way, for its
columns. The step reads the range of the index, then the row of each entry, in
the sequence of the index:

.. code-block:: sql

   CREATE INDEX products_price ON products (price);
   EXPLAIN SELECT name FROM products
   WHERE price BETWEEN 10 AND 20;
   -- STEP: 1 DESCRIPTION: Read PRODUCTS by index PRODUCTS_PRICE where PRICE >= 10 AND PRICE <= 20
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where PRICE BETWEEN 10 AND 20
   -- STEP: 3 DESCRIPTION: Calculate NAME from step 2

In a subquery, the value can also be a column of a query that contains it, such
as ``p.price`` below. The subquery runs again for each row of ``products``.
Thus, it reads only the rows of the index that have that price. The name of
the table (or correlation name) must be before the column. That name cannot
also be a table of the subquery:

.. code-block:: sql

   SELECT p.name, (SELECT COUNT(*) FROM products WHERE products.price = p.price)
   FROM products AS p;

A ``WHERE`` clause on a view or a derived table can also use a key of the table
that its query reads. vsql also applies each comparison (joined by ``AND``) of a
column of the view with a value in the query of the view. The column must be a
column of the table, not an expression. A comparison can be:

- ``=``, ``<>``, ``<``, ``>``, ``<=``, ``>=`` or ``BETWEEN``.
- ``IN`` with a list of values.
- ``LIKE``, ``ILIKE`` or ``SIMILAR TO``.
- ``IS NULL``.
- Each of these with ``NOT`` (such as ``NOT LIKE``).

Thus, vsql calculates only those rows. This is faster when the view has a
subquery in its select list, also when no key is applicable. This works when
the query reads one table, without ``GROUP BY``, ``HAVING``, ``DISTINCT``, an
aggregate function, ``OFFSET`` or ``FETCH``. vsql applies the full ``WHERE``
clause to the rows of the view again:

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

In the same way, vsql also applies the ``ORDER BY``, ``OFFSET`` and
``FETCH FIRST`` of a query of a view (or a derived table) in its query. Then, it calculates only the rows that it keeps. This works when all of
these are true:

- The sort key, and the expression of each column of the view that it uses,
  have the same value each time. They cannot use ``RANDOM()``, a subquery or a
  parameter.
- The query does not have ``DISTINCT``, ``GROUP BY``, an aggregate function or
  ``FETCH FIRST`` with ``PERCENT``.
- The query of the view does not have ``GROUP BY``, ``DISTINCT``, an aggregate
  function, ``OFFSET``, ``FETCH FIRST`` or ``UNION``.
- vsql applies all of the ``WHERE`` clause in the query of the view (see
  above).

The query of the view keeps the rows that ``OFFSET`` skips, and then the query
skips them:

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

The ``PRIMARY KEY`` and more than one index can be applicable. Then, the
planner uses the key with the most leading columns that the ``WHERE`` compares
with ``=`` (and then a range of the next column). If they are equal, it uses
the ``PRIMARY KEY``, and then the index that is first by name.

The plan has no sort step when the step reads the rows in the correct sequence.
A step reads a table in the sequence of its ``PRIMARY KEY``, and an index in the
sequence of the index. This works when:

- The query reads one table, without a correlation name, ``GROUP BY`` or
  aggregate function.
- Each sort key is a column of the table, in the same sequence and direction as
  the leading columns of the key. You can omit a column that the ``WHERE``
  clause compares with ``=`` for the range.

When the ``WHERE`` clause does not use a key, the step reads an index in the
sequence of the sort keys instead of the table:

.. code-block:: sql

   CREATE INDEX products_price_name ON products (price DESC, name);
   EXPLAIN SELECT name FROM products
   ORDER BY price DESC, name
   FETCH FIRST 2 ROWS ONLY;
   -- STEP: 1 DESCRIPTION: Read PRODUCTS by index PRODUCTS_PRICE_NAME
   -- STEP: 2 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 1
   -- STEP: 3 DESCRIPTION: Calculate NAME from step 2

A join reads each row of one side (the left side, or the right side of a
``RIGHT JOIN``). For each of these rows, it reads the rows of the other side
that can match it. When the other side is a table, the join can use its
``PRIMARY KEY`` or an index in the same way. It uses the join condition instead
of the ``WHERE`` clause. The values that the join compares the columns of the key
with can also use the columns of the first side. vsql applies the full join
condition to each pair of rows:

.. code-block:: sql

   CREATE TABLE orders (order_id INT PRIMARY KEY, product_id INT, quantity INT);
   EXPLAIN SELECT name, quantity FROM orders
   JOIN products ON products.product_id = orders.product_id;
   -- STEP: 1 DESCRIPTION: Read all of ORDERS
   -- STEP: 2 DESCRIPTION: Read PRODUCTS by its primary key where PRODUCTS.PRODUCT_ID = ORDERS.PRODUCT_ID
   -- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of PRODUCTS found by its primary key where PRODUCTS.PRODUCT_ID = ORDERS.PRODUCT_ID
   -- STEP: 4 DESCRIPTION: Calculate NAME, QUANTITY from step 3

A row of the first side with a ``NULL`` in one of those values cannot match a
row. Thus, the join reads no rows for it.

The other side cannot always use a key. The join condition can compare a column
of each side with ``=`` (joined by ``AND`` to the rest of the condition). Then,
the join first makes a hash table of the rows of the other side. Then, it compares
each row of the first side only with the rows that have the same values in
those columns. vsql applies the full join condition to each pair of rows:

.. code-block:: sql

   CREATE TABLE stock (product_id INT, warehouse VARCHAR(10));
   EXPLAIN SELECT name, warehouse FROM products
   JOIN stock ON stock.product_id = products.product_id;
   -- STEP: 1 DESCRIPTION: Read all of PRODUCTS
   -- STEP: 2 DESCRIPTION: Read all of STOCK
   -- STEP: 3 DESCRIPTION: Build a hash table of step 2 by STOCK.PRODUCT_ID
   -- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: STOCK.PRODUCT_ID = PRODUCTS.PRODUCT_ID
   -- STEP: 5 DESCRIPTION: Calculate NAME, WAREHOUSE from step 4

The join makes some decisions when it runs, because only then does it know the
number of rows of each side. These decisions do not change the plan or the
sequence of the joined rows:

- When the first side has fewer rows, the hash table is of the first side.
  Then, each row of the other side finds the rows that it matches.
- The other side can use its ``PRIMARY KEY`` when the first side has 256 or
  more rows. Then, the join first reads the other side, up to that many rows. If the
  other side has fewer rows than the first side, the join uses a hash table
  instead of a key for each row.

vsql applies the ``WHERE`` clause to the joined rows. But the ``WHERE`` clause
can also make the join read only some rows of a table, the same as for one
table. For example, ``WHERE orders.order_id BETWEEN 10 AND 20`` reads only those
orders with the ``PRIMARY KEY`` of ``orders``. This is only for a table that
never gets ``NULL`` values for rows that do not match. That is the two sides of
an ``INNER JOIN``, the left side of a ``LEFT JOIN`` and the right side of a
``RIGHT JOIN``.

A ``GROUP BY`` puts the rows into groups with a hash table of the values of the
grouping columns. Then, it sorts only the groups (one row each). Thus, the
groups are in the sequence of the grouping columns.

Estimated Rows
--------------

``ESTIMATED_ROWS`` comes from the statistics that ``VACUUM ANALYZE`` collects
for each table (see :ref:`vacuum:Statistics`). It is ``NULL`` for a table
without statistics, and for each step that uses the rows of that step. For
example, a table has no statistics before its first ``VACUUM ANALYZE``, and a
virtual table never has statistics. An ``INSERT``, ``UPDATE`` or ``DELETE`` does
not change the statistics. Thus, the estimates are only as good as the last
``VACUUM ANALYZE``.

Each condition keeps a part of the rows:

.. list-table::
  :header-rows: 1

  * - Condition
    - Part of the rows that it keeps

  * - A column ``=`` a value
    - The rows of one of the distinct values of the column.

  * - A column ``<>`` a value
    - The rows that ``=`` does not keep.

  * - A range of a number (such as ``<``, ``>=`` or ``BETWEEN``) with a value
      that vsql knows before it reads the rows
    - The part between the smallest and largest values of the column, as if
      the values have equal distances between them.

  * - ``IS NULL``
    - The ``NULL`` values.

  * - ``IS NOT NULL``
    - The values that are not ``NULL``.

  * - ``=`` in all other cases (such as a value that vsql knows only when it
      reads the rows, or a column without statistics)
    - 0.5% of the rows.

  * - A range or a different condition in all other cases
    - A third of the rows.

Conditions joined by ``AND`` keep the product of their parts. ``OR`` keeps the
sum of their parts, without the rows that the two keep. vsql does not count a
condition again if an earlier step applied it. For example, the range of a key,
or a ``WHERE`` of one table that vsql applies again after a join. This is also
true for a ``WHERE`` on a derived table or a view that vsql applies before and
after its ``SUBPLAN``. A column keeps its statistics when it gets a new name
(such as ``n AS m``).

A join keeps the part of the pairs of rows that its condition keeps. If the
condition compares a column of each side with ``=``, each row matches the rows
of one value of the column with more distinct values. A ``GROUP BY`` has a group
for each combination of the distinct values of its columns, but not more than
its rows. vsql applies ``FETCH FIRST`` and ``OFFSET`` when it knows their values
before it reads the rows.

When a step has an estimate from the statistics of a table, its
``DESCRIPTION`` ends with the estimate, such as
``(estimated 20 rows, cost 52.3)``. The ``EXPLAIN`` statement shows this text.
The text has ``guessed`` instead of ``estimated`` when ``ESTIMATE_SOURCE`` is
``DEFAULT``. It also has the loops when the step runs more than one time (see
`Estimated Work and Cost`_):

.. code-block:: text

  EXPLAIN SELECT COUNT(*) FROM big JOIN mid ON mid.big_id = big.id WHERE big.c = 3;
  -- STEP: 1 DESCRIPTION: Read all of BIG (estimated 2000 rows, cost 4675.0)
  -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where BIG.C = 3 (estimated 200 rows, cost 2201.0)
  -- STEP: 3 DESCRIPTION: Read MID by index MID_BIG_ID where MID.BIG_ID = BIG.ID (estimated 1 row in each of 200 loops, cost 3302.7)
  -- ...

``ESTIMATE_SOURCE`` is ``DEFAULT`` when the step used one of the defaults
above, or uses the rows of a step that did. A default is for a condition, a
column without statistics, or a ``GROUP BY`` column. Otherwise,
``ESTIMATE_SOURCE`` is ``STATISTICS``. This is also true for a step whose rows
vsql knows without statistics, such as the one row of an ``AGGREGATE``. A
``DEFAULT`` estimate can be far from the real rows. A different query or new
statistics can make it better.

The estimate is for each time that the step runs. A step can run more than one
time, such as the other side of a join that finds its rows with a key. For such
a step, the estimate is for ``ACTUAL_ROWS`` divided by ``ACTUAL_LOOPS``. The
estimate is rounded, but it is a minimum of 1 when the step can have rows.

.. code-block:: sql

   VACUUM ANALYZE ON TABLE products;
   SELECT step, operator, estimated_rows
   FROM EXPLAIN('SELECT name FROM products WHERE price > 10');

Estimated Work and Cost
-----------------------

The other ``ESTIMATED_`` columns are the loops, work and cost that the step
will probably have. They are the same type of numbers as the ``ACTUAL_``
columns with the same names (see `After a Statement Runs`_). They are also for
all of the loops of the step. Thus, you can compare the estimate of a step with
what occurred:

.. list-table::
  :header-rows: 1

  * - Column
    - Value

  * - ``ESTIMATED_LOOPS``
    - 1, but not for the other side of a join that finds its rows with a key,
      and the steps that it reads. These steps run one time for each row of
      the outer side. Thus, they are ``NULL`` when the outer side has no
      estimate.

  * - ``ESTIMATED_ROWS_READ``
    - The rows of a table that the step reads. A scan reads all rows. A key
      reads the rows of its range. An index reads each of these rows two
      times: its entry in the index, then the row.

  * - ``ESTIMATED_PAGES_READ``
    - Uses the leaf pages of the table, and the depth of the B-tree, from
      ``VACUUM ANALYZE`` (see :ref:`vacuum:Statistics`). A scan goes down to
      the first leaf page, then reads each leaf page. A primary key goes down
      to its range, then reads the leaf pages of its rows. An index goes down
      from the top of the B-tree to each row.

  * - ``ESTIMATED_EVALUATIONS``
    - Each expression that the step calculates for each row. Examples are the
      condition of a ``FILTER``, the columns of a ``PROJECT``, and the keys of
      a ``SORT``, ``GROUP BY``, ``DISTINCT`` or hash join. A join also
      calculates its condition for each pair of rows that it compares.

  * - ``ESTIMATED_HASH_PROBES``
    - Each row that looks for its values in a hash table. These are all rows
      of a ``GROUP BY`` or ``DISTINCT``. In a hash join, these are the rows of
      the side without the hash table. The hash table is of the side with fewer
      rows.

  * - ``ESTIMATED_COST``
    - The estimated rows, loops and work, with the same weights as
      ``ACTUAL_COST`` (see :doc:`set-costs`). ``EXPLAIN()`` uses the weights of
      the current catalog.

Each column is ``NULL`` when the step has no estimate of its rows. It is also
``NULL`` when the step needs the rows of an earlier step that has no estimate.
A step that only gives its input rows (such as ``LIMIT``) does no work. vsql
does not estimate the work that the step does for a subquery.

An older version of vsql did not keep the pages of the table in its statistics.
Thus, ``ESTIMATED_PAGES_READ`` and ``ESTIMATED_COST`` of a step that reads the
table are ``NULL`` until the next ``VACUUM ANALYZE``.

.. code-block:: sql

   SELECT name FROM products WHERE price > 10;
   SELECT step, operator, estimated_cost, actual_cost
   FROM vsql.last_explain;

After a Statement Runs
----------------------

``VSQL.LAST_EXPLAIN`` (see :doc:`vsql-schema`) is the plan of the last statement
of the connection that planned a query. It also shows what occurred when each
step ran. Thus, you do not have to run the statement again, or to know before it
runs that you will need its plan. It has the same columns as the ``EXPLAIN()``
table function (see `Output`_). ``SHOW EXPLAIN`` is a short form to read it (see
:doc:`show-explain`).

For each step that ran:

.. list-table::
  :header-rows: 1

  * - Column
    - Value

  * - ``ACTUAL_ROWS``
    - The number of rows that the step gave.

  * - ``ACTUAL_LOOPS``
    - The number of times that the step ran. That is 1 for most steps. But a
      join that finds the rows of a table with a key reads them one time for
      each row of the other side.

  * - ``ESTIMATE_ERROR``
    - How many times more (or fewer) rows each loop of the step gave than
      ``ESTIMATED_ROWS``. It is 1 for an exact estimate. It is 10 for an
      estimate of 5 rows when there were 50, and also for an estimate of 500
      rows when there were 50. Each number is a minimum of 1 for this
      calculation, thus a step without rows does not divide by 0.

      It is ``NULL`` without an estimate. A large ``ESTIMATE_ERROR`` shows where the
      planner had a wrong estimate of the rows, such as when the statistics are
      old (see :ref:`vacuum:Statistics`).

  * - ``ACTUAL_TIME``
    - The time of the step, in seconds, for all of its loops. It does not
      include the time of other steps, such as the two sides of a join.

  * - ``ACTUAL_WAIT_TIME``
    - The part of ``ACTUAL_TIME`` that the step waited for the disk (to read
      pages that are not in the cache), for ``SLEEP``, or for a lock.

A faster plan can read fewer pages, but vsql cannot make a wait faster. On a
slow disk, a step that reads pages that are not in the cache can have almost all
of its time in ``ACTUAL_WAIT_TIME``.

The other ``ACTUAL_`` columns are the work that the step did itself, for all of
its loops. The time can change, but the work is the same each time that a
statement runs on the same rows. Thus, a test can examine the work. If a change
to vsql makes a step do more work, these columns show it:

.. list-table::
  :header-rows: 1

  * - Column
    - Value

  * - ``ACTUAL_ROWS_READ``
    - The number of rows that the step read from a table or an index. This
      includes the rows that a condition then removed.

  * - ``ACTUAL_PAGES_READ``
    - The number of times that the step read a page of the database. If it
      reads a page again, that page counts again.

  * - ``ACTUAL_EVALUATIONS``
    - The number of times that the step calculated an expression for a row.
      For example, a condition, a column of the select list or a sort key. An
      expression with other expressions in it counts one time.

  * - ``ACTUAL_HASH_PROBES``
    - The number of times that the step looked for a value in a hash table,
      such as for a hash join, a ``GROUP BY`` or ``DISTINCT``.

  * - ``ACTUAL_ALLOCATED_BYTES``
    - The memory that the step allocated. This can be different for a
      different build of vsql. Other connections in the same process can add
      to it.

  * - ``ACTUAL_COST``
    - The total of the rows, loops and work of the step (but not
      ``ACTUAL_ALLOCATED_BYTES``), with a weight for each type of work.

A step that sorts (``SORT`` and ``HASH_AGGREGATE``) also has the cost of
approximately n × log2(n) comparisons of its n rows. The weight of a row that a
step reads is 1. The other weights are relative to it, thus the cost is
approximately the same on each computer. Use the cost to find the steps that do
the most work. The catalog keeps the weights, and ``SET COSTS`` changes them
(see :doc:`set-costs`).

These columns are ``NULL`` for a step that did not run. For example, a step
after a step that failed, or the other side of a join that found its rows with
a key.

The steps of a subquery are not in the plan. Thus, the work of a subquery is in
the step that calculates it, such as the ``FILTER`` step of a ``WHERE`` with an
``EXISTS``. A subquery that runs for each row adds its work each time. The plan
of an ``UPDATE`` has no step for its ``SET``. Thus, the work of the ``SET``
(such as of a subquery) is in the last step of the plan.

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

vsql calculates the ``WHERE`` for each of the 4 rows. Then, it calculates the
sort key and the select list for each of the 3 rows that are left.

.. code-block:: sql

   SELECT name, quantity FROM orders
   JOIN products ON products.product_id = orders.product_id;

   SELECT step, operator, actual_rows, actual_loops
   FROM vsql.last_explain;
   -- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
   -- STEP: 2 OPERATOR: PK_RANGE ACTUAL_ROWS: 3 ACTUAL_LOOPS: 4
   -- STEP: 3 OPERATOR: INDEX_NL_JOIN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
   -- STEP: 4 OPERATOR: PROJECT ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1

The times of the statement are the same in each row. They are in seconds:

.. list-table::
  :header-rows: 1

  * - Column
    - Value

  * - ``STATEMENT_TIME``
    - The time of the statement, from its start to its end. It does not
      include the time to parse it.

  * - ``LOCK_WAIT_TIME``
    - The time that the statement waited for locks. For example, for the
      ``SERIALIZABLE`` transaction of a different connection to end (see
      :doc:`transactions`), or for a different connection to complete its
      change of the file.

  * - ``IO_WAIT_TIME``
    - The time that the statement waited for the database file and its log.
      This is to read the pages and the header that are not in the cache, and
      to write and sync its changes when it commits. It is always 0 for a
      database in memory.

  * - ``SLEEP_TIME``
    - The time that ``SLEEP`` waited.

  * - ``PLAN_TIME``
    - The time from the start of the statement until it planned its query,
      without the time that it waited (for locks, the disk or ``SLEEP``). This
      includes the time to read the schema and to compile the expressions.

``IO_WAIT_TIME`` also includes a read that the operating system has in memory,
but such a read is much faster than a read from the disk.

The time that is left is the time of the steps and of the commit of the
statement, without the waits. This is ``STATEMENT_TIME`` minus ``PLAN_TIME``,
``LOCK_WAIT_TIME``, ``IO_WAIT_TIME`` and ``SLEEP_TIME``. It is the time of vsql
itself, which a better plan or a faster version of vsql can make shorter.

.. code-block:: sql

   SELECT DISTINCT statement_time >= plan_time + lock_wait_time + io_wait_time
     + sleep_time AS ok
   FROM vsql.last_explain;
   -- OK: TRUE

When the statement fails, ``ERROR_CODE`` and ``ERROR_MESSAGE`` are the SQLSTATE
and the message of its error, in each row. Otherwise, they are ``NULL``.

Each statement clears ``VSQL.LAST_EXPLAIN`` when it starts. These statements set
it when they plan their query:

- A query (such as ``SELECT``, ``VALUES`` or a ``SHOW``), ``INSERT`` with a
  query, a searched ``UPDATE`` or ``DELETE``, and ``OPEN`` of a cursor.
- The ``EXPLAIN`` statement, and each call of the ``EXPLAIN()`` table function.
  Their plan did not run, thus its ``ACTUAL_`` columns are ``NULL``. When a
  query calls ``EXPLAIN()`` more than one time, vsql keeps the last call.

Other statements, such as ``CREATE TABLE``, ``COMMIT`` or ``ROLLBACK``, only
clear it. A query of ``VSQL.LAST_EXPLAIN`` sees the plan of the statement before
it. But it is also a query, thus it then has its own plan. ``VSQL.LAST_EXPLAIN``
is only in memory, for the connection, and it is not part of a transaction.

See Also
--------

- :doc:`create-index`
- :doc:`delete`
- :doc:`query-optimizations`
- :doc:`select`
- :doc:`update`
- :doc:`values`
