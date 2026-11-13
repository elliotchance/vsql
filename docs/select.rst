SELECT
======

A ``SELECT`` statement gets rows from one or more tables.

.. contents::

Syntax
------

.. code-block:: text

  SELECT [ ALL | DISTINCT ] { * | <expression> [ AS <name> ] | <table_name>.* } , ...
  [ FROM <from_item> , ...
    [ WHERE <condition> ]
    [ GROUP BY <column_name> , ... ]
    [ HAVING <condition> ] ]
  [ ORDER BY <expr> [ ASC | DESC ] [ NULLS { FIRST | LAST } ] , ... ]
  [ OFFSET <integer> { ROW | ROWS } ]
  [ FETCH { FIRST | NEXT } [ <integer> | <number> PERCENT ] { ROW | ROWS } { ONLY | WITH TIES } ]

  <from_item> ::= <table_reference>
                  [ [ INNER | { LEFT | RIGHT | FULL } [ OUTER ] ] JOIN <table_reference>
                    { ON <condition> | USING ( <column_name> , ... ) }
                  | CROSS JOIN <table_reference>
                  | NATURAL [ INNER | { LEFT | RIGHT | FULL } [ OUTER ] ] JOIN <table_reference> ] ...

  <table_reference> ::= { <table_name> | ( <query> ) | <data_change_delta_table> }
                        [ [ AS ] <name> [ ( <column_name> , ... ) ] ]

  TABLE <table_name>
  [ ORDER BY <expr> [ ASC | DESC ] [ NULLS { FIRST | LAST } ] , ... ]
  [ OFFSET <integer> { ROW | ROWS } ]
  [ FETCH { FIRST | NEXT } [ <integer> | <number> PERCENT ] { ROW | ROWS } { ONLY | WITH TIES } ]

  <query> { UNION | EXCEPT | INTERSECT } [ ALL | DISTINCT ] <query>
  [ ORDER BY <expr> [ ASC | DESC ] [ NULLS { FIRST | LAST } ] , ... ]
  [ OFFSET <integer> { ROW | ROWS } ]
  [ FETCH { FIRST | NEXT } [ <integer> | <number> PERCENT ] { ROW | ROWS } { ONLY | WITH TIES } ]

In each of these, you can use ``LIMIT`` instead of ``FETCH`` (see `LIMIT`_):

.. code-block:: text

  [ ORDER BY <expr> [ ASC | DESC ] [ NULLS { FIRST | LAST } ] , ... ]
  { LIMIT <integer> [ OFFSET <integer> [ ROW | ROWS ] ]
  | OFFSET <integer> [ ROW | ROWS ] LIMIT <integer>
  | LIMIT <offset>, <count> }

Each of these can start with a ``WITH`` (see `WITH`_):

.. code-block:: text

  WITH <name> [ ( <column_name> , ... ) ] AS ( <query> ) , ...

  WITH RECURSIVE <name> ( <column_name> , ... ) AS ( <query> ) , ...

A ``<query>`` is a ``SELECT``, ``TABLE``, ``VALUES``, ``UNION``, ``EXCEPT`` or
``INTERSECT``. It can be in parentheses, such as
``(SELECT ... FETCH FIRST 1 ROW ONLY)``.

``AS <name>`` gives the table a *correlation name*. You must then use that name
for the table (such as ``p.price``). The optional list of column names gives a
new name to each column of the table, in sequence.

More than one item in ``FROM``, with commas between them, gives each
combination of their rows. You can use ``WHERE`` as the join condition:

.. code-block:: sql

  SELECT products.name, categories.name
  FROM products, categories
  WHERE products.category_id = categories.id;

The columns of ``*`` are in the sequence of the items. A ``JOIN`` is part of
the item that contains it. Thus, its ``ON`` cannot refer to the other items
(``t1`` in ``FROM t1, t2 JOIN t3 ON ...``). A subquery in ``FROM`` also cannot
refer to them.

A ``SELECT`` without a ``FROM`` gives exactly one row. Thus, it can calculate
expressions without a table:

