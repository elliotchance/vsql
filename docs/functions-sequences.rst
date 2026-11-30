Sequence Functions
==================

.. contents::
   :local:
   :depth: 1

Sequence functions return the values that this session (connection) has taken
from sequences (see :doc:`create-sequence`), including the sequences of identity
columns. A value is taken with ``NEXT VALUE FOR`` (see
:ref:`expressions:NEXT VALUE FOR`).

CURRVAL
^^^^^^^

.. code-block:: sql

   CURRVAL(name CHARACTER VARYING) BIGINT

``CURRVAL`` is the value that ``NEXT VALUE FOR`` (see
:ref:`expressions:NEXT VALUE FOR`) last returned for the sequence ``name`` in
this session (connection). It's mostly used to get a generated key back after
an :doc:`insert`.

``name`` is a string, like PostgreSQL, which is read as an identifier: ``'seq1'``
is the sequence ``SEQ1`` and ``'"seq1"'`` is ``seq1``. It can have a schema, such
as ``'myschema.seq1'``, otherwise it's in the current schema. A sequence that
doesn't exist is a ``42P01`` error.

It's a ``55000`` error if this session hasn't taken a value from the sequence
yet. Another session taking values from the same sequence doesn't change it, and
it isn't rolled back, the same as the sequence itself. It's always a ``BIGINT``,
whatever the type of the sequence.

``CURRVAL`` is NOT DETERMINISTIC, so it can't be used in a ``CHECK`` constraint
or a generated column.

**Examples**

.. code-block:: sql

  CREATE SEQUENCE seq1;
  CREATE TABLE t (id INT, x VARCHAR(10));
  INSERT INTO t (id, x) VALUES (NEXT VALUE FOR seq1, 'a');
  VALUES CURRVAL('seq1');
  -- msg: CREATE SEQUENCE 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- COL1: 1

**Compatibility**

- **SQL standard:** Not in the SQL standard. ``CURRVAL`` is a vsql extension
  flagged by ``V413-01`` (see :doc:`sql-flagging`).
- **Other databases:**

  - PostgreSQL: ``currval('seq1')``.
  - Oracle: ``seq1.CURRVAL``.
  - SQL Server: ``SELECT current_value FROM sys.sequences WHERE name = 'seq1'``,
    which isn't only for this session.
  - MySQL and SQLite have no sequences.

LASTVAL
^^^^^^^

.. code-block:: sql

   LASTVAL() BIGINT

``LASTVAL`` is the value that was last taken from any sequence in this session
(connection). That includes ``NEXT VALUE FOR`` (see
:ref:`expressions:NEXT VALUE FOR`) and the value of an identity column (see
:doc:`create-table`), whether the column was left out of an :doc:`insert` or set
to ``DEFAULT``.

It's a ``55000`` error if this session hasn't taken a value from a sequence yet.
Like ``CURRVAL``, other sessions don't change it, it isn't rolled back, and it's
NOT DETERMINISTIC.

**Examples**

.. code-block:: sql

  CREATE TABLE t (id INT GENERATED ALWAYS AS IDENTITY, x VARCHAR(10));
  INSERT INTO t (x) VALUES ('a');
  INSERT INTO t (x) VALUES ('b');
  VALUES LASTVAL();
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: INSERT 1
  -- COL1: 2

**Compatibility**

- **SQL standard:** Not in the SQL standard. ``LASTVAL`` is a vsql extension
  flagged by ``V413-02`` (see :doc:`sql-flagging`).
- **Other databases:**

  - PostgreSQL: ``lastval()``.
  - MySQL: ``LAST_INSERT_ID()``, the first ``AUTO_INCREMENT`` value of the last
    ``INSERT``.
  - SQLite: ``last_insert_rowid()``, the rowid of the last row inserted.
  - SQL Server: ``SCOPE_IDENTITY()``, the last identity value in the same scope.
