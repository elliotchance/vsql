.. vernacular: checked

SHOW EXTENSIONS
===============

.. code-block:: text

  SHOW EXTENSIONS

``SHOW EXTENSIONS`` gives the extensions of the connection. An extension is code
of the program that adds functions and virtual tables to a connection (see
:ref:`language-c:Extensions`).
``SHOW EXTENSIONS`` is a query of ``VSQL.EXTENSIONS``:

.. code-block:: sql

   SELECT name, version, description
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

The version and the description are only information: vsql does not use them.

A connection of the ``vsql`` command that has the extension
``libvsql/greeting.c`` compiled into it:

.. code-block:: sql

   SHOW EXTENSIONS;
   -- NAME: greeting VERSION: 1.0.0 DESCRIPTION: Adds hello() and the table produce

A program that uses the V API can add an extension to a connection with
``add_extension``. This only adds the information of the extension:

.. code-block:: v

   conn.add_extension(vsql.ExtensionInfo{
       name:        'audit'
       version:     '2.1.0'
       description: 'Records each change'
   })
