vsql app
========

``app`` starts a web server to browse and query database files in a browser.
Open the address it prints in a browser. See :doc:`app` for what it can do.

With no file, ``app.vsql`` in the current directory is used (it's created if it
doesn't exist). More than one file can be given, the other files are attached
as catalogs. An in-memory database (``:memory:``) can't be used, since each
request opens the files again.

.. code-block:: text

   $ vsql app mydb.vsql
   ready on http://127.0.0.1:3211

   $ vsql app    # uses app.vsql
   ready on http://127.0.0.1:3211

Options are:

- ``-fs-read-only``, ``-fs-write-only`` and ``-fs-read-write``: A file or
  directory that the file functions (such as ``READ_FILE``) can read, change,
  or read and change, as ``path`` or ``path:name``. Each can be given more than once. See :doc:`functions-file`.
- ``-host``: Address to listen on (default 127.0.0.1). Use ``0.0.0.0`` or
  ``::`` to accept connections from other machines.
- ``-isolation``: The isolation level of a transaction that doesn't have one
  (see :doc:`transactions`): ``read-uncommitted``, ``read-committed``,
  ``repeatable-read`` or ``serializable``. The default is ``read-committed``, so
  that the app can still be used while a file is being imported, which is in
  one transaction. Imports are run at the same level.
- ``-port`` or ``-p``: Port number (default 3211).
