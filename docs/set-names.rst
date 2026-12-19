.. vernacular: checked

SET NAMES
=========

``SET NAMES`` sets the default character set of the connection.

.. contents::

Syntax
------

.. code-block:: text

  SET NAMES <expr>

The character set can be ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` or
``SQL_IDENTIFIER`` (see :doc:`text`), or a character set from
:doc:`create-character-set`.

The default character set is the character set of each character string
literal without an introducer in the statements after ``SET NAMES``. An example
is ``'abc'``, but not ``_UTF8'abc'`` or ``N'abc'``. All of the character sets
use UTF-8. Thus, ``SET NAMES`` has an effect only with ``SQL_CHARACTER``. Then
such a literal can have only the characters of ``SQL_CHARACTER``.

You cannot drop a character set while it is the character set of
``SET NAMES``.

The value is a character string with the name as an identifier. vsql ignores
the spaces around it. Thus, ``'utf8'`` and ``'"UTF8"'`` are also ``UTF8``. The
name can have its schema, such as ``'information_schema.sql_text'``. A name
without a schema is in ``INFORMATION_SCHEMA``. Thus, a character set that you
created must have its schema, such as ``'public.latin'``.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``22021``
    - With ``SQL_CHARACTER``, a literal has a character that is not in
      ``SQL_CHARACTER``.

  * - ``2C000``
    - The value is not the name of a character set (such as ``'LATIN1'`` or
      ``'UTF-8'``).

  * - ``42804``
    - The value is not a character string.

Examples
--------

.. code-block:: sql

  SET NAMES 'UTF8';
  -- msg: SET NAMES

  SET NAMES 'sql_text';
  -- msg: SET NAMES

  SET NAMES 'LATIN1';
  -- error 2C000: invalid character set name: LATIN1

See Also
--------

- :doc:`create-character-set`
- :doc:`text`
