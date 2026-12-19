.. vernacular: checked

IP Address Functions
====================

.. contents::
   :local:
   :depth: 1

IP address functions change an IPv4 or IPv6 address from its text to a binary
string (see :doc:`binary`), and back. They also find if an address is in a CIDR
range. There is no IP address type. An IPv4 address is 4 octets, and an IPv6
address is 16 octets. Thus, a ``VARBINARY(16)`` can hold the two types.

.. code-block:: sql

  CREATE TABLE visits (ip VARBINARY(16), visited_at TIMESTAMP);
  INSERT INTO visits VALUES (IP_TO_BINARY('192.168.1.10'), CURRENT_TIMESTAMP);
  SELECT BINARY_TO_IP(ip) FROM visits WHERE IP_IN_RANGE(ip, '192.168.0.0/16');

The text of an address is:

.. list-table::
  :header-rows: 1

  * - Family
    - Text
    - Not correct

  * - IPv4
    - 4 decimal numbers from 0 to 255 with dots between them, such as
      ``192.168.1.10``.
    - A number with a leading zero (such as ``010.0.0.1``), because some old
      parsers read it as octal.

  * - IPv6
    - 8 groups of 1 to 4 hexadecimal digits with colons between them. One
      series of groups of zeros can be ``::``. The last two groups can be an
      IPv4 address, such as ``::ffff:1.2.3.4``.
    - A zone ID (such as ``fe80::1%eth0``).

``BINARY_TO_IP`` always writes an IPv6 address in the canonical form of RFC
5952. Thus, use ``BINARY_TO_IP(IP_TO_BINARY(text))`` to compare or keep
addresses that have different forms.

.. note::

   The octets of addresses of the same family sort in the sequence of the
   addresses. Thus, an ``ORDER BY`` or an index on the binary string is
   correct.

.. caution::

   Do not mix IPv4 (4 octets) and IPv6 (16 octets) addresses in a column that
   you sort. The IPv4 addresses sort between the IPv6 addresses.

.. note::

   An IPv4-mapped IPv6 address (``::ffff:0:0/96``, such as ``::ffff:1.2.3.4``)
   stays an IPv6 address of 16 octets. It is not in an IPv4 range. Thus,
   ``IP_IN_RANGE('::ffff:10.0.0.1', '10.0.0.0/8')`` is ``FALSE``, but it is in
   ``'::ffff:10.0.0.0/104'``. Databases are different for this. PostgreSQL
   also keeps it as IPv6, and ``IS_IPV4_MAPPED`` of MySQL finds it.

BINARY_TO_IP
^^^^^^^^^^^^

.. code-block:: sql

   BINARY_TO_IP(octets BINARY VARYING) CHARACTER VARYING(39)

Changes the octets of an IP address to its text. 4 octets are an IPv4
address, such as ``192.168.1.10``. 16 octets are an IPv6 address, in the
canonical form of RFC 5952. This form has lowercase digits without leading
zeros. The longest series of two or more groups of zeros is ``::``.

An IPv4-mapped address (``::ffff:0:0/96``) ends with its IPv4 address, such as
``::ffff:1.2.3.4``. A binary string of a different length is a ``22018``
error. It is the opposite of ``IP_TO_BINARY``.

