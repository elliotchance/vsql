.. vernacular: checked

DROP SEQUENCE
=============

``DROP SEQUENCE`` deletes a sequence.

.. contents::

Syntax
------

.. code-block:: text

  DROP SEQUENCE [ IF EXISTS ] <sequence_name> [ CASCADE | RESTRICT ]

With ``RESTRICT``, the statement causes an error (and does nothing) if a
different object depends on the sequence. ``CASCADE`` also drops the objects
that depend on the sequence. But no object can depend on a sequence yet (such
as a column default), thus the two options are the same.

The SQL standard must have ``CASCADE`` or ``RESTRICT``. vsql also accepts a
statement without them, which is the same as ``RESTRICT``. The SQL flagger
flags this with ``V107-01``.

With ``IF EXISTS``, a sequence that does not exist does not cause an error.
Nothing changes, and the result is ``DROP SEQUENCE 0``. This includes a
sequence in a schema that does not exist. But a catalog that does not exist is
still an error. If the sequence exists, the statement is the same as
``DROP SEQUENCE``.

``IF EXISTS`` is a vsql extension, not standard SQL. The SQL flagger flags it
with ``V107-02`` (see :doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``3D000``
    - The catalog does not exist.

  * - ``42P01``
    - The sequence does not exist (without ``IF EXISTS``).

Examples
--------

.. code-block:: sql

   CREATE SEQUENCE foo;
   DROP SEQUENCE foo;
   -- msg: CREATE SEQUENCE 1
   -- msg: DROP SEQUENCE 1

See Also
--------

- :doc:`alter-sequence`
- :doc:`create-sequence`
