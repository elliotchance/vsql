Encryption Functions
====================

.. contents::
   :local:
   :depth: 1

Encryption functions encrypt a value with a key. Only a person who has the key
can read the value. vsql supports only authenticated encryption. A decryption
with the wrong key is a ``22V01`` error, not incorrect data. The error is the
same if the encrypted data changed.

``ENCRYPT`` and ``DECRYPT`` work with binary strings (see :doc:`binary`). A
``BINARY VARYING`` or ``BLOB`` column can store the encrypted data, which is the
smallest way to keep it. ``ENCRYPT_AES`` and ``DECRYPT_AES`` are for text. Their
encrypted data is base64, which is the usual way to send it as text, such as in
JSON.

The encrypted data has these parts:

1. A nonce of 12 octets.
2. The ciphertext, which has the same length as the value.
3. An authentication tag of 16 octets.

Thus, it is 28 octets longer than the value. Most other libraries use the same
layout. An application can decrypt data that vsql encrypted, and vsql can
decrypt the data of an application.

.. note::

   The nonce of each encryption comes from the cryptographically secure random
   number generator of the operating system. Thus, the same value has different
   encrypted data each time, and vsql does not use a nonce again by mistake.
   For this reason, ``ENCRYPT`` and ``ENCRYPT_AES`` cannot be in a ``CHECK``
   constraint.

   The key is a binary string of exactly the length of the method (16 or 32
   octets). It should be random, such as from ``openssl rand -hex 32``, and
   not a password. vsql does not store or manage keys. Pass the key as a
   parameter, and do not write it in the SQL. Then the key is not in the text of
   a statement, such as in a log.

   vsql encrypts all of a value at once, so it reads a large object into memory.

DECRYPT
^^^^^^^

.. code-block:: sql

   DECRYPT(BINARY VARYING, BINARY VARYING, CHARACTER VARYING) BINARY VARYING(10485760)
   DECRYPT(BINARY LARGE OBJECT, BINARY VARYING, CHARACTER VARYING) BINARY LARGE OBJECT

Decrypts the data of ``ENCRYPT`` with the key in the second argument and the
method in the third argument. They must be the same as for the encryption. The
result is a binary string, also if the original value was a character string.
For ``AES_256_GCM``, ``DECRYPT_AES`` can return the text.

A wrong key or a different method is a ``22V01`` error. The error is the same
for data that changed, or that is too short to have a nonce and a tag. A key
that does not have the length of the method is a ``22023`` error. A method that
does not exist is also a ``22023`` error.

``DECRYPT`` is a vsql extension flagged by ``V409-02`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES DECRYPT(ENCRYPT(X'CAFE', X'000102030405060708090A0B0C0D0E0F', 'AES_128_GCM'),
    X'000102030405060708090A0B0C0D0E0F', 'AES_128_GCM');
  -- COL1: CAFE

  VALUES DECRYPT(ENCRYPT(X'CAFE', X'000102030405060708090A0B0C0D0E0F', 'AES_128_GCM'),
    X'FF0102030405060708090A0B0C0D0E0F', 'AES_128_GCM');
  -- error 22V01: decryption failed: wrong key or corrupt data

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``pgp_sym_decrypt_bytea`` (pgcrypto), which uses its own
    format, or ``decrypt``, which is not authenticated.
  - MySQL: ``AES_DECRYPT``, which is not authenticated, and returns ``NULL``
    for the wrong key.
  - SQL Server: ``DECRYPTBYKEY`` or ``DECRYPTBYPASSPHRASE``.
  - Oracle: ``DBMS_CRYPTO.DECRYPT``.
  - SQLite: none built in.

DECRYPT_AES
^^^^^^^^^^^

.. code-block:: sql

   DECRYPT_AES(CHARACTER VARYING, BINARY VARYING) CHARACTER VARYING
   DECRYPT_AES(CHARACTER LARGE OBJECT, BINARY VARYING) CHARACTER LARGE OBJECT

Decrypts the base64 text of ``ENCRYPT_AES`` with a 32 octet key, and returns
the original text. It is the same as ``DECRYPT(BASE64_TO_BINARY(text), key,
'AES_256_GCM')``, as text.

Text that is not base64 is a ``22018`` error. A value that is not UTF-8
(because a binary string was encrypted) is a ``22021`` error. Otherwise, the
errors are the same as ``DECRYPT``.

``DECRYPT_AES`` is a vsql extension flagged by ``V409-04`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES DECRYPT_AES(ENCRYPT_AES('hello', X'000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F'),
    X'000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F');
  -- COL1: hello

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``pgp_sym_decrypt(dearmor(text), key)`` (pgcrypto).
  - MySQL: ``AES_DECRYPT(FROM_BASE64(text), key)``.
  - SQL Server, Oracle and SQLite: none built in.

