.. vernacular: checked

vsql server
===========

``server`` starts the PostgreSQL-compatible server for a database file. You
can connect to it with one of the :doc:`supported PostgreSQL clients
<postgresql-clients>`. See :doc:`server`.

.. code-block:: text

   $ vsql server mydb.vsql
   vsql v1.10.0 2026-12-19
   ready on 127.0.0.1:3210

The options are:

.. list-table::
  :header-rows: 1

  * - Option
    - Value
    - Default

  * - ``-extension``
    - A shared library with dynamic extensions to load on the connection of each client. You
      can give it more than one time, and they load in that order. See
      :ref:`language-c:Extensions`.
    - None

  * - ``-fs-read-only``, ``-fs-write-only`` and ``-fs-read-write``
    - A file or directory that the file functions (such as ``READ_FILE``) can
      read, change, or read and change, for each client. Give it as ``path`` or
      ``path:name``. You can give each option more than one time. See
      :doc:`functions-file`.
    - None

  * - ``-host``
    - The address to listen on. To accept clients from other machines, use
      ``0.0.0.0`` or ``::``.
    - ``127.0.0.1``

  * - ``-port`` or ``-p``
    - The port number.
    - ``3210``

  * - ``-verbose`` or ``-v``
    - Shows all of the messages that go in and out of the server.
    - Off
