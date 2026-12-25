.. vernacular: checked

Compression Functions
=====================

.. contents::
   :local:
   :depth: 1

Compression functions make a binary string (see :doc:`binary`) shorter with
gzip (RFC 1952), and back. They are vsql extensions (see :doc:`sql-flagging`).

COMPRESS
^^^^^^^^

.. code-block:: sql

   COMPRESS(octets BINARY VARYING) BINARY VARYING
   COMPRESS(octets BINARY LARGE OBJECT) BINARY LARGE OBJECT

Compresses a binary string (see :doc:`binary`) with gzip (RFC 1952). Thus,
``DECOMPRESS`` or other programs (such as ``gzip``) can decompress it. The
result is a ``BINARY VARYING``, or a ``BINARY LARGE OBJECT`` for a
``BINARY LARGE OBJECT``. A ``BINARY(n)`` has its padding ``X'00'`` octets.

If the octets do not compress (such as random octets), the result is a little
longer than the argument. A ``BINARY VARYING`` result that is longer than
10485760 octets (the longest ``BINARY VARYING``) is a ``22001`` error.

The compressed octets can be different in a different version of vsql. But
``DECOMPRESS`` always returns the same octets.

``COMPRESS`` is a vsql extension flagged by ``V406-05`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES SUBSTRING(COMPRESS(X'CAFE') FROM 1 FOR 2);
  -- COL1: 1F8B

  VALUES OCTET_LENGTH(COMPRESS(CAST(X'00' AS BINARY(100000)))) < 1000;
  -- COL1: TRUE

  VALUES DECOMPRESS(COMPRESS(X'CAFE'));
  -- COL1: CAFE

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - SQL Server: ``COMPRESS``, also with gzip.
  - MySQL: ``COMPRESS``, with zlib (not gzip) after the length of the octets.
  - PostgreSQL and SQLite: none built in.
  - Oracle: ``UTL_COMPRESS.LZ_COMPRESS``, also with gzip.

DECOMPRESS
^^^^^^^^^^

.. code-block:: sql

   DECOMPRESS(octets BINARY VARYING) BINARY VARYING
   DECOMPRESS(octets BINARY LARGE OBJECT) BINARY LARGE OBJECT

Decompresses a binary string that is gzip (RFC 1952), such as the result of
``COMPRESS`` or a file that ``gzip`` made. ``DECOMPRESS(COMPRESS(x))`` is
always ``x``. Octets that are not gzip are a ``22023`` error. This includes
gzip that is cut short, or that has an incorrect CRC. gzip with more than one
member (such as two gzip files, one after the other) decompresses to all of
their octets.

The result is a ``BINARY VARYING``, or a ``BINARY LARGE OBJECT`` for a
``BINARY LARGE OBJECT``. A ``BINARY VARYING`` result that is longer than
10485760 octets (the longest ``BINARY VARYING``) is a ``22001`` error. The
error occurs immediately when the result is too long. Thus, a short argument
cannot use a large quantity of memory first.

``DECOMPRESS`` is a vsql extension flagged by ``V406-06`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES DECOMPRESS(X'1F8B0800000000000003CB48CDC9C9070086A6103605000000');
  -- COL1: 68656C6C6F

  VALUES DECOMPRESS(X'CAFE');
  -- error 22023: invalid parameter value: DECOMPRESS of octets that are not gzip

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - SQL Server: ``DECOMPRESS``, also of gzip.
  - MySQL: ``UNCOMPRESS``, of the result of its ``COMPRESS``.
  - PostgreSQL and SQLite: none built in.
  - Oracle: ``UTL_COMPRESS.LZ_UNCOMPRESS``, also of gzip.
