.. vernacular: checked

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
are on when the connection opens. vsql then makes its plans as if it cannot use
the optimizations that are off. Use it to:

- Find if an optimization causes an incorrect result or an error. If the result
  is correct when the optimization is off, the optimization has a bug.
- Stop the use of an optimization that has a bug, until a new version of vsql
  repairs it.
- See how much faster a query is with an optimization.

``<codes>`` is a character string, and it can be a parameter. It is a list of
codes, with ``,`` between them. Each item can be:

.. list-table::
  :header-rows: 1

  * - Item
    - Example
    - Codes

  * - A code
    - ``Q301-01``
    - That code.

  * - A group
    - ``Q301``
    - Each code in the group.

  * - An area
    - ``Q3``
    - Each code of the area (``Q3`` is the joins).

  * - ``ALL``
    - ``ALL``
    - Each code.

Uppercase and lowercase letters are the same, and vsql ignores spaces.
``ALL`` without quotes is the same as ``'ALL'``. The errors are:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``22023``
    - A code that vsql does not know. No optimization changes.

  * - ``22004``
    - ``NULL``.

``DISABLE`` turns off the codes, and ``ENABLE`` turns them on. The other codes
do not change. Thus, these statements turn off all of the joins, but not Q302:

.. code-block:: sql

  SET OPTIMIZATIONS DISABLE 'Q3';
  SET OPTIMIZATIONS ENABLE 'Q302';

``SET OPTIMIZATIONS`` does not start a transaction, and you can use it in a
transaction. ``ROLLBACK`` does not remove its change. After it, vsql plans a
query that ran before again (Q501-01). Thus, a plan that vsql kept does not use
an optimization that is off.

The ``IS_ENABLED`` column of ``SHOW OPTIMIZATIONS`` (see
:doc:`show-optimizations`) and ``VSQL.OPTIMIZATIONS`` (see
:doc:`vsql-schema`) is ``NO`` for each code that is off.

The ``disabled_optimizations`` field of ``ConnectionOptions`` turns the codes
off when the connection opens, in the same way as ``SET OPTIMIZATIONS DISABLE``
(see :doc:`v-api`). If vsql does not know a code, the connection does not open,
and it gives an error.

The result of a query is the same with or without an optimization, but the
rules of its code can give exceptions (see :doc:`query-optimizations`). For
example, without Q102-01, a view calculates each column. Thus, a column that
the query does not use can cause an error.

``SET OPTIMIZATIONS`` is a vsql extension, with the flag ``V017-01`` (see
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