``BINARY_TO_IP`` is a vsql extension flagged by ``V417-02`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES BINARY_TO_IP(X'C0A8010A');
  -- COL1: 192.168.1.10

  VALUES BINARY_TO_IP(IP_TO_BINARY('2001:0DB8:0:0:0:0:0:1'));
  -- COL1: 2001:db8::1

  VALUES BINARY_TO_IP(IP_TO_BINARY('::FFFF:1.2.3.4'));
  -- COL1: ::ffff:1.2.3.4

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - MySQL: ``INET6_NTOA``.
  - PostgreSQL: ``HOST`` of an ``inet``.
  - SQL Server, Oracle and SQLite: none built in.

IP_IN_RANGE
^^^^^^^^^^^

.. code-block:: sql

   IP_IN_RANGE(ip CHARACTER VARYING, cidr CHARACTER VARYING) BOOLEAN
   IP_IN_RANGE(ip BINARY VARYING, cidr CHARACTER VARYING) BOOLEAN

``TRUE`` if the address is in the CIDR range, such as ``'10.0.0.0/8'`` or
``'2001:db8::/32'``. This is when the first bits of the address are the same as
the range. The prefix length after the ``/`` is the number of these bits. The
other bits of the range can be different from zero.

The address can be its text or its octets (see ``IP_TO_BINARY``). An address
of the other family (IPv4 or IPv6) gives ``FALSE``. An IPv4-mapped IPv6 address
in an IPv4 range also gives ``FALSE``.

An address that is not correct is a ``22018`` error. The range must be an
address, a ``/`` and a prefix length (a maximum of 32 for IPv4, and 128 for
IPv6). Otherwise, it is a ``22023`` error.

``IP_IN_RANGE`` is a vsql extension flagged by ``V417-03`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES IP_IN_RANGE('192.168.1.10', '192.168.0.0/16');
  -- COL1: TRUE

  VALUES IP_IN_RANGE(IP_TO_BINARY('2001:db8::1'), '2001:db8::/32');
  -- COL1: TRUE

  VALUES IP_IN_RANGE('10.0.0.1', '2001:db8::/32');
  -- COL1: FALSE

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``ip << cidr`` or ``ip <<= cidr`` with the ``inet`` and
    ``cidr`` types.
  - MySQL, SQL Server, Oracle and SQLite: none built in.

IP_TO_BINARY
^^^^^^^^^^^^

.. code-block:: sql

   IP_TO_BINARY(string CHARACTER VARYING) BINARY VARYING(16)

Changes the text of an IPv4 address to 4 octets, or an IPv6 address to 16
octets. The digits of an IPv6 address can be uppercase or lowercase. It can
use ``::``, and it can end with an IPv4 address. Text that is not an address
is a ``22018`` error. This includes an IPv4 octet with a leading zero (such as
``010.0.0.1``), and an IPv6 zone ID (such as ``fe80::1%eth0``).

An IPv4-mapped IPv6 address (such as ``::ffff:1.2.3.4``) stays 16 octets. vsql
does not change it to IPv4.

``IP_TO_BINARY`` is a vsql extension flagged by ``V417-01`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES IP_TO_BINARY('192.168.1.10');
  -- COL1: C0A8010A

  VALUES IP_TO_BINARY('2001:db8::1');
  -- COL1: 20010DB8000000000000000000000001

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - MySQL: ``INET6_ATON``.
  - PostgreSQL: a cast to ``inet``.
  - SQL Server, Oracle and SQLite: none built in.

IS_IPV4
^^^^^^^

.. code-block:: sql

   IS_IPV4(string CHARACTER VARYING) BOOLEAN

``TRUE`` if the text is an IPv4 address that ``IP_TO_BINARY`` accepts.
Otherwise, ``FALSE`` (never an error). An IPv4-mapped IPv6 address (such as
``::ffff:1.2.3.4``) is ``FALSE``.

``IS_IPV4`` is a vsql extension flagged by ``V417-04`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES IS_IPV4('192.168.1.10');
  -- COL1: TRUE

  VALUES IS_IPV4('192.168.1.256');
  -- COL1: FALSE

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - MySQL: ``IS_IPV4``.
  - PostgreSQL, SQL Server, Oracle and SQLite: none built in.

IS_IPV6
^^^^^^^

.. code-block:: sql

   IS_IPV6(string CHARACTER VARYING) BOOLEAN

``TRUE`` if the text is an IPv6 address that ``IP_TO_BINARY`` accepts.
Otherwise, ``FALSE`` (never an error).

``IS_IPV6`` is a vsql extension flagged by ``V417-05`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES IS_IPV6('2001:db8::1');
  -- COL1: TRUE

  VALUES IS_IPV6('192.168.1.10');
  -- COL1: FALSE

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - MySQL: ``IS_IPV6``.
  - PostgreSQL, SQL Server, Oracle and SQLite: none built in.
