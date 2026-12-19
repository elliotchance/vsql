DROP CHARACTER SET
==================

.. contents::

Syntax
------

.. code-block:: text

  DROP CHARACTER SET <character_set_name>

Delete a character set that ``CREATE CHARACTER SET`` created (see
:doc:`create-character-set`). The name is in the current schema if it doesn't
have a schema. The predefined character sets in the ``INFORMATION_SCHEMA`` can't
be dropped.

The character set can't be dropped (the error is ``2BP01``) while a column, a
``CHECK`` constraint, a ``DEFAULT``, a view or a translation (see
:doc:`create-translation`) uses it. It also can't be dropped
(the error is ``2C000``) while it's the character set of ``SET NAMES`` (see
:doc:`set-names`).

``DROP SCHEMA ... CASCADE`` drops the character sets of the schema in the same
way (see :doc:`drop-schema`).

Examples
--------

.. code-block:: sql

  CREATE CHARACTER SET latin GET utf8;
  DROP CHARACTER SET latin;
  -- msg: CREATE CHARACTER SET 1
  -- msg: DROP CHARACTER SET 1

  CREATE CHARACTER SET latin GET utf8;
  CREATE TABLE t (a VARCHAR(3) CHARACTER SET public.latin);
  DROP CHARACTER SET latin;
  -- msg: CREATE CHARACTER SET 1
  -- msg: CREATE TABLE 1
  -- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: table ":memory:".PUBLIC.T

See Also
--------

- :doc:`create-character-set`
