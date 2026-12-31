MERGE
=====

``MERGE`` updates, deletes and inserts rows of a table with the rows of a different
table or query, in one statement.

.. contents::

Syntax
------

.. code-block:: text

  MERGE INTO <table_name> [ [ AS ] <correlation_name> ]
  USING <source> ON <condition>
  <when_clause> ...

  <when_clause> ::=
      WHEN MATCHED [ AND <condition> ] THEN
        { UPDATE SET <column_name> = <value> , ... | DELETE }
    | WHEN NOT MATCHED [ AND <condition> ] THEN
        INSERT [ ( <column_name> , ... ) ]
        [ OVERRIDING { USER | SYSTEM } VALUE ]
        VALUES ( <value> , ... )

The table that ``MERGE`` changes is the *target*. It can be a table or an
updatable view (see :doc:`create-view`). The *source* is a table, a view, or a
query in parentheses with a correlation name (such as
``(VALUES (1, 'a')) AS s (id, name)``). The source cannot be a join, and it cannot
have the same name as the target. To use the target as its own source, give one of
them a correlation name.

vsql compares each row of the source with the rows of the target, with the
condition of ``ON``:

- If a row of the source matches a row of the target, a ``WHEN MATCHED`` clause
  updates or deletes the row of the target. The values and the condition of the
  clause can use the columns of the source and the target.
- If a row of the source does not match a row of the target, a
  ``WHEN NOT MATCHED`` clause inserts a row. The values and the condition of the
  clause can use only the columns of the source.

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

Clauses with Conditions
-----------------------

There can be more than one clause of each kind. A row uses the first clause of its
kind that has a true condition, or that has no condition. If there is no such
clause, ``MERGE`` does nothing with the row.

.. code-block:: sql

  CREATE TABLE stock (id INT PRIMARY KEY, qty INT);
  CREATE TABLE sold (id INT, qty INT);
  INSERT INTO stock VALUES (1, 10), (2, 20), (3, 30);
  INSERT INTO sold VALUES (1, 10), (2, 5), (4, 0), (5, 1);
  MERGE INTO stock USING sold ON stock.id = sold.id
  WHEN MATCHED AND stock.qty <= sold.qty THEN DELETE
  WHEN MATCHED THEN UPDATE SET qty = stock.qty - sold.qty
  WHEN NOT MATCHED AND sold.qty > 0 THEN INSERT VALUES (sold.id, -sold.qty);
  SELECT * FROM stock;
  -- msg: CREATE TABLE 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 3
  -- msg: INSERT 4
  -- msg: MERGE 4
  -- ID: 2 QTY: 15
  -- ID: 3 QTY: 30
  -- ID: 5 QTY: -1

More than one clause of the same kind, or a condition, is Feature F313. ``DELETE``
is Feature F314.

Changes
-------

vsql calculates all of the changes before it makes the first one. Thus, each value
and condition uses the table as it was before the ``MERGE``, and an inserted row
never matches a row of the source.

A row of the target can use a clause with only one row of the source. If more than
one row of the source matches it for the same clause, the result is a ``21000`` error
(cardinality violation). Then, nothing changes.

The rules of each change are the same as for an :doc:`update`, a :doc:`delete` or
an :doc:`insert`. This includes ``DEFAULT``, generated and identity columns,
``OVERRIDING`` and constraints. vsql updates and deletes the rows (with their
referential actions) before it inserts rows. It examines the constraints after all
of the changes. For example, an inserted row can have the key of a deleted row.

If the target is a view, ``MERGE`` sees only the rows of the view, and makes the
changes to the table that the view reads. A row that is not in the view does not
match, but an inserted row still cannot have the same key.

Result
------

The number in the result (such as ``MERGE 3``) is the sum of these two numbers:

- If there is a ``WHEN MATCHED`` clause, the number of matches between a row of the
  source and a row of the target.
- If there is a ``WHEN NOT MATCHED`` clause, the number of rows of the source that
  do not match.

The SQL standard does not use the conditions of the clauses for this number. Thus,
the number includes a row that ``MERGE`` does not change because no condition is
true.

If the source has no rows, the result is ``MERGE 0`` with the completion condition
``02000`` (no data). See :doc:`sqlstate`.

EXPLAIN
-------

``MERGE`` joins the rows of the source with the rows of the target. If the
condition of ``ON`` compares the ``PRIMARY KEY`` (or an index) of the target with
the source, vsql does not have to read all of the target. To see this plan, put
``EXPLAIN`` before the statement. See :doc:`explain`.

Errors
------

``MERGE`` cannot change a row that another transaction changed or deleted and did
not commit. The result is a ``40001`` serialization failure, and vsql rolls back
the transaction, thus you can try it again. See :doc:`transactions`.

See Also
--------

- :doc:`delete`
- :doc:`insert`
- :doc:`update`
