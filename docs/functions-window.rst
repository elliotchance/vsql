Window Functions
================

.. contents::
   :local:
   :depth: 1

A window function calculates a value for each row from the rows of its
*window*, which is written in ``OVER (...)`` after the function:

- ``PARTITION BY column, ...`` splits the rows into partitions, which are
  numbered on their own. A partition is the rows that have the same values in
  those columns (``NULL`` values are the same). Without it, all of the rows
  are one partition.
- ``ORDER BY sort_key, ...`` is the order of the rows in each partition. It
  has the same form as the ``ORDER BY`` of a query, and the sort keys can be
  any expressions.

``OVER ()`` is one partition of all of the rows, in the order that they were
read. The window uses the rows after the ``WHERE``, ``GROUP BY`` and
``HAVING``. In a grouped query, each group is a row, so the window can use the
grouping columns and aggregate functions, such as ``OVER (ORDER BY COUNT(*)
DESC)``. The rows of the result stay in the same order, unless the query has
an ``ORDER BY``, which can also be a window function.

A window function can only be in the select list or the ``ORDER BY`` of a
query. To filter by its value, use it in a derived table (see the example of
`ROW_NUMBER`_).

Window functions are in the SQL standard (T611). There is no ``WINDOW`` clause
yet, so a window cannot have a name. There is also no frame (``ROWS``,
``RANGE`` or ``GROUPS``). ``PARTITION BY`` can only have columns.

ROW_NUMBER
^^^^^^^^^^

.. code-block:: sql

   ROW_NUMBER() OVER (window) INTEGER

The number of the row in its window partition, from 1, in the order of the
window's ``ORDER BY``. Without an ``ORDER BY``, the numbers are in the order
that vsql reads the rows. This is also true for rows that are equal for the
``ORDER BY``. Thus, the same query can give them different numbers.

The result is an ``INTEGER``. It can only be in the select list or the
``ORDER BY`` of a query. The window cannot contain another window function, a
subquery or a column of an outer query (all ``42601`` errors).

**Examples**

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(20), category VARCHAR(20), price NUMERIC(5, 2));
  INSERT INTO products (name, category, price) VALUES
    ('Apple', 'fruit', 1.50), ('Banana', 'fruit', 0.25),
    ('Carrot', 'vegetable', 0.75), ('Daikon', 'vegetable', 2.00);

  SELECT name, ROW_NUMBER() OVER (ORDER BY price) AS rn
  FROM products ORDER BY rn;
  -- NAME: Banana RN: 1
  -- NAME: Carrot RN: 2
  -- NAME: Apple RN: 3
  -- NAME: Daikon RN: 4

  SELECT name, category, ROW_NUMBER() OVER (PARTITION BY category ORDER BY price DESC) AS rn
  FROM products ORDER BY category, rn;
  -- NAME: Apple CATEGORY: fruit RN: 1
  -- NAME: Banana CATEGORY: fruit RN: 2
  -- NAME: Daikon CATEGORY: vegetable RN: 1
  -- NAME: Carrot CATEGORY: vegetable RN: 2

  -- The cheapest product of each category.
  SELECT name, category FROM (
    SELECT name, category, ROW_NUMBER() OVER (PARTITION BY category ORDER BY price) AS rn
    FROM products
  ) AS p
  WHERE rn = 1 ORDER BY category;
  -- NAME: Banana CATEGORY: fruit
  -- NAME: Carrot CATEGORY: vegetable

**Compatibility**

- **SQL standard:** T611 (elementary OLAP operations).
- **Other databases:** PostgreSQL, MySQL, SQLite, SQL Server and Oracle have
  the same syntax, and also have the ``WINDOW`` clause. PostgreSQL's result is
  a ``bigint``.
