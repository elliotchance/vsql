SET NAMES
=========

.. contents::

Syntax
------

.. code-block:: text

  SET NAMES <expr>

``SET NAMES`` sets the default character set of the connection. It can name any
of the character sets (``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` and
``SQL_IDENTIFIER``, see :doc:`text`), or one that ``CREATE CHARACTER SET``
created (see :doc:`create-character-set`). It's the character set of each
character string literal without an introducer (such as ``'abc'``, but not
``_UTF8'abc'`` or ``N'abc'``) in the statements after it. All of them use
UTF-8, so it only changes something for ``SQL_CHARACTER``: then such a literal
with any other character than the characters of ``SQL_CHARACTER`` is a
``22021`` error. A character set can't be dropped while it's the character set
of ``SET NAMES``.

The value is a character string (otherwise it's ``42804``) that contains the name
as an identifier, without the spaces around it, so ``'utf8'`` and ``'"UTF8"'`` are
also ``UTF8``. The name can have its schema, such as
``'information_schema.sql_text'``. A name without a schema is in the
``INFORMATION_SCHEMA``, so a character set that was created needs its schema,
such as ``'public.latin'``. Anything else, such as ``'LATIN1'`` or ``'UTF-8'``,
is ``2C000``.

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
