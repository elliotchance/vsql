.. vernacular: checked

SET CONSTRAINTS
===============

``SET CONSTRAINTS`` sets when vsql checks ``DEFERRABLE`` constraints, for the
remaining part of the transaction.

.. contents::

Syntax
------

.. code-block:: text

  SET CONSTRAINTS { ALL | <constraint_name> , ... } { DEFERRED | IMMEDIATE }

A deferred constraint is checked only at the ``COMMIT``. An immediate
constraint is checked at the end of each statement. See
:ref:`create-table:Deferrable Constraints`.

``ALL`` is all of the ``DEFERRABLE`` constraints. A constraint name can have
the schema (and the catalog) before it.

A statement can change a table while its constraint is deferred. Then, when
the constraint becomes ``IMMEDIATE``, vsql checks it immediately on all of the
rows of the table. If the constraint is not satisfied, the error is the error
of the constraint (such as ``23505``), and the constraint stays deferred.

Outside of a transaction, ``SET CONSTRAINTS`` is for the next transaction. At
the end of each transaction, each constraint gets its initial mode again
(``INITIALLY DEFERRED`` or ``INITIALLY IMMEDIATE``).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``42601``
    - The named constraint is not ``DEFERRABLE``.

  * - ``42704``
    - The named constraint does not exist.

Examples
--------

.. code-block:: sql

  CREATE TABLE t (x INT CONSTRAINT u UNIQUE DEFERRABLE);
  INSERT INTO t (x) VALUES (1);

  START TRANSACTION;
  SET CONSTRAINTS u DEFERRED;
  INSERT INTO t (x) VALUES (1);
  SET CONSTRAINTS u IMMEDIATE;
  DELETE FROM t WHERE x = 1;
  COMMIT;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: START TRANSACTION
  -- msg: SET CONSTRAINTS
  -- msg: INSERT 1
  -- error 23505: violates unique constraint: UNIQUE (X) on ":memory:".PUBLIC.T
  -- msg: DELETE 2
  -- msg: COMMIT

See Also
--------

- :doc:`commit`
- :doc:`create-table`
- :doc:`start-transaction`