.. code-block:: sql

  SELECT 1 + 2 AS x, 'a';
  -- X: 3 COL2: a

This is a vsql extension and not standard SQL, where a ``SELECT`` must have a
``FROM``. Its flag is ``V201-01`` (see :doc:`sql-flagging`). The standard form
is ``VALUES`` (see :doc:`values`), such as ``VALUES 1 + 2``.

You can use it in all places where a query can be. Aggregate functions see the
one row, thus ``SELECT COUNT(*)`` is 1. There are no columns. Thus, ``*`` and a
column reference are errors, but a subquery can refer to a column of the query
that contains it. ``WHERE``, ``GROUP BY`` and ``HAVING`` need a ``FROM``.

You can also use a subquery in an expression, such as ``EXISTS``, ``IN``,
``ALL`` and ``SOME``, or as a value. See :doc:`expressions`.

A subquery can refer to the columns of the query that contains it (a correlated
subquery).

Columns
-------

The name of the column for each *expression* is:

1. The ``name`` after ``AS``, if there is one.
2. Otherwise, the name of the column, if the expression is a column reference.
3. Otherwise, ``COL<number>``, where *number* is the position of the column
   (the first column is 1).

``*`` selects each column of each table in the ``FROM`` clause.
``<table_name>.*`` selects each column of one table. You can use it together
with other expressions:

.. code-block:: sql

  SELECT products.*, price * (1 + tax) AS total
  FROM products;

You can also use ``*`` with other items, in all positions of the list and more
than one time. Its columns are in the position of the ``*``:

.. code-block:: sql

  SELECT price * (1 + tax) AS total, *
  FROM products;

This is a vsql extension and not standard SQL, where ``*`` must be the only item
in the list. Its flag is ``V204-01`` (see :doc:`sql-flagging`). The standard
form is ``<table_name>.*`` for each table in ``FROM``. Two columns can have the
same name, such as a column of ``*`` and an expression ``AS`` that name. The
rules for them are the same as for all other columns with the same name.

JOIN
----

vsql has four types of join:

.. list-table::
  :header-rows: 1

  * - Join
    - Short form
    - Rows in the result

  * - ``INNER JOIN``
    - ``JOIN``
    - Only the rows of the two tables that make the ``<condition>`` true.

  * - ``LEFT OUTER JOIN``
    - ``LEFT JOIN``
    - All rows of the *left* table.

  * - ``RIGHT OUTER JOIN``
    - ``RIGHT JOIN``
    - All rows of the *right* table.

  * - ``FULL OUTER JOIN``
    - ``FULL JOIN``
    - All rows of the two tables.

In an outer join, a row that does not match the other side gets ``NULL`` values
for the other side. The *left* table is the one in the ``FROM`` expressions.
The *right* table is the one in the ``JOIN`` clause.

A ``FULL OUTER JOIN`` first gives the rows that match. Then, it gives each row
of the *left* table that does not match, with ``NULL`` values for the *right*
table. Then, it gives each row of the *right* table that does not match, with
``NULL`` values for the *left* table.

You can join any number of tables. Each ``JOIN`` uses the result of the joins
before it as its *left* table. Use parentheses to change the sequence:

.. code-block:: sql

  SELECT * FROM t1
  LEFT JOIN t2 ON t1.a = t2.b
  LEFT JOIN t3 ON t1.a = t3.c;

  SELECT * FROM t1
  LEFT JOIN (t2 JOIN t3 ON t2.b = t3.c) ON t1.a = t2.b;

``CROSS JOIN`` puts each row of the left side with each row of the right side,
the same as a comma in ``FROM``. It has no ``ON`` or ``USING``, thus use
``WHERE`` to keep only some of the pairs. The right side of a ``CROSS JOIN``
can be a join only in parentheses:

.. code-block:: sql

  SELECT * FROM sizes CROSS JOIN colors;

  SELECT * FROM t1 CROSS JOIN (t2 JOIN t3 ON t2.b = t3.c);

``USING`` joins on the equality of each named column. Each name must be the
name of exactly one column on each side, and you must be able to compare these
columns. Each named column is in the result only one time:

