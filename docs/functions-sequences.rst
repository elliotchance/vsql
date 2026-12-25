.. vernacular: checked

Sequence Functions
==================

.. contents::
   :local:
   :depth: 1

Sequence functions return the values that this session (connection) took
from sequences (see :doc:`create-sequence`), and from the sequences of identity
columns. ``NEXT VALUE FOR`` takes a value (see
:ref:`expressions:NEXT VALUE FOR`).

CURRVAL
^^^^^^^

.. code-block:: sql

   CURRVAL(name CHARACTER VARYING) BIGINT

``CURRVAL`` is the value that ``NEXT VALUE FOR`` (see
:ref:`expressions:NEXT VALUE FOR`) last returned for the sequence ``name`` in
this session (connection). Usually, you use it to get a generated key after
an :doc:`insert`.

``name`` is a string, as in PostgreSQL. vsql reads it as an identifier:
``'seq1'`` is the sequence ``SEQ1``, and ``'"seq1"'`` is ``seq1``. It can have
a schema, such as ``'myschema.seq1'``. Otherwise, the sequence is in the
current schema. A sequence that does not exist is a ``42P01`` error.

If this session did not take a value from the sequence, it is a ``55000``
error. When a different session takes values from the same sequence, the value
does not change. A rollback does not change it, the same as the sequence. It is
always a ``BIGINT``, for all types of sequence.

``CURRVAL`` is NOT DETERMINISTIC. Thus, a ``CHECK`` constraint or a generated
column cannot use it.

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
    which is not only for this session.
  - MySQL and SQLite have no sequences.

LASTVAL
^^^^^^^

.. code-block:: sql

   LASTVAL() BIGINT

``LASTVAL`` is the last value that this session (connection) took from a
sequence. That is ``NEXT VALUE FOR`` (see :ref:`expressions:NEXT VALUE FOR`), or
the value of an identity column (see :doc:`create-table`). The identity column
can be out of the :doc:`insert`, or set to ``DEFAULT``.

If this session did not take a value from a sequence, it is a ``55000`` error.
Like ``CURRVAL``, other sessions and a rollback do not change it, and it is NOT
DETERMINISTIC.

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
