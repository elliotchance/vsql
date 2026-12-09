SET OPTIMIZATIONS
=================

.. contents::

Syntax
------

.. code-block:: text

  SET OPTIMIZATIONS DISABLE <codes>
  SET OPTIMIZATIONS DISABLE ALL
  SET OPTIMIZATIONS ENABLE <codes>
  SET OPTIMIZATIONS ENABLE ALL

``SET OPTIMIZATIONS`` turns query optimizations off (``DISABLE``) and on again
(``ENABLE``) for the connection (see :doc:`query-optimizations`). All of them
are on when the connection opens. vsql then makes its plans as if it can't use
the optimizations that are off. Use it to:

- Find if an optimization causes a wrong result or an error. If the result is
  correct when it's off, the optimization has a bug.
- Stop vsql from using an optimization that has a bug, until a new version
  fixes it.
- See how much faster a query is with an optimization.

``<codes>`` is a character string, which can be a parameter. It's a list of
codes, separated by ``,``. Each one can be:

- A code, such as ``Q301-01``.
- A group, such as ``Q301``, which is each code in the group.
- An area, such as ``Q3``, which is each code of the joins.
- ``ALL``, which is each code.

The case of the letters and the spaces don't matter. A code that isn't known is
a ``22023`` error, and no optimization changes. ``NULL`` is a ``22004`` error.
``ALL`` without quotes is the same as ``'ALL'``.

``DISABLE`` turns off the codes, and ``ENABLE`` turns them on. The other codes
don't change. So these statements turn off all of the joins except Q302:

.. code-block:: sql

  SET OPTIMIZATIONS DISABLE 'Q3';
  SET OPTIMIZATIONS ENABLE 'Q302';

``SET OPTIMIZATIONS`` doesn't start a transaction, and it can be used in one.
``ROLLBACK`` doesn't undo it. After it, a query that ran before is planned
again (Q501-01), so a plan that vsql kept doesn't use an optimization that is
off.

The ``IS_ENABLED`` column of ``SHOW OPTIMIZATIONS`` (see
:doc:`show-optimizations`) and ``VSQL.OPTIMIZATIONS`` (see
:doc:`vsql-schema`) is ``NO`` for each code that is off.

The ``disabled_optimizations`` field of ``ConnectionOptions`` turns the codes
off when the connection opens, in the same way as ``SET OPTIMIZATIONS
DISABLE`` (see :doc:`v-api`). A code that isn't known is an error when the
connection opens.

The result of a query is the same with or without an optimization, except for
what the rules of its code say (see :doc:`query-optimizations`). For example,
without Q102-01 a view calculates each column, so an error in a column that the
query doesn't use is raised.

``SET OPTIMIZATIONS`` is a vsql extension, flagged as ``V017-01`` (see
:doc:`sql-flagging-v0xx`).

Examples
--------

.. code-block:: sql

  SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x');
  -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
  -- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
  -- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01
  -- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.X OPTIMIZATIONS: Q301-01
  -- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL

  SET OPTIMIZATIONS DISABLE 'Q301-01';
  -- msg: SET OPTIMIZATIONS 1

  SELECT step, description, optimizations FROM EXPLAIN('SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x');
  -- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
  -- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
  -- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on U.T_ID = T.X OPTIMIZATIONS: NULL
  -- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3 OPTIMIZATIONS: NULL

  SET OPTIMIZATIONS ENABLE ALL;
  -- msg: SET OPTIMIZATIONS 1

See Also
--------

- :doc:`query-optimizations`
- :doc:`explain`
- :doc:`show-optimizations`