.. code-block:: sql

  CREATE TABLE t (x INTEGER, a INTEGER);
  CREATE TABLE u (x INTEGER, b INTEGER);

  SELECT * FROM t LEFT JOIN u USING (x);
  -- X, A, B

The named columns are first (in the sequence of the left side). Then, the other
columns of the left side. Then, the other columns of the right side. Each named
column has the value of the left side if that value is not ``NULL``, otherwise
the value of the right side. Thus, it is ``NULL`` only when the two values are
``NULL``.

Refer to a named column without a table (``x``). ``t.x`` and ``u.x`` do not
exist, and ``t.*`` does not include ``x``.

``NATURAL`` is a ``USING`` of each column name that is on the two sides. Thus,
these two queries are the same:

.. code-block:: sql

  SELECT * FROM t NATURAL LEFT JOIN u;
  SELECT * FROM t LEFT JOIN u USING (x);

Each of those column names must be the name of only one column on each side.
When there are no such names, each row of the left side goes with each row of
the right side. The right side of a ``NATURAL`` join can be a join only in
parentheses.

The nullability of each column after a join is:

.. list-table::
  :header-rows: 1

  * - Column
    - ``NOT NULL`` after the join if

  * - A column of an ``INNER JOIN``
    - The column is ``NOT NULL``.

  * - A column of the side that an outer join keeps all rows of (the left side
      of a ``LEFT JOIN``, or the right side of a ``RIGHT JOIN``)
    - The column is ``NOT NULL``.

  * - A column of the other side of an outer join
    - Never, because the column is ``NULL`` for a row without a match.

  * - A named column of ``USING`` or ``NATURAL``, after an ``INNER JOIN``
    - Always.

  * - A named column of ``USING`` or ``NATURAL``, after an outer join
    - The column of the side that keeps all rows is ``NOT NULL``.

The SQL standard lets each database make this decision. A client sees it as the
nullability of a result column, such as the ``NULLABLE`` of ``DESCRIBE`` (see
:ref:`sql-client-modules:Dynamic SQL`).

You cannot use the same table name more than one time in a ``FROM`` clause. To
join a table to itself, use correlation names:

.. code-block:: sql

  SELECT child.name, parent.name
  FROM categories AS child
  JOIN categories AS parent ON child.parent_id = parent.id;

FINAL TABLE, NEW TABLE and OLD TABLE
------------------------------------

A *data change delta table* runs an :doc:`insert`, :doc:`update` or
:doc:`delete`, and returns the rows that it changed. Thus, one statement can
change rows and return them:

.. code-block:: text

  <data_change_delta_table> ::=
    { FINAL | NEW | OLD } TABLE ( { <insert> | <update> | <delete> } )

.. code-block:: sql

  CREATE TABLE products (
    id INT GENERATED ALWAYS AS IDENTITY,
    name VARCHAR(50),
    price INT DEFAULT 0
  );

  SELECT id, price FROM FINAL TABLE (INSERT INTO products (name) VALUES ('Bread'));
  -- ID: 1 PRICE: 0

  SELECT p.name FROM OLD TABLE (DELETE FROM products WHERE price = 0) AS p;
  -- NAME: Bread

The columns are the columns of the table that changes. ``OLD TABLE`` is each
row as it was before an ``UPDATE`` or ``DELETE``, and ``NEW TABLE`` is each row
as it is after an ``INSERT`` or ``UPDATE``. A row that an ``UPDATE`` identifies
is included even if none of its values change. Thus, ``OLD TABLE`` cannot have
an ``INSERT``, and ``NEW TABLE`` cannot have a ``DELETE``.

``FINAL TABLE`` is the same as ``NEW TABLE``, except that nothing else can
change the table while the statement runs. The only thing that could is a
referential action of a ``FOREIGN KEY`` that references the same table (such
as ``ON UPDATE CASCADE``, see :doc:`create-table`), which is then an error
(``27001``).

