ALTER EXTENSION
===============

.. contents::

Syntax
------

.. code-block:: text

  ALTER EXTENSION <extension name> UPDATE [ TO <version> ]

Upgrade an installed extension (see :doc:`create-extension`) to a version of
its upgrade graph. Without ``TO``, it is the version that the extension
registered (which is usually the newest).

Each step of the path from the installed version to the target version runs its upgrade function, in order. If there is no path, it's an error ``0A000``. If the target version is the installed version, nothing runs, and the result is ``ALTER EXTENSION 0``. Otherwise, the result is ``ALTER EXTENSION 1``.

``ALTER EXTENSION`` is a vsql extension, not standard SQL. It's flagged as
``V022-01`` (see :doc:`sql-flagging`).

Examples
--------

.. code-block:: sql

   ALTER EXTENSION uuid UPDATE;
   ALTER EXTENSION uuid UPDATE TO '2.0.0';
   -- msg: ALTER EXTENSION 0
   -- msg: ALTER EXTENSION 1

See Also
--------

- :doc:`create-extension`
- :doc:`drop-extension`
