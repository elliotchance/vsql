vsql server
===========

``server`` will start the PostgreSQL-compatible server for a database file. You
may connect to it with one of the :doc:`supported PostgreSQL clients
<postgresql-clients>`. See :doc:`server`.

.. code-block:: text

   $ vsql server mydb.vsql
   ready on 127.0.0.1:3210

Options are:

- ``-fs-read-only``, ``-fs-write-only`` and ``-fs-read-write``: A file or
  directory that the file functions (such as ``READ_FILE``) can read, change,
  or read and change, for each client, as ``path`` or ``path:name``. Each can be given more than once. See :doc:`functions-file`.
- ``-host``: Address to listen on (default 127.0.0.1). Use ``0.0.0.0`` or
  ``::`` to accept clients from other machines.
- ``-port`` or ``-p``: Port number (default 3210).
- ``-verbose`` or ``-v``: Verbose (show all messages in and out of the server).