It must be the only item in the ``FROM`` of a query that is a whole statement,
or of the query of a cursor (see :doc:`cursors`). It cannot be joined to a
different table. It also cannot be in a subquery, a ``UNION`` (or ``EXCEPT`` or
``INTERSECT``), or the query of an ``INSERT``. The query changes the database,
so it cannot be in a ``READ ONLY`` transaction. A cursor runs the statement each
time that it opens. ``MERGE`` is not supported.

WHERE
-----

If there is no ``WHERE``, the result has all rows.

GROUP BY
--------

The ``GROUP BY`` clause puts rows into groups. Then, aggregate functions such as
``COUNT``, ``MIN`` and ``MAX`` calculate a value for each group.

If you use an aggregate function in the ``SELECT`` expressions, *all* rows go
into one group. For example:

.. code-block:: sql

  SELECT min(price) FROM products;

Otherwise, the ``GROUP BY`` columns make the groups, and an aggregate
expression has a value for each group. For example, to find the average price
in each city:

.. code-block:: sql

  SELECT city, AVG(price) FROM products GROUP BY city;

Each column in the ``SELECT`` expressions must be one of the ``GROUP BY``
columns, or only be in an aggregate function. Otherwise, the result is a
``42803`` error, because the column can have more than one value in each group.
``*`` is the same as each column. Thus, you can use it only when all of the
columns are in the ``GROUP BY``.

The ``ORDER BY`` of a grouped query can use a ``GROUP BY`` column that is not in
the ``SELECT`` expressions, such as
``SELECT AVG(price) FROM products GROUP BY city ORDER BY city``.

See :doc:`functions-aggregate` for the aggregate functions.

DISTINCT
--------

``SELECT DISTINCT`` removes duplicate rows from the result. Rows are duplicates
when each column is equal, and for this, ``NULL`` is equal to ``NULL``:

.. code-block:: sql

  SELECT DISTINCT city FROM products;

``SELECT ALL`` is the same as ``SELECT`` and keeps all of the rows.

With ``DISTINCT``, the ``ORDER BY`` can only use the columns in the ``SELECT``
expressions, or an expression that is also in the ``SELECT`` expressions. For
example, ``SELECT DISTINCT city FROM products ORDER BY price`` gives a
``42P10`` error, because each city can have more than one price.

HAVING
------

The ``HAVING`` clause removes groups, in the same way that ``WHERE`` removes
rows. It keeps only the groups where the condition is ``TRUE``. For example, to
find the cities with more than 10 products:

.. code-block:: sql

  SELECT city, COUNT(*) FROM products GROUP BY city HAVING COUNT(*) > 10;

The condition can use aggregate functions, also if they are not in the
``SELECT`` expressions. All other columns must be ``GROUP BY`` columns, the same
as in the ``SELECT`` expressions (otherwise, the result is a ``42803`` error).

Without a ``GROUP BY``, the full table is one group. Thus, the result has a
maximum of one row, also when the table is empty:

.. code-block:: sql

  SELECT COUNT(*) FROM products HAVING COUNT(*) = 0;

WITH
----

``WITH`` gives names to queries. The rest of the query can read them as
tables. Thus, you can write a query in steps:

.. code-block:: sql

  WITH city_totals (city, total) AS (
    SELECT city, SUM(price) FROM products GROUP BY city
  ), big_cities AS (
    SELECT city FROM city_totals WHERE total > 1000
  )
  SELECT * FROM products WHERE city IN (SELECT city FROM big_cities);

Each query can read the queries before it. The query after the ``WITH`` can read
all of them, any number of times (also in its subqueries). A name hides a table
with the same name. To use the table, put the schema before its name (such as
``public.products``).

The columns have the names of the columns of the query. If you give a list of column names, the columns have those names. You must give
the list when two columns have the same name.

A ``WITH`` can start the query of a statement, such as a ``SELECT``, a
:doc:`create-view` or an :doc:`insert`. It can also start a query in
parentheses, such as a subquery. A ``WITH`` in a subquery can read the names of
the ``WITH`` around it, and its own names hide them.

Each query runs only one time. Thus, each read of its name gets the same rows.
This is also true for a function that has a different value each time, such as
``RANDOM()``. A ``WITH`` in a subquery runs again each time the subquery runs.

