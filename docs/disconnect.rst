.. vernacular: checked

DISCONNECT
==========

``DISCONNECT`` closes one or more connections.

.. contents::

Syntax
------

.. code-block:: text

  DISCONNECT <name>
  DISCONNECT DEFAULT
  DISCONNECT CURRENT
  DISCONNECT ALL

.. list-table::
  :header-rows: 1

  * - Form
    - Connection that it closes

  * - ``<name>``
    - The connection with this name, from :doc:`connect`.

  * - ``DEFAULT``
    - The default connection.

  * - ``CURRENT``
    - The current connection.

  * - ``ALL``
    - All of the connections.

If ``DISCONNECT`` closes the current connection, there is no current
connection until the next :doc:`connect` or :doc:`set-connection`.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``08003``
    - The connection does not exist.

  * - ``25001``
    - The connection has an active transaction. Use :doc:`commit` or
      :doc:`rollback` first.

Examples
--------

.. code-block:: text

   vsql> CONNECT TO 'archive.vsql' AS 'archive';
   vsql> DISCONNECT CURRENT;
   vsql> VALUES 1;
   Error 08003: connection does not exist: there is no current SQL-connection

See Also
--------

- :doc:`connect`
- :doc:`set-connection`
