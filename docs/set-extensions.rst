.. vernacular: checked

SET EXTENSIONS
==============

.. contents::

Syntax
------

.. code-block:: text

  SET EXTENSIONS ENABLE <name>

``SET EXTENSIONS ENABLE`` enables an extension on the connection. The connection
then has the functions and virtual tables of the extension (see
:ref:`language-c:Extensions`). :doc:`show-extensions` shows the extensions that
you can enable.

``<name>`` is a character string, and it can be a parameter. It is the name of
one extension, with the same uppercase and lowercase letters. If the extension
is enabled already, the statement does nothing.

The extension stays enabled until the connection closes, and other connections
do not change. You cannot disable an extension. Open a new connection to have a
connection without it.

An extension can also be enabled on each connection when the connection starts.
The code of the extension sets this (see :ref:`language-c:Extensions`).

An extension can also run statements, such as ``CREATE TEMPORARY FUNCTION``. If
a transaction is not active, the extension has its own transaction. vsql commits
it when the extension is enabled, or rolls it back if the extension fails. If a
transaction is active, the statements are a part of it.

``SET EXTENSIONS`` does not start a transaction, and you can use it in a
transaction. ``ROLLBACK`` does not disable the extension, but it removes what
the statements of the extension created. Thus, enable an extension before the
transaction starts.

If the extension fails, it is not enabled. The connection stays open, but it
does not have the functions and virtual tables that the extension registered.
In a transaction that was already active, vsql does not remove other changes,
such as a table that the extension made with ``CREATE TABLE``.

The errors are:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``22023``
    - The connection does not have an extension with that name.

  * - ``22004``
    - ``NULL``.

  * - ``38000``
    - The extension failed.

  * - ``0A000``
    - ``SET EXTENSIONS DISABLE``.

``SET EXTENSIONS`` is a vsql extension, with the flag ``V022-01`` (see
:doc:`sql-flagging-v0xx`).

Examples
--------

A connection of the ``vsql`` command that has the extension
``libvsql/greeting.c`` compiled into it:

.. code-block:: sql

  VALUES hello();
  -- error 42883: function does not exist: HELLO()

  SET EXTENSIONS ENABLE 'greeting';
  -- msg: SET EXTENSIONS 1

  VALUES hello();
  -- COL1: hello

See Also
--------

- :doc:`show-extensions`
- :ref:`language-c:Extensions`
