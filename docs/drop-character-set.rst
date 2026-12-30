DROP CHARACTER SET
==================

``DROP CHARACTER SET`` deletes a character set that ``CREATE CHARACTER SET``
created (see :doc:`create-character-set`).

.. contents::

Syntax
------

.. code-block:: text

  DROP CHARACTER SET <character_set_name>

If the name has no schema, the character set is in the current schema. You
cannot drop the predefined character sets in the ``INFORMATION_SCHEMA``.

You cannot drop the character set while one of these objects uses it:

- A column, a ``CHECK`` constraint, a ``DEFAULT`` or a view (``2BP01``).
- An SQL function (see :doc:`create-function`) or a procedure (see
  :doc:`create-procedure`) (``2BP01``).
- A translation (see :doc:`create-translation`) (``2BP01``).
- ``SET NAMES`` (see :doc:`set-names`) (``2C000``).

``DROP SCHEMA ... CASCADE`` drops the character sets of the schema in the same
way (see :doc:`drop-schema`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - A different object uses the character set.

  * - ``2C000``
    - The character set does not exist, or it is the character set of
      ``SET NAMES``.

  * - ``42501``
    - The character set is in the ``INFORMATION_SCHEMA``.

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
