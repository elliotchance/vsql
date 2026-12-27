.. vernacular: checked

SHOW EXTENSIONS
===============

.. code-block:: text

  SHOW EXTENSIONS

``SHOW EXTENSIONS`` gives the extensions of the connection, also those that are
not enabled. An extension is code of the program that adds functions and virtual
tables to a connection (see :ref:`language-c:Extensions`). :doc:`set-extensions`
enables an extension.
``SHOW EXTENSIONS`` is a query of ``VSQL.EXTENSIONS``:

.. code-block:: sql

   SELECT name, version, description, is_enabled, is_enabled_on_connection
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
    - ``YES`` if the extension is enabled on this connection now. Else, ``NO``,
      and the connection does not have its functions and virtual tables.

  * - ``IS_ENABLED_ON_CONNECTION``
    - ``YES`` if the extension is enabled on each connection when the connection
      starts. Else, ``NO``, which is the default of an extension.

  * - ``LINKAGE``
    - ``STATIC`` if the extension is part of the program. ``DYNAMIC`` if the
      program loaded the extension while it ran, such as with the
      ``-extension`` option of the ``vsql`` command. This also enables it.

The version and the description are only information: vsql does not use them.

A connection of the ``vsql`` command that has the extension
``libvsql/greeting.c`` compiled into it, after it enables the extension (see
:doc:`set-extensions`):

.. code-block:: sql

   SET EXTENSIONS ENABLE 'greeting';
   SHOW EXTENSIONS;
   -- NAME: greeting VERSION: 1.0.0 DESCRIPTION: Adds hello() and the table produce IS_ENABLED: YES IS_ENABLED_ON_CONNECTION: NO LINKAGE: STATIC

A program that uses the V API can add an extension to a connection with
``add_extension``. The program can also give the function ``enable``, which
``SET EXTENSIONS`` calls to enable the extension. Without it, the extension is
only information:

.. code-block:: v

   conn.add_extension(vsql.ExtensionInfo{
       name:        'audit'
       version:     '2.1.0'
       description: 'Records each change'
       is_enabled:  true
   })

``is_dynamic: true`` makes its ``LINKAGE`` ``DYNAMIC``.
