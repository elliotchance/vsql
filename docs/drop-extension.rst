DROP EXTENSION
==============

.. contents::

Syntax
------

.. code-block:: text

  DROP EXTENSION [ IF EXISTS ] <extension name> [ CASCADE | RESTRICT ]

Remove an installed extension (see :doc:`create-extension`) from the database.
The objects that its install function made stay, because vsql does not record which objects an extension made (unlike a PostgreSQL extension, which has its members in ``pg_depend``). Drop them with their own statements.

Without a behavior, it is ``RESTRICT``. An installed extension that requires this one is a dependent object: ``RESTRICT`` is an error ``2BP01``, and ``CASCADE`` drops the dependent extensions first (and their own dependents). The result is ``DROP EXTENSION <n>``, where n is the number of extensions that it dropped.

With ``IF EXISTS``, an extension that is not installed isn't an error. Nothing changes, and the result is ``DROP EXTENSION 0``.

``DROP EXTENSION`` is a vsql extension, not standard SQL. It's flagged as
``V021-01``, without a behavior as ``V021-03``, and ``IF EXISTS`` as
``V021-02`` (see :doc:`sql-flagging`). ``CASCADE`` is flagged as ``F032``, like
the other ``DROP`` statements.

Examples
--------

.. code-block:: sql

   DROP EXTENSION uuid;
   DROP EXTENSION IF EXISTS uuid;
   -- msg: DROP EXTENSION 1
   -- msg: DROP EXTENSION 0

See Also
--------

- :doc:`alter-extension`
- :doc:`create-extension`
