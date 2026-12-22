.. vernacular: checked

SHOW EXTENSIONS
===============

.. code-block:: text

  SHOW EXTENSIONS

``SHOW EXTENSIONS`` gives the extensions that are active on the connection. An
extension is code of the program that vsql runs on each connection, such as to
add functions and virtual tables (see :ref:`language-c:Extensions`).
``SHOW EXTENSIONS`` is a query of ``VSQL.EXTENSIONS``:

.. code-block:: sql

   SELECT name, version, description, is_enabled
   FROM vsql.extensions
   ORDER BY name

It cannot have ``IN`` or ``LIKE``. Its flag is ``V021-01``.

.. list-table::
  :header-rows: 1

  * - Column
    - Value

  * - ``NAME``
    - The name of the extension.

  * - ``VERSION``
    - The version of the extension, which is a semantic version. It is
      ``0.0.0`` if the extension does not give a version.

  * - ``DESCRIPTION``
    - The description of the extension. It is empty if the extension does not
      give a description.

  * - ``IS_ENABLED``
    - ``YES``. An extension of a connection is always enabled.

  * - ``LINKAGE``
    - ``STATIC`` if the extension is part of the program. ``DYNAMIC`` if the
      program loaded the extension while it ran, such as with the
      ``-extension`` option of the ``vsql`` command.

The version and the description are only information: vsql does not use them.

A connection of the ``vsql`` command that has the extension
``libvsql/greeting.c`` compiled into it:

.. code-block:: sql

   SHOW EXTENSIONS;
   -- NAME: greeting VERSION: 1.0.0 DESCRIPTION: Adds hello() and the table produce IS_ENABLED: YES LINKAGE: STATIC

A program that uses the V API can add an extension to a connection with
``add_extension``. This is also only information:

.. code-block:: v

   conn.add_extension(vsql.ExtensionInfo{
       name:        'audit'
       version:     '2.1.0'
       description: 'Records each change'
   })

``is_dynamic: true`` makes its ``LINKAGE`` ``DYNAMIC``.