WITH RECURSIVE
--------------

A query of a ``WITH RECURSIVE`` can read itself, for example to follow a
hierarchy or a graph. It is a ``UNION`` (or ``UNION ALL``) with one side
(usually the first) that does not read itself, which gives the first rows. The
other side reads the rows that the last step added, to find more rows. This
continues until a step adds no rows:

.. code-block:: sql

  CREATE TABLE employees (name VARCHAR(20), manager VARCHAR(20));

  -- Everyone who works for Alice, at any level.
  WITH RECURSIVE reports (name, level) AS (
    SELECT name, 1 FROM employees WHERE manager = 'Alice'
    UNION ALL
    SELECT e.name, r.level + 1 FROM employees e JOIN reports r ON e.manager = r.name
  )
  SELECT * FROM reports;

``UNION`` does not add a row that is already there. Thus, it stops also when the
rows have a cycle. ``UNION ALL`` keeps each row. Thus, a cycle never stops. A
query that always adds a row (such as ``SELECT n + 1 FROM n``) also never stops,
unless it has a ``WHERE`` to stop it.

Each query of a ``WITH RECURSIVE`` must have a list of column names. Their
types are the types of the side of the ``UNION`` that does not read the query.
All of the queries can read each name, also the queries before it. Thus,
queries can also read each other. They run together, and each one reads the
rows that the last step added to the others. Only one query of each cycle must
be a ``UNION`` with a side that does not read any of them:

.. code-block:: sql

  WITH RECURSIVE even (n) AS (
    VALUES 0
    UNION ALL
    SELECT n + 1 FROM odd WHERE n < 5
  ), odd (n) AS (
    SELECT n + 1 FROM even
  )
  SELECT * FROM odd;  -- 1, 3 and 5

A query reads itself through its own query, or through a query that it reads
each other with. In these queries, each ``SELECT`` can read a name only one
time (also a different one of them). It can read it only in ``FROM`` (also in
a subquery in ``FROM``), but not:

- In a ``SELECT`` with an aggregate function, such as ``COUNT(*)``.
- On the side of a ``LEFT``, ``RIGHT`` or ``FULL`` join that gets ``NULL``
  values for rows that do not match.
- On the right side of ``EXCEPT``, or in ``INTERSECT ALL`` or ``EXCEPT ALL``.
- In a query with ``FETCH FIRST``.

vsql does not support ``SEARCH`` and ``CYCLE`` at this time.

TABLE
-----

``TABLE <table_name>`` is a shorter form of ``SELECT * FROM <table_name>``.
You can use it in all places where a query can be, such as in a subquery:

.. code-block:: sql

  TABLE products ORDER BY price;

  SELECT COUNT(*) FROM (TABLE products) AS p;

UNION, EXCEPT and INTERSECT
---------------------------

``UNION``, ``EXCEPT`` and ``INTERSECT`` combine the rows of two queries:

.. list-table::
  :header-rows: 1

  * - Operator
    - Result

  * - ``UNION ALL``
    - The rows of the two queries.

  * - ``UNION`` (or ``UNION DISTINCT``)
    - Each distinct row of the two queries.

  * - ``EXCEPT ALL``
    - The rows of the left query. For each time that a row is in the right
      query, there is one less of that row.

  * - ``EXCEPT`` (or ``EXCEPT DISTINCT``)
    - Each distinct row of the left query that is not in the right query.

  * - ``INTERSECT ALL``
    - Each row that is in the two queries. The number of each row is the
      number in the query that has less of it.

  * - ``INTERSECT`` (or ``INTERSECT DISTINCT``)
    - Each distinct row that is in the two queries.

Rows are the same when each of their values are equal, and two ``NULL`` values
are the same. For example:

.. code-block:: sql

  SELECT city FROM customers
  UNION
  SELECT city FROM suppliers;

  SELECT id FROM products
  EXCEPT
  SELECT product_id FROM orders;

  SELECT city FROM customers
  INTERSECT
  SELECT city FROM suppliers;

