MERGE
=====

.. contents::

Syntax
------

.. code-block:: text

  MERGE INTO <table_name> [ [ AS ] <correlation_name> ]
  USING <source> ON <condition>
  <when_clause> ...

  <when_clause> ::=
      WHEN MATCHED THEN UPDATE SET <column_name> = <value> , ...
    | WHEN NOT MATCHED THEN INSERT [ ( <column_name> , ... ) ]
        [ OVERRIDING { USER | SYSTEM } VALUE ]
        VALUES ( <value> , ... )

``MERGE`` changes a table (the *target*) with the rows of another table or
query (the *source*). Each row of the source is compared with the rows of the
target with the ``ON`` condition:

- A row of the source that matches a row of the target updates it with the
  ``WHEN MATCHED`` clause. The values can reference the columns of the source
  and of the target.
- A row of the source that does not match any row of the target is inserted with
  the ``WHEN NOT MATCHED`` clause. The values can only reference the columns of
  the source.

A row of the source that has no clause for it is left out. Only the first
clause of each kind is used.

The source can be a table, or a query in parentheses with a correlation name
(such as ``(VALUES (1, 'a')) AS s (id, name)``). It cannot be a join, and it
cannot have the same name as the target.

vsql calculates all of the changes before it makes the first one. Thus, an
inserted row is never matched, and each value sees the table as it was before
the ``MERGE``. If more than one row of the source matches the same row of the
target, it is an error ``21000`` (cardinality violation), and nothing changes.

The rules of each change are the same as for an :doc:`update` or an
:doc:`insert`. This includes ``DEFAULT``, generated and identity columns,
``OVERRIDING``, and the constraints of the table.

The result (such as ``MERGE 3``) contains the number of rows that were updated
(including rows that already had the new values) and inserted. If the source
has no rows, the result is ``MERGE 0`` with the completion condition ``02000``
(no data), see :doc:`sqlstate`.

Examples
--------

.. code-block:: sql

  CREATE TABLE stock (id INT PRIMARY KEY, name VARCHAR(10), qty INT);
  INSERT INTO stock (id, name, qty) VALUES (1, 'Coffee', 10), (2, 'Bagel', 20);
  MERGE INTO stock USING (VALUES (2, 'Bagel', 5), (3, 'Tea', 30)) AS s (id, name, qty)
  ON stock.id = s.id
  WHEN MATCHED THEN UPDATE SET qty = stock.qty + s.qty
  WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.name, s.qty);
  SELECT * FROM stock;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: MERGE 2
  -- ID: 1 NAME: Coffee QTY: 10
  -- ID: 2 NAME: Bagel QTY: 25
  -- ID: 3 NAME: Tea QTY: 30

EXPLAIN
-------

``MERGE`` joins the rows of the source with the target (a ``LEFT JOIN``). When
the ``ON`` condition compares the ``PRIMARY KEY`` (or an index) of the target
with the source, vsql does not read the whole target. The ``EXPLAIN`` prefix
shows this plan. See :doc:`explain`.

Errors
------

``MERGE`` cannot update a row that a different open transaction changed or
deleted. This is a ``40001`` serialization failure. See :doc:`transactions`.

See Also
--------

- :doc:`insert`
- :doc:`update`
