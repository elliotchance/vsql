SET COSTS
=========

.. contents::

Syntax
------

.. code-block:: text

  SET COSTS <ref> TO <value> [ , <ref> TO <value> ]...

  <ref> ::=
      <name> [ , <name> ]...
    | ALL

  <value> ::=
      <number>
    | DEFAULT
    | CALIBRATED

``SET COSTS`` changes the weights of the costs of the current catalog. The cost
of a step of a plan is each count of its work times the weight of that work
(see ``ACTUAL_COST`` in :ref:`explain:After a Statement Runs`). For now, the
weights only change ``ACTUAL_COST`` and ``ESTIMATED_COST`` (see
:ref:`explain:Estimated Work and Cost`), not which plan vsql chooses.

The weights are:

.. list-table::
  :header-rows: 1

  * - Name
    - The weight of each

  * - ``ROW``
    - Row that the step gives (``ACTUAL_ROWS``).

  * - ``LOOP``
    - Time that the step runs (``ACTUAL_LOOPS``).

  * - ``ROW_READ``
    - Row that the step reads from a table or an index
      (``ACTUAL_ROWS_READ``). It's always 1, and the other weights are relative
      to it.

  * - ``PAGE_READ``
    - Page of the database that the step reads (``ACTUAL_PAGES_READ``).

  * - ``EVALUATION``
    - Expression that the step calculates for a row (``ACTUAL_EVALUATIONS``).

  * - ``HASH_PROBE``
    - Value that the step looks for in a hash table (``ACTUAL_HASH_PROBES``).

  * - ``SORT_COMPARISON``
    - Comparison of a step that sorts its n rows (``SORT`` and
      ``HASH_AGGREGATE``), which is about n × log2(n).

Each ``<ref>`` is a list of names (in any case), or ``ALL`` for each weight.
The list ends at ``TO``, so a ``,`` after a ``<value>`` starts the next
``<ref>``. The ``<ref>``\ s are done in order, so a later one can change a
weight again:

.. code-block:: sql

  SET COSTS PAGE_READ TO 25;
  SET COSTS HASH_PROBE, PAGE_READ TO 2.5;
  SET COSTS PAGE_READ TO 25, EVALUATION TO 0.4;
  SET COSTS ALL TO DEFAULT, PAGE_READ TO CALIBRATED;

The ``<value>`` is one of:

- A number, which can be a parameter, such as ``SET COSTS PAGE_READ TO ?``.
  A negative number is a ``22023`` error, and ``NULL`` is a ``22004`` error.
- ``DEFAULT``, which is the weight that vsql has. A new catalog starts with
  these weights.
- ``CALIBRATED``, which measures the weight on this computer (see
  `Calibration`_).

``ROW_READ`` is always 1, so ``ROW_READ TO DEFAULT`` and ``ROW_READ TO
CALIBRATED`` don't change it, and ``ROW_READ TO <number>`` is a ``22023``
error. A number for ``ALL`` is also a ``22023`` error, so ``ALL`` can only be
``DEFAULT`` or ``CALIBRATED``. A name that isn't a weight is a ``22023`` error.
An error changes no weight.

The result is ``SET COSTS`` and the number of weights that it changed.

The weights are kept in the catalog (see :ref:`file-format:Cost Object`), so they're the same for each connection, and they stay
when the database is closed. A file that's copied to a different computer
keeps its weights. Use ``SET COSTS ALL TO DEFAULT`` or ``SET COSTS ALL TO
CALIBRATED`` to change them. A file made by a version of vsql before
``SET COSTS`` has the default weights, until ``SET COSTS`` changes them.

Unlike other ``SET`` statements, ``SET COSTS`` changes the database, like an
``UPDATE``. It's part of the transaction, so ``ROLLBACK`` undoes it, and the
other connections see the new weights after ``COMMIT``. It can't be in a
``READ ONLY`` transaction (``25006``), and two transactions can't change the
same weight at the same time (``40001``).

Each catalog has its own weights, and ``SET COSTS`` changes the weights of the
current catalog (see :doc:`set-catalog`). ``ACTUAL_COST`` and
``ESTIMATED_COST`` in ``VSQL.LAST_EXPLAIN`` use the weights of the catalog of
the view, and ``ESTIMATED_COST`` in ``EXPLAIN()`` uses the weights of the
current catalog.

``SET COSTS`` is a vsql extension, flagged as ``V018-01`` (see
:doc:`sql-flagging-v0xx`).

VSQL.COSTS
----------

``SHOW COSTS`` (see :doc:`show-costs`) and the ``COSTS`` view of the
``VSQL`` schema (see :doc:`vsql-schema`) have the weights of the catalog.
``VSQL.COSTS`` has a row for each weight, with these columns:

- ``NAME``: the name of the weight, such as ``PAGE_READ``.
- ``WEIGHT DOUBLE PRECISION``: the weight.
- ``DEFAULT_WEIGHT DOUBLE PRECISION``: the weight that ``DEFAULT`` sets.
- ``SOURCE``: what set the weight. It's ``DEFAULT``, ``SET`` (a number) or
  ``CALIBRATED``.
- ``CHANGED_AT TIMESTAMP(6) WITH TIME ZONE``: when the weight changed, in UTC.
  It's ``NULL`` for a file that doesn't have the weight.

``VSQL.COSTS`` is flagged as ``V604-01`` (see :doc:`sql-flagging-v6xx`).

Calibration
-----------

``CALIBRATED`` runs 19 queries, which each do mostly one kind of work, on new
tables of 2,000, 10,000 and 40,000 rows, 7 times each. Then it finds the weights
that best fit the time of each step (with non-negative least squares, relative
to the time of each step). Each weight that is ``CALIBRATED`` in the statement
comes from the same measurement. This takes a few seconds, before the statement
changes the weights.

For a database file, the tables are in a new file next to it (with the same page
size), which is removed after. So ``PAGE_READ`` is the time to read a page from
that disk. For a database in memory, the tables are also in memory.

``VSQL.LAST_CALIBRATION`` has the steps of the last calibration of the
connection, so you can see how well the weights fit each step:

- ``QUERY``: the query.
- ``TABLE_ROWS BIGINT``: the rows of the tables of the query.
- ``STEP INTEGER`` and ``OPERATOR``: the step of the plan of the query (see
  :doc:`explain`).
- ``ACTUAL_TIME DOUBLE PRECISION``: the time of the step, in seconds (the
  median of the times that it ran).
- ``ACTUAL_COST DOUBLE PRECISION``: the cost of the step with the new weights.
- ``PREDICTED_TIME DOUBLE PRECISION``: the time of the step that the new weights
  predict, in seconds. A step that takes much longer does work that isn't
  counted.

A step that took less than 0.05 milliseconds isn't used, and isn't in the view.
``VSQL.LAST_CALIBRATION`` is flagged as ``V604-02`` (see
:doc:`sql-flagging-v6xx`).

Examples
--------

.. code-block:: sql

  SET COSTS PAGE_READ TO 25;
  -- msg: SET COSTS 1

  SELECT name, weight, source FROM vsql.costs WHERE source <> 'DEFAULT';
  -- NAME: PAGE_READ WEIGHT: 25e0 SOURCE: SET

  SET COSTS ALL TO DEFAULT;
  -- msg: SET COSTS 7

  SET COSTS PAGE_READ TO CALIBRATED;
  -- msg: SET COSTS 1

See Also
--------

- :doc:`explain`
- :doc:`show-costs`
- :doc:`vsql-schema`