The two queries must have the same number of columns. The types of each column
must be compatible (such as ``INTEGER`` and ``BIGINT``, or ``CHAR`` and
``VARCHAR``). Each column of the result has a type that holds the values of the
two queries (see :ref:`type-conversion:Combined Types`). It has the name of
that column in the left query.

``INTERSECT`` runs before ``UNION`` and ``EXCEPT``. Thus,
``a UNION b INTERSECT c`` is ``a UNION (b INTERSECT c)``. Otherwise, the
operators run from left to right. Use parentheses to change the sequence.

The ``ORDER BY``, ``OFFSET`` and ``FETCH FIRST`` at the end apply to the full
result. Thus, the ``ORDER BY`` can only use the columns of the result. A query
in parentheses can have its own:

.. code-block:: sql

  (SELECT name FROM products ORDER BY price DESC FETCH FIRST 3 ROWS ONLY)
  UNION ALL
  (SELECT name FROM products ORDER BY price FETCH FIRST 3 ROWS ONLY)
  ORDER BY name;

ORDER BY
--------

The ``ORDER BY`` clause sorts the rows.

Without an ``ORDER BY`` clause, the rows can come in a predictable sequence,
such as the sequence of insertion or of the ``PRIMARY KEY``. But do not
depend on this sequence, because it can change in a new version or for a
different plan. If the rows must be in a specified sequence, always use an
``ORDER BY`` clause.

The ``ORDER BY`` contains one or more expressions. Each expression can have
``ASC`` (from low to high) or ``DESC`` (from high to low). If it has neither,
it is ``ASC``.

A name in an expression of the ``ORDER BY`` is a column of the result, if the
result has a column with that name. Otherwise, it is a column of a table. Thus,
you can use the alias of a ``SELECT`` expression, also in a larger expression.
The alias hides a column of a table with the same name. For the column of the
table, use a qualified name:

.. code-block:: sql

  -- Ordered by the negative price (highest first).
  SELECT -price AS price FROM products ORDER BY price;

  -- Ordered by the original price (lowest first).
  SELECT -price AS price FROM products ORDER BY products.price;

If the result has more than one column with that name, the result is a
``42702`` (ambiguous column) error. A subquery or the argument of an aggregate
function in the ``ORDER BY`` cannot use an alias.

An expression can contain an aggregate function only if the query is grouped.
A query is grouped if it has a ``GROUP BY``, a ``HAVING`` or an aggregate
function in the ``SELECT`` expressions. The aggregate function does not have to
be in the ``SELECT`` expressions. For example:

.. code-block:: sql

  SELECT city FROM products GROUP BY city ORDER BY MAX(price);

After each sort key, ``NULLS FIRST`` or ``NULLS LAST`` puts the ``NULL`` values
before or after all of the other values. This does not change with the
direction. Thus, ``NULLS FIRST`` also puts them first for ``DESC``:

.. code-block:: sql

  SELECT name, price FROM products ORDER BY price DESC NULLS LAST, name;

Without ``NULLS FIRST`` or ``NULLS LAST``, ``NULL`` is less than all other
values in vsql (the SQL standard lets the database decide). Thus, it is first
for ``ASC`` and last for ``DESC``. This is also true for the ``ORDER BY`` of a
cursor, and of the ``WITHIN GROUP`` of an aggregate function.

OFFSET
------

``OFFSET`` skips that number of rows. If the ``OFFSET`` is more than the number
of rows, the result has no rows.

``ROW`` and ``ROWS`` are the same, and you can use each with any value. The two
words are only for grammar.

For the rules and errors of the row count, see `FETCH`_.

FETCH
-----

``FETCH`` sets the maximum number of rows in the result. You can use it
together with ``OFFSET``.

If the ``FETCH`` row count is more than the number of rows, the result has all
rows.

If there is no ``<integer>`` (for example ``FETCH FIRST ROW ONLY``), the row
count is ``1``. Thus, the result has only the first row.

