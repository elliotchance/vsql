CREATE CHARACTER SET
====================

``CREATE CHARACTER SET`` creates a character set that is a copy of a different
character set, with a new name.

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ TEMPORARY ] CHARACTER SET <character_set_name> [ AS ] GET <character_set_name>

A character set is a set of characters (its repertoire) and their encoding
(its form of use). The predefined character sets are in the
``INFORMATION_SCHEMA``:

.. list-table::
  :header-rows: 1

  * - Character set
    - Characters and encoding

  * - ``UTF8``
    - The default character set. It has all of the Unicode characters (the
      ``UCS`` repertoire), with the UTF-8 encoding.

  * - ``SQL_TEXT`` and ``SQL_IDENTIFIER``
    - The same as ``UTF8``. The SQL standard has them for the characters of SQL
      text and of identifiers.

  * - ``SQL_CHARACTER``
    - Only the characters of the SQL language. A copy of it is not supported
      (``0A000``).

Thus, each character set that you create has the same characters and encoding
as ``UTF8``. You can compare and join values of different character sets. You
can use a character set in a data type (see :doc:`text`), in a ``CAST`` and in
a literal (such as ``_PUBLIC.LATIN'abc'``). The ``CHARACTER_SETS`` view shows
the character sets (see :doc:`information-schema`).

A character set name is a letter followed by letters, digits and underscores.
It is not case sensitive. It cannot be a delimited identifier (such as
``"LATIN"``), but its schema can.

If the name of the new character set has no schema, the character set is in
the current schema. But the name after ``GET`` (and in all other places that
use a character set) is in the ``INFORMATION_SCHEMA`` if it has no schema.
Thus, you must use a character set that you created with its schema, such as
``PUBLIC.LATIN``. A name that is not a character set causes ``2C000``.

A copy of a copy is a copy of the predefined character set. Thus, it does not
depend on the character set that it copied.

A ``CREATE CHARACTER SET`` can also be an element of a ``CREATE SCHEMA`` (see
:doc:`create-schema`).

The ``COLLATE`` clause of the SQL standard is not supported.

Temporary Character Sets
------------------------

``CREATE TEMPORARY CHARACTER SET`` creates a character set that only this
connection can use. vsql drops the character set when the connection closes, and
does not write it to a file.

.. code-block:: sql

  CREATE TEMPORARY CHARACTER SET latin GET utf8;
  VALUES CAST('abc' AS VARCHAR(10) CHARACTER SET public.latin);
  -- msg: CREATE CHARACTER SET 1
  -- COL1: abc

- The character set is in a schema, the same as a different character set. Thus, a
  statement that uses it must have the name of the schema. The schema cannot have a
  permanent character set with the same name (``42710``). No connection can create
  one while the temporary character set exists (see
  :ref:`catalogs-and-schemas:Temporary Objects`).
- A query and the definition of a temporary object can use the character set. The
  definition of a permanent object cannot (``2C000``).
- A ``DROP CHARACTER SET`` of a permanent character set does not look for temporary
  objects.

``CREATE TEMPORARY CHARACTER SET`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V126-01`` (see :doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``0A000``
    - The character set is a copy of ``SQL_CHARACTER``.

  * - ``2C000``
    - The name after ``GET`` is not a character set.

  * - ``42601``
    - The name is a delimited identifier.

  * - ``42710``
    - A character set with the same name is in the schema.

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
