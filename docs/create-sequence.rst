CREATE SEQUENCE
===============

``CREATE SEQUENCE`` creates a sequence. A sequence is an atomic counter that
gives unique numbers in order.

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ TEMPORARY ] SEQUENCE [ IF NOT EXISTS ] <sequence_name> [ <option> ... ]

A sequence can have a minimum and a maximum value. It can also cycle (start
again) between them.

``NEXT VALUE FOR`` gets a value from a sequence (see
:ref:`expressions:NEXT VALUE FOR`). A sequence is not part of the transaction.
Thus, a sequence never gives the same value two times, also when the
transaction that used the value rolls back.

``CURRVAL('seq1')`` is the value that ``NEXT VALUE FOR seq1`` returned last in
this session. ``LASTVAL()`` is the last value from all sequences (see
:ref:`functions-sequences:CURRVAL`). Use them to get a generated key after an
:doc:`insert`.

IF NOT EXISTS
-------------

With ``IF NOT EXISTS``, a sequence with the same name in the same schema does
not cause an error. Nothing changes, and the result is ``CREATE SEQUENCE 0``.
The sequence that exists keeps its options and its current value. vsql does not
compare the new options with it, and it checks only their syntax. If the
sequence does not exist, the statement is the same as ``CREATE SEQUENCE``, and
the result is ``CREATE SEQUENCE 1``. A schema that does not exist is still an
error.

``IF NOT EXISTS`` is a vsql extension, not standard SQL. The SQL flagger flags
it with ``V106-01`` (see :doc:`sql-flagging`).

Temporary Sequences
-------------------

``CREATE TEMPORARY SEQUENCE`` creates a sequence that only this connection can
use. vsql drops the sequence when the connection closes, and does not write it to
a file.

.. code-block:: sql

  CREATE TABLE lines (id INTEGER, line VARCHAR(100));
  CREATE TEMPORARY SEQUENCE line_numbers;
  INSERT INTO lines VALUES (NEXT VALUE FOR line_numbers, 'Hello');
  SELECT id FROM lines;
  -- ID: 1

The sequence is in a schema, the same as a different sequence. The schema cannot
have a permanent sequence with the same name (``42P07``). No connection can create
one while the temporary sequence exists (see
:ref:`catalogs-and-schemas:Temporary Objects`).

``CREATE TEMPORARY SEQUENCE`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V106-02`` (see :doc:`sql-flagging`).

Options
-------

Each ``<option>`` is one of these options (in any order):

.. code-block:: text

   AS <data_type>
   START WITH <number>
   INCREMENT BY <number>
   MINVALUE <number>
   NO MINVALUE
   MAXVALUE <number>
   NO MAXVALUE
   CYCLE
   NO CYCLE

The default ``INCREMENT BY`` is 1. The defaults of the other options depend on
the direction of the ``INCREMENT BY``:

.. list-table::
  :header-rows: 1

  * - Option
    - Default for a positive ``INCREMENT BY``
    - Default for a negative ``INCREMENT BY``

  * - ``MINVALUE`` (or ``NO MINVALUE``)
    - 1
    - The smallest value of the data type (-9223372036854775808 for a
      ``BIGINT``)

  * - ``MAXVALUE`` (or ``NO MAXVALUE``)
    - The largest value of the data type (9223372036854775807 for a
      ``BIGINT``)
    - -1

  * - ``START WITH``
    - The ``MINVALUE``
    - The ``MAXVALUE``

  * - ``CYCLE`` or ``NO CYCLE``
    - ``NO CYCLE``
    - ``NO CYCLE``

Thus, by default a sequence starts at 1 (or -1). A ``START WITH`` outside of
these limits must have a ``MINVALUE`` or ``MAXVALUE``. With ``CYCLE``, the
sequence starts again at the minimum value (or at the maximum value for a
negative ``INCREMENT BY``).

Data Type
---------

``AS <data_type>`` is the data type of the values of the sequence. It is also
the type of ``NEXT VALUE FOR``. The default is ``BIGINT``. It must be an exact
numeric type with a scale of 0: ``SMALLINT``, ``INTEGER``, ``BIGINT``,
``NUMERIC(p)`` or ``DECIMAL(p)``. All of the other options must be values of the
data type:

.. code-block:: sql

  CREATE SEQUENCE seq1 AS SMALLINT START WITH 32767;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  -- msg: CREATE SEQUENCE 1
  -- COL1: 32767
  -- error 2200H: sequence generator limit exceeded: PUBLIC.SEQ1

  CREATE SEQUENCE seq2 AS SMALLINT MAXVALUE 40000;
  -- error 42601: syntax error: MAXVALUE (40000) is out of range for SMALLINT

The values are always in the range of a ``BIGINT``. Thus, a ``NUMERIC`` or
``DECIMAL`` without a precision, or with a precision of more than 18, has the
same limits as a ``BIGINT``.

The value of ``NEXT VALUE FOR`` depends on how many times vsql calculates the
expression. Thus, you cannot use it in these places (``42601``):

- A ``WHERE``, a ``HAVING``, a join condition or an ``ORDER BY``.
- An aggregate function.
- A grouped query (a ``GROUP BY``, a ``HAVING`` or an aggregate function in the
  select list).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2200H``
    - ``NEXT VALUE FOR`` goes past the limit of a sequence without ``CYCLE``.

  * - ``3F000``
    - The schema does not exist.

  * - ``42601``
    - An option is not valid, such as a value that is not in the data type or
      a ``START WITH`` outside of the limits.

  * - ``42P07``
    - A sequence with the same name is in the schema (without
      ``IF NOT EXISTS``).

Examples
--------

A sequence with no options starts at 1, and it increments by 1:

.. code-block:: sql

  CREATE SEQUENCE seq1;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  -- msg: CREATE SEQUENCE 1
  -- COL1: 1
  -- COL1: 2

A sequence returns an error if it goes past its limits:

.. code-block:: sql

  CREATE SEQUENCE seq1 START WITH 10 INCREMENT BY 5 MAXVALUE 20;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  -- msg: CREATE SEQUENCE 1
  -- COL1: 10
  -- COL1: 15
  -- COL1: 20
  -- error 2200H: sequence generator limit exceeded: PUBLIC.SEQ1

With ``CYCLE``, the sequence starts again:

.. code-block:: sql

  CREATE SEQUENCE seq1 MINVALUE 10 INCREMENT BY 5 MAXVALUE 20 CYCLE;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1, 2, 3) AS t;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1, 2, 3) AS t;
  -- msg: CREATE SEQUENCE 1
  -- COL1: 10
  -- COL1: 15
  -- COL1: 20
  -- COL1: 10
  -- COL1: 15
  -- COL1: 20

See Also
--------

- :doc:`alter-sequence`
- :doc:`drop-sequence`
