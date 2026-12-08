Encoding Functions
==================

.. contents::
   :local:
   :depth: 1

Encoding functions change text to binary strings (see :doc:`binary`) or code
points, and back. They're vsql extensions (see :doc:`sql-flagging`).

BASE64_TO_BINARY
^^^^^^^^^^^^^^^^

.. code-block:: sql

   BASE64_TO_BINARY(string CHARACTER VARYING) BINARY VARYING
   BASE64_TO_BINARY(string CHARACTER LARGE OBJECT) BINARY LARGE OBJECT

Converts base64 (RFC 4648, with ``+`` and ``/``) to a binary string (see
:doc:`binary`). The ``=`` padding at the end is optional, and whitespace (such
as the line breaks that some other databases add) is ignored. Anything else,
including the URL-safe ``-`` and ``_``, is a ``22018`` error. It's the opposite
of ``BINARY_TO_BASE64``.

``BASE64_TO_BINARY`` is a vsql extension flagged by ``V406-04`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES BASE64_TO_BINARY('TWFu');
  -- COL1: 4D616E

  VALUES BASE64_TO_BINARY('TQ');
  -- COL1: 4D

  VALUES BASE64_TO_BINARY('TW-u');
  -- error 22018: invalid character value for cast

**Compatibility**

- **SQL standard:** not standard. There's no ``CAST`` between a binary string
  and a character string.
- **Other databases:**

  - MySQL: ``FROM_BASE64``, invalid base64 is ``NULL``.
  - PostgreSQL: ``DECODE(value, 'base64')``.
  - SQLite and SQL Server: none built in.
  - Oracle: ``UTL_ENCODE.BASE64_DECODE``, of a ``RAW``.

BINARY_TO_BASE64
^^^^^^^^^^^^^^^^

.. code-block:: sql

   BINARY_TO_BASE64(octets BINARY VARYING) CHARACTER VARYING
   BINARY_TO_BASE64(octets BINARY LARGE OBJECT) CHARACTER LARGE OBJECT

Converts a binary string (see :doc:`binary`) to base64 (RFC 4648, with ``+``
and ``/``), 4 characters for every 3 octets, with ``=`` padding at the end and
no line breaks. A ``BINARY(n)`` includes its padding ``X'00'`` octets. A result
that's longer than 10485760 characters (the longest ``CHARACTER VARYING``) is a
``22001`` error. ``BASE64_TO_BINARY`` converts it back.

``BINARY_TO_BASE64`` is a vsql extension flagged by ``V406-03`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES BINARY_TO_BASE64(X'4D616E');
  -- COL1: TWFu

  VALUES BINARY_TO_BASE64(X'4D');
  -- COL1: TQ==

**Compatibility**

- **SQL standard:** not standard. There's no ``CAST`` between a binary string
  and a character string.
- **Other databases:**

  - MySQL: ``TO_BASE64``, with a line break after every 76 characters.
  - PostgreSQL: ``ENCODE(value, 'base64')``, with a line break after every 76
    characters.
  - SQLite and SQL Server: none built in.
  - Oracle: ``UTL_ENCODE.BASE64_ENCODE``, which returns a ``RAW``.

BINARY_TO_HEX
^^^^^^^^^^^^^

.. code-block:: sql

   BINARY_TO_HEX(octets BINARY VARYING) CHARACTER VARYING
   BINARY_TO_HEX(octets BINARY LARGE OBJECT) CHARACTER LARGE OBJECT

Converts a binary string (see :doc:`binary`) to two upper case hexadecimal
digits for each octet, the same way that it's shown. A ``BINARY(n)`` includes
its padding ``X'00'`` octets. A result that's longer than 10485760 characters
(the longest ``CHARACTER VARYING``) is a ``22001`` error. ``HEX_TO_BINARY``
converts it back.