ENCRYPT
^^^^^^^

.. code-block:: sql

   ENCRYPT(BINARY VARYING, BINARY VARYING, CHARACTER VARYING) BINARY VARYING(10485760)
   ENCRYPT(CHARACTER VARYING, BINARY VARYING, CHARACTER VARYING) BINARY VARYING(10485760)
   ENCRYPT(BINARY LARGE OBJECT, BINARY VARYING, CHARACTER VARYING) BINARY LARGE OBJECT
   ENCRYPT(CHARACTER LARGE OBJECT, BINARY VARYING, CHARACTER VARYING) BINARY LARGE OBJECT

Encrypts the first argument (a character string is encrypted as its UTF-8
octets) with the key in the second argument and the method in the third
argument (in upper or lower case):

.. list-table::
   :header-rows: 1

   * - Method
     - Key length (octets)

   * - ``AES_128_GCM``
     - 16
   * - ``AES_256_GCM``
     - 32
   * - ``CHACHA20_POLY1305``
     - 32

A key that does not have the length of the method is a ``22023`` error. A method
that does not exist is also a ``22023`` error. A result that is longer than 10485760 octets (the longest
``BINARY VARYING``) is a ``22001`` error.

``ENCRYPT`` is a vsql extension flagged by ``V409-01`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES OCTET_LENGTH(ENCRYPT(X'CAFE', X'000102030405060708090A0B0C0D0E0F', 'AES_128_GCM'));
  -- COL1: 30

  CREATE TABLE secrets (id INT, data VARBINARY(1000));
  INSERT INTO secrets VALUES (1, ENCRYPT('my secret', :key, 'AES_256_GCM'));

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``pgp_sym_encrypt_bytea`` (pgcrypto), which uses its own
    format, or ``encrypt``, which is not authenticated.
  - MySQL: ``AES_ENCRYPT``, which is not authenticated (it uses ECB mode by
    default).
  - SQL Server: ``ENCRYPTBYKEY`` or ``ENCRYPTBYPASSPHRASE``.
  - Oracle: ``DBMS_CRYPTO.ENCRYPT``.
  - SQLite: none built in.

ENCRYPT_AES
^^^^^^^^^^^

.. code-block:: sql

   ENCRYPT_AES(CHARACTER VARYING, BINARY VARYING) CHARACTER VARYING
   ENCRYPT_AES(CHARACTER LARGE OBJECT, BINARY VARYING) CHARACTER LARGE OBJECT

Encrypts text with ``AES_256_GCM`` and a 32 octet key, and returns the
encrypted data as base64. It is the same as ``BINARY_TO_BASE64(ENCRYPT(text,
key, 'AES_256_GCM'))``. ``DECRYPT_AES`` decrypts it.

A key that is not 32 octets is a ``22023`` error. A result that is longer than
10485760 characters (the longest ``CHARACTER VARYING``) is a ``22001`` error.

``ENCRYPT_AES`` is a vsql extension flagged by ``V409-03`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES CHAR_LENGTH(ENCRYPT_AES('hello', X'000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F'));
  -- COL1: 44

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``armor(pgp_sym_encrypt(text, key))`` (pgcrypto).
  - MySQL: ``TO_BASE64(AES_ENCRYPT(text, key))``.
  - SQL Server, Oracle and SQLite: none built in.
