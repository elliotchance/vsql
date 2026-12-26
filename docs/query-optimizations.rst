.. vernacular: checked

Query Optimizations
===================

Each optimization that vsql can apply to a query has a code, such as ``Q301-01``
for a hash join. The ``OPTIMIZATIONS`` column has the codes of each step of the
plan. The ``EXPLAIN()`` table function and ``VSQL.LAST_EXPLAIN`` (see
:doc:`explain`) have this column. Thus, you can see what vsql did, and you do not
have to read the full plan. The ``EXPLAIN`` statement does not show this column. A code is also a stable name
for an optimization in an issue, a release note or a test.

.. code-block:: sql

   SELECT step, description, optimizations FROM EXPLAIN('SELECT x FROM t WHERE id = 2');
   -- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01, Q203-01
   -- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL

``SHOW OPTIMIZATIONS`` (see :doc:`show-optimizations`) and
``VSQL.OPTIMIZATIONS`` (see :doc:`vsql-schema`) list each code, with a short
description.

Codes
-----

A code is ``QXXX-YY``, in the same form as the Feature IDs of the SQL flagger
(see :doc:`sql-flagging`). ``QXXX`` is a group of optimizations, and ``YY`` is
one of them. The first digit is the part of the planner:

- ``Q1XX``: Rewrites of expressions, subqueries and functions (see :doc:`query-optimizations-q1xx`).
- ``Q2XX``: Access paths, which are how vsql reads the rows of a table (see
  :doc:`query-optimizations-q2xx`).
- ``Q3XX``: Joins (see :doc:`query-optimizations-q3xx`).
- ``Q4XX``: Aggregation and sorting (see :doc:`query-optimizations-q4xx`).
- ``Q5XX``: Caching (see :doc:`query-optimizations-q5xx`).

The letter is Q (for query), because no part of the SQL standard uses it for
its Feature IDs. Part 4 (PSM) uses P.

A code always means the same optimization. When vsql changes an optimization,
the rules of its code change only in a way that has the same purpose. A code is
never used again for a different optimization. When vsql no longer does an
optimization, its code stays in these docs, marked as retired.

The rules of a code describe it: what vsql does, and exactly when. A rule
also says when the optimization changes something that you can see, other than
the plan and the time (such as an error that does not occur).

Steps
-----

A code is on the step that the optimization made, or that it changed:

- When an optimization makes a step do its work differently, the code is on
  that step. For example, a read of a range of the ``PRIMARY KEY`` (Q201-01).
- When an optimization removes a step, the code is on the step that does its
  work. For example, vsql does not sort the rows when it reads them in the
  order of a key (Q401-01). Thus, the code is on the step that reads them.
- When an optimization adds a step, the code is on that step. For example, a
  filter of the rows of a table before a join (Q303-01).
- When an optimization makes more than one step, the code is on each of them.
  For example, both steps of a hash join (Q301-01).

A step can have more than one code, and most steps have none. The codes of a
step are sorted, and separated by ``,``. ``OPTIMIZATIONS`` is ``NULL`` for a
step without a code.

``EXPLAIN()`` does not run the statement, so a code is on a step
when the plan has that optimization. ``VSQL.LAST_EXPLAIN`` (see
:ref:`explain:After a Statement Runs`) is the plan that ran. Thus, it also has
the codes that depend on how the statement ran, such as a plan that vsql kept
(Q501-01).

Turning Optimizations Off
-------------------------

``SET OPTIMIZATIONS DISABLE`` stops optimizations for the connection, and
``SET OPTIMIZATIONS ENABLE`` starts them again (see
:doc:`set-optimizations`). The rules of each code say what vsql does when the
optimization is off.

.. code-block:: sql

   SET OPTIMIZATIONS DISABLE 'Q201-01';
   SELECT step, description, optimizations FROM EXPLAIN('SELECT x FROM t WHERE id = 2');
   -- msg: SET OPTIMIZATIONS 1
   -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 2 OPTIMIZATIONS: NULL
   -- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL

Tests
-----

A test that only needs to check that vsql used an optimization can read
``VSQL.LAST_EXPLAIN`` after the statement, instead of the whole plan. Thus, the
test does not change when a different part of the plan changes:

.. code-block:: sql

   SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x;
   SELECT step, operator FROM vsql.last_explain WHERE optimizations LIKE '%Q301-01%';
   -- STEP: 3 OPERATOR: HASH_BUILD
   -- STEP: 4 OPERATOR: HASH_JOIN

Examples
--------

The examples on each page use these tables:

.. code-block:: sql

   CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
   CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
   INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
   INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

.. toctree::
   :hidden:

   query-optimizations-q1xx.rst
   query-optimizations-q2xx.rst
   query-optimizations-q3xx.rst
   query-optimizations-q4xx.rst
   query-optimizations-q5xx.rst