The row counts of ``OFFSET`` and ``FETCH`` must be exact numerics with a scale of
0, such as ``INTEGER``. This is also true for a parameter. The errors are:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``42601``
    - A row count is not an exact numeric with a scale of 0, such as ``1.5``,
      ``2.0`` or ``'1'``.

  * - ``2201X``
    - The ``OFFSET`` is less than zero (invalid row count in result offset
      clause).

  * - ``2201W``
    - The ``FETCH`` row count is less than one (invalid row count in fetch first
      clause).

``<number> PERCENT`` gives that percentage of the rows. The number of rows
rounds up to a whole row. It can be any number, such as ``12.5``. The
percentage is of all of the rows of the query, before ``OFFSET`` skips rows:

.. code-block:: sql

  SELECT * FROM products ORDER BY price DESC FETCH FIRST 10 PERCENT ROWS ONLY;

The same as for all other counts, the result must be one or more rows.
Otherwise, the result is a ``2201W`` error. This is also true for a query with
no rows, because a percentage of no rows is zero rows.

``WITH TIES`` instead of ``ONLY`` also gives the rows after the last row that
have the same values for each ``ORDER BY`` expression. Thus, the result does not
lose a tie for the last position. This query gives the three highest prices,
and each other product with the same price as the third:

.. code-block:: sql

  SELECT * FROM products ORDER BY price DESC FETCH FIRST 3 ROWS WITH TIES;

``WITH TIES`` needs an ``ORDER BY`` in the same query (or in the same
parentheses). Otherwise, the result is a ``42601`` syntax error.

You can use ``PERCENT`` and ``WITH TIES`` together. The percentage gives the
number of rows, and then the rows that tie with the last row are added:

.. code-block:: sql

  SELECT * FROM products ORDER BY price DESC FETCH FIRST 10 PERCENT ROWS WITH TIES;

The same as for ``OFFSET``, ``ROW`` and ``ROWS`` are the same.

LIMIT
-----

``LIMIT <integer>`` is the same as ``FETCH FIRST <integer> ROWS ONLY``. This is
a vsql extension, not standard SQL, and its flag is ``V203-01`` (see
:doc:`sql-flagging`). If the SQL must be portable, use ``FETCH FIRST``. You can
use ``LIMIT`` in all places where ``FETCH FIRST`` can be. It has the same rules
for the row count (also the same ``2201W`` error), and it gives the same plan.

An ``OFFSET`` can be before or after the ``LIMIT``:

.. code-block:: sql

  SELECT * FROM products ORDER BY price LIMIT 10;

  SELECT * FROM products ORDER BY price LIMIT 10 OFFSET 20;

  SELECT * FROM products ORDER BY price OFFSET 20 LIMIT 10;

You can omit the ``ROW`` or ``ROWS`` of an ``OFFSET``, with or without a
``LIMIT`` or ``FETCH``. The flag for this is ``V203-02``:

.. code-block:: sql

  SELECT * FROM products ORDER BY price OFFSET 20;

``LIMIT <offset>, <count>`` is the same as ``LIMIT <count> OFFSET <offset>``.
The offset is first. The flag for this is ``V203-03``, and you cannot use it
with another ``OFFSET``:

.. code-block:: sql

  SELECT * FROM products ORDER BY price LIMIT 20, 10;

A query cannot have both ``LIMIT`` and ``FETCH``. There is no ``LIMIT ALL``.

``LIMIT`` is not a reserved word. Thus, it can be the name of a table or a
column, or an alias with or without ``AS``. It starts the clause only when a
row count follows it:

- In ``SELECT * FROM t LIMIT 5``, it is the clause.
- In ``SELECT * FROM t limit``, it is an alias.
- ``SELECT limit - 1 FROM t`` subtracts from a column with the name ``LIMIT``.
- In ``SELECT * FROM t LIMIT -1``, it is the clause.

EXPLAIN
-------

The query planner finds the best plan to run the ``SELECT``. To see this plan,
put ``EXPLAIN`` before the statement. See :doc:`explain`.

Examples
--------

.. code-block:: sql

  SELECT * FROM products;

  SELECT price * (1 + tax) AS total
  FROM products;

  SELECT * FROM products ORDER BY price;

See Also
--------

- :doc:`expressions`
- :doc:`explain`
- :doc:`values`
