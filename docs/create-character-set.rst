CREATE CHARACTER SET
====================

.. contents::

Syntax
------

.. code-block:: text

  CREATE CHARACTER SET <character_set_name> [ AS ] GET <character_set_name>

A character set is a set of characters (its repertoire) and how they are
encoded (its form of use). ``CREATE CHARACTER SET`` creates a new character
set that is a copy of another one, with a new name. The predefined character
sets are in the ``INFORMATION_SCHEMA``:

- ``UTF8`` is the default character set. It has every Unicode character (the
  ``UCS`` repertoire), encoded as UTF-8.
- ``SQL_TEXT`` and ``SQL_IDENTIFIER`` are the same as ``UTF8``. The SQL standard
  requires them, for the characters of SQL text and of identifiers.
- ``SQL_CHARACTER`` has only the characters of the SQL language. A copy of it
  isn't supported (``0A000``).

Thus, every character set that was created has the same characters and
encoding as ``UTF8``, and values of different character sets can be compared
and combined. A character set can be
used in a data type (see :doc:`text`), in a ``CAST`` and in a literal (such as
``_PUBLIC.LATIN'abc'``), and it's listed in the ``CHARACTER_SETS`` view (see
:doc:`information-schema`).

A character set name is a letter followed by letters, digits and underscores,
which isn't case sensitive. It can't be a delimited identifier (such as
``"LATIN"``), but its schema can.

The new character set is in the current schema if its name doesn't have a
schema. However, the name after ``GET`` (and in any other place that a
character set is used) is in the ``INFORMATION_SCHEMA`` if it doesn't have a
schema. So a character set that was created must be used with its schema, such
as ``PUBLIC.LATIN``. A name that isn't a character set is ``2C000``.

A copy of a copy is a copy of the predefined character set, so it doesn't
depend on the character set that it was copied from.

A ``CREATE CHARACTER SET`` can also be an element of a ``CREATE SCHEMA`` (see
:doc:`create-schema`).

The ``COLLATE`` clause of the SQL standard isn't supported, because vsql has
only one collation.

Examples
--------

.. code-block:: sql

  CREATE CHARACTER SET latin GET utf8;
  CREATE TABLE t (a VARCHAR(10) CHARACTER SET public.latin);
  INSERT INTO t VALUES (_public.latin'hello');
  SELECT a, CAST(a AS VARCHAR(20) CHARACTER SET sql_text) FROM t;
  -- msg: CREATE CHARACTER SET 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- A: hello COL2: hello

  CREATE CHARACTER SET latin GET utf8;
  CREATE CHARACTER SET latin GET utf8;
  -- msg: CREATE CHARACTER SET 1
  -- error 42710: duplicate character set: ":memory:".PUBLIC.LATIN

See Also
--------

- :doc:`drop-character-set`
- :doc:`set-names`
- :doc:`text`
