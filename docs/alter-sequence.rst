.. vernacular: checked

ALTER SEQUENCE
==============

``ALTER SEQUENCE`` changes the options of a sequence.

.. contents::

Syntax
------

.. code-block:: text

  ALTER SEQUENCE <sequence_name> { <option> ... }

Options
-------

Each ``<option>`` is one of these options (in any order):

.. code-block:: text

   RESTART
   RESTART WITH <number>
   INCREMENT BY <number>
   MINVALUE <number>
   NO MINVALUE
   MAXVALUE <number>
   NO MAXVALUE
   CYCLE
   NO CYCLE

``RESTART`` (without ``WITH <number>``) goes back to the ``START WITH`` value
of the sequence.

Only ``RESTART`` changes the current value of the sequence. The current value
is the last value that ``NEXT VALUE FOR`` returned. For example, after you
change the ``INCREMENT BY``, the next value is the last value plus the new
increment. A sequence that did not return a value yet (or that restarted) still
returns its ``START WITH`` (or ``RESTART``) value first.

``NO MINVALUE`` and ``NO MAXVALUE`` are the default limits of
:ref:`create-sequence:Options`, for the direction of the new ``INCREMENT BY``.
The limits that the statement does not have stay the same, also when
``INCREMENT BY`` changes the direction of the sequence. For example, a sequence
without options that changes to ``INCREMENT BY -1`` still has a minimum value
of 1.

A new ``MINVALUE``, ``MAXVALUE``, ``NO MINVALUE`` or ``NO MAXVALUE`` must
include the next value (or the ``RESTART`` value). vsql does not check the
limits that do not change. Thus, a sequence that went past its ``MAXVALUE`` can
continue with ``CYCLE``, ``NO MAXVALUE`` or a higher ``MAXVALUE``.

You cannot change the data type of a sequence. The new options must be values
of its data type (see :ref:`create-sequence:Data Type`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``42601``
    - An option is not valid, such as a limit that does not include the next
      value.

  * - ``42P01``
    - The sequence does not exist.

Examples
--------

.. code-block:: sql

   CREATE SEQUENCE seq1;
   SELECT NEXT VALUE FOR seq1 FROM (VALUES 1, 2) AS t;
   ALTER SEQUENCE seq1 RESTART;
   SELECT NEXT VALUE FOR seq1 FROM (VALUES 1, 2) AS t;
   -- msg: CREATE SEQUENCE 1
   -- COL1: 1
   -- COL1: 2
   -- msg: ALTER SEQUENCE 1
   -- COL1: 1
   -- COL1: 2

   CREATE SEQUENCE seq2;
   SELECT NEXT VALUE FOR seq2 FROM (VALUES 1) AS t;
   ALTER SEQUENCE seq2 INCREMENT BY 5;
   SELECT NEXT VALUE FOR seq2 FROM (VALUES 1, 2) AS t;
   -- msg: CREATE SEQUENCE 1
   -- COL1: 1
   -- msg: ALTER SEQUENCE 1
   -- COL1: 6
   -- COL1: 11

See Also
--------

- :doc:`create-sequence`
- :doc:`drop-sequence`
