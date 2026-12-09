CREATE EXTENSION
================

.. contents::

Syntax
------

.. code-block:: text

  CREATE EXTENSION [ IF NOT EXISTS ] <extension name>
    [ WITH ] [ SCHEMA <schema name> ] [ VERSION <version> ]

An extension is a bundle of SQL objects and functions that a V program
registers on a connection (see :ref:`language-v:Extensions`, and
:doc:`alter-extension` and :doc:`drop-extension`). ``CREATE EXTENSION``
installs one in the database: it runs the install function of the extension and
keeps it in the file, so every connection sees it.

The extension must be registered on the connection (otherwise it's an error
``42704``, no such extension). A registered extension has one version, so
``VERSION`` must be it (or it can be left out), otherwise it's an error
``0A000``. An extension that another installed extension requires must be
installed first (``42704``).

``SCHEMA`` is the schema that the objects of the extension are in. It must
exist (``3F000``), and it cannot be ``INFORMATION_SCHEMA`` or ``VSQL``
(``42501``). Without it, it is the current schema. The schema is part of the
definition of the extension, and it is the ``extnamespace`` of
``pg_extension`` (see :doc:`server`).

The name is a regular identifier, which is uppercase like every other name in
the catalog (``uuid`` is ``UUID``). ``VSQL.EXTENSIONS`` has the installed
version of each extension (see :doc:`vsql-schema`).

IF NOT EXISTS
-------------

With ``IF NOT EXISTS``, an extension that is installed already isn't an error.
Nothing changes, and the result is ``CREATE EXTENSION 0``. Otherwise, the
result is ``CREATE EXTENSION 1``.

The native functions of an extension are not in the file, like the library of
a PostgreSQL extension is not: the program registers them each time it opens
the database (see :ref:`language-v:Extensions`).

``CREATE EXTENSION`` is a vsql extension, not standard SQL. It's flagged as
``V020-01``, and ``IF NOT EXISTS`` as ``V020-02`` (see :doc:`sql-flagging`).

Examples
--------

.. code-block:: sql

   CREATE EXTENSION uuid;
   CREATE EXTENSION IF NOT EXISTS uuid;
   SELECT name, version, installed_version FROM vsql.extensions;
   -- msg: CREATE EXTENSION 1
   -- msg: CREATE EXTENSION 0
   -- NAME: UUID VERSION: 1.0.0 INSTALLED_VERSION: 1.0.0

See Also
--------

- :doc:`alter-extension`
- :doc:`drop-extension`
