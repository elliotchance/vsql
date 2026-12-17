SET NAMES
=========

.. contents::

Syntax
------

.. code-block:: text

  SET NAMES <expr>

``SET NAMES`` sets the default character set of the connection. It can name any
of the character sets (``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` and
``SQL_IDENTIFIER``, see :doc:`text`), but it doesn't change anything yet: a
literal without an introducer is still ``UTF8``.

The value is a character string (otherwise it's ``42804``) that contains the name
as an identifier, without the spaces around it, so ``'utf8'`` and ``'"UTF8"'`` are
also ``UTF8``. The name can have its schema, such as
``'information_schema.sql_text'``. Anything else, such as ``'LATIN1'`` or
``'UTF-8'``, is ``2C000``.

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

- :doc:`text`