``BINARY_TO_HEX`` is a vsql extension flagged by ``V406-01`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES BINARY_TO_HEX(X'CAFE');
  -- COL1: CAFE

  VALUES BINARY_TO_HEX(CAST(X'01' AS BINARY(3)));
  -- COL1: 010000

**Compatibility**

- **SQL standard:** not standard. There's no ``CAST`` between a binary string
  and a character string.
- **Other databases:**

  - MySQL and SQLite: ``HEX``. It also accepts a character string (its bytes)
    or a number.
  - PostgreSQL: ``ENCODE(value, 'hex')``, in lower case.
  - SQL Server: ``CONVERT(VARCHAR(MAX), value, 2)``.
  - Oracle: ``RAWTOHEX``.

CHR
^^^

.. code-block:: sql

   CHR(code_point BIGINT) CHARACTER VARYING(1)

The character with a Unicode code point, the opposite of ``UNICODE``. 0, a
negative number, a surrogate (``0xD800`` to ``0xDFFF``) or a number above
``0x10FFFF`` is a ``22023`` error (invalid parameter value), and a Unicode
noncharacter (such as ``0xFFFF``) is a ``22029`` error, the same as in a
``U&`` string.

``CHR`` is a vsql extension flagged by ``V404-05`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES CHR(65);
  -- COL1: A

  VALUES CHR(128522);
  -- COL1: 😊

  VALUES CHR(0);
  -- error 22023: invalid parameter value: CHR: 0 is not a valid Unicode code point

**Compatibility**

- **SQL standard:** not standard. A constant character can be written with a
  Unicode escape, such as ``U&'\+01F60A'`` (see :doc:`text`), but there's no
  standard function for a code point that isn't a constant.
- **Other databases:**

  - PostgreSQL and Oracle: ``CHR``.
  - MySQL: ``CHAR(n USING utf8mb4)``.
  - SQLite: ``CHAR``.
  - SQL Server: ``NCHAR``.

HEX_TO_BINARY
^^^^^^^^^^^^^

.. code-block:: sql

   HEX_TO_BINARY(string CHARACTER VARYING) BINARY VARYING
   HEX_TO_BINARY(string CHARACTER LARGE OBJECT) BINARY LARGE OBJECT

Converts pairs of hexadecimal digits (in upper or lower case) to a binary
string (see :doc:`binary`), one octet for each pair. Anything else, including
an odd number of digits or spaces, is a ``22018`` error. It's the opposite of
``BINARY_TO_HEX``.

``HEX_TO_BINARY`` is a vsql extension flagged by ``V406-02`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES HEX_TO_BINARY('cafe');
  -- COL1: CAFE

  VALUES HEX_TO_BINARY('ABC');
  -- error 22018: invalid character value for cast

**Compatibility**

- **SQL standard:** not standard. There's no ``CAST`` between a binary string
  and a character string.
- **Other databases:**

  - MySQL: ``UNHEX``, an odd number of digits has a leading ``0`` and anything
    else is ``NULL``.
  - SQLite: ``UNHEX``, anything else is ``NULL``.
  - PostgreSQL: ``DECODE(value, 'hex')``.
  - SQL Server: ``CONVERT(VARBINARY(MAX), value, 2)``.
  - Oracle: ``HEXTORAW``.

UNICODE
^^^^^^^

.. code-block:: sql

   UNICODE(string CHARACTER VARYING) INTEGER

The Unicode code point of the first character of the string. An empty string is
0, and the padding of a ``CHARACTER(n)`` counts, so
``UNICODE(CAST('' AS CHARACTER(3)))`` is 32 (a space). It's the opposite of
``CHR``.

``UNICODE`` is a vsql extension flagged by ``V404-06`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES UNICODE('A');
  -- COL1: 65

  VALUES UNICODE('é');
  -- COL1: 233

  VALUES UNICODE('');
  -- COL1: 0

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``ASCII``.
  - MySQL: ``ORD`` (``ASCII`` is only the first byte).
  - SQLite: ``UNICODE``.
  - SQL Server: ``UNICODE``.
  - Oracle: ``ASCII`` (of the first byte in the database character set).
