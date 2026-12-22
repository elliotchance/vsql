.. vernacular: checked

vsql app
========

``app`` starts a web server, where you can look at and query database files in
a browser. Open the address that it prints in a browser. For what the app can
do, see :doc:`app`.

If you do not give a file, ``app`` uses ``app.vsql`` in the current directory.
If that file does not exist, ``app`` creates it. You can give more than one
file. ``app`` attaches the other files as catalogs. You cannot use an in-memory
database (``:memory:``), because each request opens the files again.

.. code-block:: text

   $ vsql app mydb.vsql
   vsql v1.10.0 2026-12-19
   ready on http://127.0.0.1:3211

   $ vsql app    # uses app.vsql
   vsql v1.10.0 2026-12-19
   ready on http://127.0.0.1:3211

The options are:

.. list-table::
  :header-rows: 1

  * - Option
    - Value
    - Default

  * - ``-fs-read-only``, ``-fs-write-only`` and ``-fs-read-write``
    - A file or directory that the file functions (such as ``READ_FILE``) can
      read, change, or read and change. Give it as ``path`` or ``path:name``.
      You can give each option more than one time. See :doc:`functions-file`.
    - None

  * - ``-host``
    - The address to listen on. To accept connections from other machines, use
      ``0.0.0.0`` or ``::``.
    - ``127.0.0.1``

  * - ``-isolation``
    - The isolation level of a transaction that does not set one (see
      :doc:`transactions`): ``read-uncommitted``, ``read-committed``,
      ``repeatable-read`` or ``serializable``. Imports also use this level.
    - ``read-committed``

  * - ``-port`` or ``-p``
    - The port number.
    - ``3211``

The default isolation level is ``read-committed``, because an import of a file
is one transaction. At this level, you can use the app while an import runs.
