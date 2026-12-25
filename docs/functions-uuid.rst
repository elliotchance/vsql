.. vernacular: checked

UUID Functions
==============

.. contents::
   :local:
   :depth: 1

UUID functions make a universally unique identifier (UUID, see RFC 9562). They
also change a UUID from its text to a ``BINARY(16)``, and back. The text is 32
lowercase hexadecimal digits in groups of 8, 4, 4, 4 and 12, with dashes
between the groups, such as ``f81d4fae-7dec-11d0-a765-00a0c91e6bf6``.

.. note::

   The random bits of a UUID come from the cryptographically secure random
   number generator of the operating system (not the generator of
   ``RANDOM``). Thus, you cannot predict a UUID from the UUIDs before it. A
   version 4 UUID has 122 random bits. Thus, you can use it where a guess is
   dangerous, such as a token in a link. A version 7 UUID has 62 random bits,
   which are also too many to guess. But a person who sees it can know when
   vsql made it, to a fraction of a millisecond.

You can keep a UUID as text (``CHARACTER(36)``). Or, you can keep it as a
``BINARY(16)``, which uses less than half of the space. To do this, use
``UUID_TO_BINARY`` and ``BINARY_TO_UUID``.

The generators return a different value each time. Thus, a ``CHECK``
constraint cannot use them.

BINARY_TO_UUID
^^^^^^^^^^^^^^

.. code-block:: sql

   BINARY_TO_UUID(octets BINARY VARYING) CHARACTER VARYING(36)

Changes the 16 octets of a UUID to its text, in lowercase. A binary string
that is not 16 octets is a ``22018`` error. It is the opposite of
``UUID_TO_BINARY``.

``BINARY_TO_UUID`` is a vsql extension flagged by ``V407-04`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES BINARY_TO_UUID(X'F81D4FAE7DEC11D0A76500A0C91E6BF6');
  -- COL1: f81d4fae-7dec-11d0-a765-00a0c91e6bf6

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - MySQL: ``BIN_TO_UUID``.
  - PostgreSQL: ``ENCODE(value, 'hex')::UUID::TEXT``.
  - SQL Server: ``CAST(value AS UNIQUEIDENTIFIER)``, which has the first three
    groups in the opposite byte order.
  - Oracle: ``LOWER(REGEXP_REPLACE(RAWTOHEX(value),
    '(.{8})(.{4})(.{4})(.{4})(.{12})', '\1-\2-\3-\4-\5'))``.
  - SQLite: none built in.

GENERATE_UUID_V4
^^^^^^^^^^^^^^^^

.. code-block:: sql

   GENERATE_UUID_V4() CHARACTER VARYING(36)

A version 4 UUID, which is random (but not the 6 bits of its version and
variant). It is the most usual type of UUID.

``GENERATE_UUID_V4`` is a vsql extension flagged by ``V407-01`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES GENERATE_UUID_V4();
  -- COL1: 0b5d2e8f-31c4-4a6e-9f02-7c1d8e3b5a64

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``GEN_RANDOM_UUID`` or ``UUIDV4`` (18 and later).
  - MySQL: ``UUID`` is version 1 (from the time and the host), not random.
  - SQL Server: ``NEWID``, in uppercase.
  - Oracle: ``SYS_GUID`` is 16 random octets, not a version 4 UUID.
  - SQLite: none built in.

GENERATE_UUID_V7
^^^^^^^^^^^^^^^^

.. code-block:: sql

   GENERATE_UUID_V7() CHARACTER VARYING(36)

A version 7 UUID. It starts with the time (in milliseconds after
1970-01-01 00:00:00 UTC, and then a fraction of the millisecond). The remaining
bits are random. They sort in the sequence that vsql made them. Thus, they are
a better primary key than a version 4 UUID. New rows go at the end of the
index, not at a random position in it.

Each UUID that a connection makes is larger than the UUID before it. This is
also true when vsql makes two UUIDs in the same fraction of a millisecond, or
when the clock goes back. UUIDs from different connections at approximately
the same time can be out of sequence.

``GENERATE_UUID_V7`` is a vsql extension flagged by ``V407-02`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES GENERATE_UUID_V7();
  -- COL1: 019a8c6e-4b21-7d3a-8e5f-2a9c4b7d1e03

  VALUES GENERATE_UUID_V7() < GENERATE_UUID_V7();
  -- COL1: TRUE

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``UUIDV7`` (18 and later).
  - MySQL, SQLite, SQL Server and Oracle: none built in.

UUID_TO_BINARY
^^^^^^^^^^^^^^

.. code-block:: sql

   UUID_TO_BINARY(string CHARACTER VARYING) BINARY(16)

Changes the text of a UUID (with digits in uppercase or lowercase) to its 16
octets. The text must be 8, 4, 4, 4 and 12 hexadecimal digits, with dashes
between the groups. A different text is a ``22018`` error, also without the
dashes or in braces.

``UUID_TO_BINARY`` is a vsql extension flagged by ``V407-03`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES UUID_TO_BINARY('f81d4fae-7dec-11d0-a765-00a0c91e6bf6');
  -- COL1: F81D4FAE7DEC11D0A76500A0C91E6BF6

  CREATE TABLE users (id BINARY(16) PRIMARY KEY, name VARCHAR(50));
  INSERT INTO users VALUES (UUID_TO_BINARY(GENERATE_UUID_V7()), 'Alice');

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - MySQL: ``UUID_TO_BIN``, which also accepts the UUID without dashes or in
    braces.
  - PostgreSQL: ``DECODE(REPLACE(text, '-', ''), 'hex')``.
  - SQL Server: ``CAST(CAST(text AS UNIQUEIDENTIFIER) AS BINARY(16))``, which
    has the first three groups in the opposite byte order.
  - Oracle: ``HEXTORAW(REPLACE(text, '-', ''))``.
  - SQLite: ``UNHEX(REPLACE(text, '-', ''))``.
