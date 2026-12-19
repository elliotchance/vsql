.. vernacular: checked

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
of a step of a plan is the total of each count of its work times the weight of
that work (see ``ACTUAL_COST`` in :ref:`explain:After a Statement Runs`). At
this time, the weights change only ``ACTUAL_COST`` and ``ESTIMATED_COST`` (see
:ref:`explain:Estimated Work and Cost`). They do not change the plan that vsql
selects.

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
      (``ACTUAL_ROWS_READ``). It is always 1, and the other weights are
      relative to it.

  * - ``PAGE_READ``
    - Page of the database that the step reads (``ACTUAL_PAGES_READ``).

  * - ``EVALUATION``
    - Expression that the step calculates for a row (``ACTUAL_EVALUATIONS``).

  * - ``HASH_PROBE``
    - Value that the step looks for in a hash table (``ACTUAL_HASH_PROBES``).

  * - ``SORT_COMPARISON``
    - Comparison of a step that sorts its n rows (``SORT`` and
      ``HASH_AGGREGATE``). The number of comparisons is approximately
      n × log2(n).

Each ``<ref>`` is a list of names (in uppercase or lowercase), or ``ALL`` for
each weight. The list ends at ``TO``. Thus, a ``,`` after a ``<value>`` starts
the next ``<ref>``. vsql sets the ``<ref>``\ s in sequence. Thus, a later
``<ref>`` can change a weight again:

.. code-block:: sql

  SET COSTS PAGE_READ TO 25;
  SET COSTS HASH_PROBE, PAGE_READ TO 2.5;
  SET COSTS PAGE_READ TO 25, EVALUATION TO 0.4;
  SET COSTS ALL TO DEFAULT, PAGE_READ TO CALIBRATED;

The ``<value>`` is one of:

.. list-table::
  :header-rows: 1

  * - Value
    - Weight

  * - A number
    - That number. It can be a parameter, such as
      ``SET COSTS PAGE_READ TO ?``.

  * - ``DEFAULT``
    - The weight that vsql has. A new catalog starts with these weights.

  * - ``CALIBRATED``
    - The weight that vsql measures on this computer (see `Calibration`_).

``ROW_READ`` is always 1. Thus, ``ROW_READ TO DEFAULT`` and
``ROW_READ TO CALIBRATED`` do not change it. An error changes no weight. The
errors are:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``22023``
    - A negative number.

  * - ``22023``
    - A number for ``ROW_READ`` or ``ALL``. They can only be ``DEFAULT`` or
      ``CALIBRATED``.

  * - ``22023``
    - A name that is not a weight.

  * - ``22004``
    - A parameter that is ``NULL``.

  * - ``25006``
    - ``SET COSTS`` in a ``READ ONLY`` transaction.

  * - ``40001``
    - Two transactions change the same weight at the same time.

The result is ``SET COSTS`` and the number of weights that it sets.

The catalog keeps the weights (see :ref:`file-format:Cost Object`). Thus, they
are the same for each connection, and they stay when the database closes. A
file keeps its weights when you copy it to a different computer. To change
them, use ``SET COSTS ALL TO DEFAULT`` or ``SET COSTS ALL TO CALIBRATED``. A
file from a version of vsql before ``SET COSTS`` has the default weights, until
``SET COSTS`` changes them.

``SET COSTS`` changes the database, the same as an ``UPDATE``. Other ``SET``
statements do not. It is part of the transaction. Thus, ``ROLLBACK`` removes
the change, and the other connections see the new weights after ``COMMIT``.

Each catalog has its own weights, and ``SET COSTS`` changes the weights of the
current catalog (see :doc:`set-catalog`). ``ACTUAL_COST`` and
``ESTIMATED_COST`` in ``VSQL.LAST_EXPLAIN`` use the weights of the catalog of
the view, and ``ESTIMATED_COST`` in ``EXPLAIN()`` uses the weights of the
current catalog.

``SET COSTS`` is a vsql extension, with the flag ``V018-01`` (see
:doc:`sql-flagging-v0xx`).

VSQL.COSTS
----------

``SHOW COSTS`` (see :doc:`show-costs`) and the ``COSTS`` view of the
``VSQL`` schema (see :doc:`vsql-schema`) have the weights of the catalog.
``VSQL.COSTS`` has a row for each weight, with these columns:

.. list-table::
  :header-rows: 1

  * - Column
    - Type
    - Value

  * - ``NAME``
    - ``VARCHAR``
    - The name of the weight, such as ``PAGE_READ``.

  * - ``WEIGHT``
    - ``DOUBLE PRECISION``
    - The weight.

  * - ``DEFAULT_WEIGHT``
    - ``DOUBLE PRECISION``
    - The weight that ``DEFAULT`` sets.

  * - ``SOURCE``
    - ``VARCHAR``
    - What set the weight: ``DEFAULT``, ``SET`` (a number) or ``CALIBRATED``.

  * - ``CHANGED_AT``
    - ``TIMESTAMP(6) WITH TIME ZONE``
    - When the weight changed, in UTC. It is ``NULL`` for a file that does
      not have the weight.

The flag of ``VSQL.COSTS`` is ``V604-01`` (see :doc:`sql-flagging-v6xx`).

Calibration
-----------

``CALIBRATED`` runs 19 queries on new tables of 2,000, 10,000 and 40,000 rows,
7 times each. Each query does mostly one type of work. Then, it finds the
weights that best fit the time of each step (with non-negative least squares,
relative to the time of each step). Each weight that is ``CALIBRATED`` in the
statement comes from the same measurement. This takes some seconds, before the
statement changes the weights.

For a database file, the tables are in a new file adjacent to it (with the same
page size). vsql removes this file after the calibration. Thus, ``PAGE_READ`` is
the time to read a page from that disk. For a database in memory, the tables
are also in memory.

``VSQL.LAST_CALIBRATION`` has the steps of the last calibration of the
connection. Thus, you can see how well the weights fit each step:

.. list-table::
  :header-rows: 1

  * - Column
    - Type
    - Value

  * - ``QUERY``
    - ``VARCHAR``
    - The query.

  * - ``TABLE_ROWS``
    - ``BIGINT``
    - The rows of the tables of the query.

  * - ``STEP``
    - ``INTEGER``
    - The step of the plan of the query (see :doc:`explain`).

  * - ``OPERATOR``
    - ``VARCHAR``
    - The operator of the step.

  * - ``ACTUAL_TIME``
    - ``DOUBLE PRECISION``
    - The time of the step, in seconds (the median of the times that it ran).

  * - ``ACTUAL_COST``
    - ``DOUBLE PRECISION``
    - The cost of the step with the new weights.

  * - ``PREDICTED_TIME``
    - ``DOUBLE PRECISION``
    - The time of the step that the new weights predict, in seconds. If a step
      takes much longer, it does work that vsql does not count.

The calibration does not use a step that took less than 0.05 milliseconds, and
the view does not show it. The flag of ``VSQL.LAST_CALIBRATION`` is
``V604-02`` (see :doc:`sql-flagging-v6xx`).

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
