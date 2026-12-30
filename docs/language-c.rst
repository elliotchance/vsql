C/C++
=====

C and C++ programs use libvsql, a shared library that gives the routines of the
SQL/CLI (ISO/IEC 9075-3, the "Call-Level Interface"). It is a C library. Thus,
all languages that can call C functions can also use it.

:doc:`libvsql.h` documents each routine, type and constant. That page comes
from the comments of
`libvsql.h <https://github.com/elliotchance/vsql/blob/main/libvsql/libvsql.h>`_.
It includes threads (see :ref:`libvsql.h:Threads`), transactions (see
:c:func:`SQLEndTran`), :ref:`custom functions <libvsql.h:Custom functions>`
and :ref:`virtual tables <libvsql.h:Virtual tables>`.
:doc:`sql-compliance-9075-3` shows the routines that vsql has at this time.

A C program can also embed its SQL in its source (see :doc:`embedded-sql-c`),
or have its SQL in SQL-client modules (see :doc:`sql-client-modules`).

.. toctree::
   :maxdepth: 1

   libvsql.h.rst
   embedded-sql-c.rst
   sql-client-modules.rst

.. contents::

Download
--------

Download a release (see :doc:`install`). It has these files:

.. list-table::
  :header-rows: 1

  * - File
    - What it is

  * - ``lib/libvsql.dylib``
    - The library on macOS

  * - ``lib/libvsql.so``
    - The library on Linux

  * - ``bin/libvsql.dll``
    - The library on Windows, next to ``vsql.exe``

  * - ``bin/libvsql.dll.a``
    - The import library on Windows, for MinGW

  * - ``include/libvsql.h``
    - The header of the library

  * - ``example.c``
    - An example program (see `Example`_)

``bin/``, ``include/`` and ``lib/`` are the usual layout of an install prefix.
Thus, you can copy the folder into a prefix, such as ``/usr/local``.

Build
-----

To build libvsql from C for a different platform, or without V, use the
amalgamation (see :ref:`install:Amalgamation`) and run ``make libvsql``.

To build libvsql from the repository, run ``make libvsql``. This makes
``bin/libvsql.dylib`` (or ``bin/libvsql.so`` or ``bin/libvsql.dll``). The
header is ``libvsql/libvsql.h``.

Example
-------

``example.c`` does the same as ``examples/simple.v`` (a
:doc:`V <language-v>` program), with the routines of libvsql:

.. literalinclude:: ../libvsql/example.c
   :language: c

From the folder of a release, compile and run it as C with:

.. code-block:: sh

   cc example.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o example
   ./example

Or as C++ with:

.. code-block:: sh

   c++ -x c++ example.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o example
   ./example

The ``-rpath`` is where the program finds the library when it runs. If the
library is in a folder that the system searches, such as ``/usr/local/lib``,
do not use ``-rpath``.

On Windows, compile it with MinGW (``gcc``, or ``g++ -x c++``), without
``-rpath``. MinGW links it with the import library ``libvsql.dll.a`` (next to
``libvsql.dll``). Windows does not have an rpath. Thus, the program finds
``libvsql.dll`` in its folder or on the ``PATH``:

.. code-block:: sh

   gcc example.c -Iinclude -Lbin -lvsql -o bin/example.exe
   bin/example.exe

The release does not have an import library (``libvsql.lib``) for MSVC.

On all platforms, it shows:

.. code-block:: text

   1.23
   4.56


Simpler Routines
----------------

The example above uses only the routines of the SQL/CLI. The most common of them
also have a simpler version that starts with ``VSQL``. It allocates the handles
and selects defaults, such as autocommit:

.. code-block:: c

   SQLHDBC dbc;
   SQLINTEGER count;
   const char *params[] = {"1.23"};

   VSQLConnect(&dbc, "test.vsql");
   VSQLExecDirect(dbc, "CREATE TABLE foo (x DOUBLE PRECISION)", NULL);
   VSQLExecute(dbc, "INSERT INTO foo (x) VALUES (?)", 1, params, NULL);
   VSQLGetData(dbc, "SELECT COUNT(*) FROM foo", SQL_INTEGER, &count, 0, NULL);
   VSQLDisconnect(dbc);

You can use the two types of routine together, because they have the same
handles. See :ref:`libvsql.h:SQL and VSQL routines`.

Extensions
----------

An extension adds SQL functions and virtual tables of a program to its
connections. They are C functions (or any language that calls C). They use the
same routines as the rest of the program (see
:ref:`libvsql.h:Custom functions` and :ref:`libvsql.h:Virtual tables`).

:ref:`libvsql.h:Extensions` has more detail about how to use extensions: a full
example, how to build an extension into vsql, and a description of each macro.

An extension is compiled into the program, into the library that the program
uses, or into the ``vsql`` command. Thus, it is loaded when the program starts.
There is nothing to install in the database. Each connection that enables the
extension gets its objects, and they stay until the connection closes.

``libvsql/greeting.c`` is a small extension, with a function ``hello()`` and a
virtual table ``produce``:

.. literalinclude:: ../libvsql/greeting.c
   :language: c

``VSQLInteger(42)`` is an SQL value, and ``VSQL_ROW`` makes a row of SQL values.
There is a function that makes a value for each SQL type (see
:ref:`libvsql.h:SQL values`).

``VSQL_EXTENSION(greeting)`` sets the options of the extension with
``VSQL_EXTENSION_SET``. It runs one time, when the program loads the extension
(see :ref:`libvsql.h:Extensions`). Each option has a default:

.. list-table::
  :header-rows: 1

  * - Option
    - Default
    - Value

  * - ``VSQLExtensionVersion``
    - ``"0.0.0"``
    - The version. It is only information.

  * - ``VSQLExtensionDescription``
    - ``""``
    - What the extension does. It is only information.

  * - ``VSQLExtensionEnabledOnConnection``
    - ``0``
    - ``1`` enables the extension on each connection when it starts. With ``0``,
      a connection enables it with ``SET EXTENSIONS ENABLE`` (see
      :doc:`set-extensions`).

``VSQL_EXTENSION_GET`` puts the value of an option into a variable.

``VSQL_EXTENSION_ENABLE(greeting)`` runs on each connection that enables the
extension, with the connection handle. It registers the objects with
``VSQLCreateFunction`` and ``VSQLCreateVirtualTable``.

The connection handle is an SQL-connection. Thus, ``VSQL_EXTENSION_ENABLE`` can
also use the other routines of the SQL/CLI on it, such as ``SQLExecDirect`` to
run a statement. If a transaction is not active, vsql ends the transaction of
these statements when ``VSQL_EXTENSION_ENABLE`` returns. It commits for 0, and
rolls back for a different value.

If the extension needs memory for each connection, ``VSQL_EXTENSION_ENABLE``
allocates it and puts the pointer into ``*State``. Then the extension also has a
``VSQL_EXTENSION_DISABLE``, which frees ``State`` when the connection closes (see
:ref:`libvsql.h:Keep state for a connection`).

:doc:`show-extensions` shows the extensions of a connection, and if each one is
enabled.

The amalgamation (``vsql-VERSION-amalgamation.zip`` of the release) has
``greeting.c``. Its Makefile compiles the extensions in ``EXTENSIONS`` into the
``vsql`` command or into libvsql:

.. code-block:: sh

   make vsql EXTENSIONS=greeting.c
   echo "SET EXTENSIONS ENABLE 'greeting'; VALUES hello();" | bin/vsql cli :memory:

   make libvsql EXTENSIONS=greeting.c

Each program that uses that libvsql then has the extension.
``EXTENSIONS`` is a list of files separated by spaces, such as
``EXTENSIONS="greeting.c geo.c"``. An extension can have more than one file, and
one of its files has its ``VSQL_EXTENSION`` and ``VSQL_EXTENSION_ENABLE``. A
build with different ``EXTENSIONS`` needs ``make clean`` first.

You can also compile the extension into your program, and link it with libvsql
like any other program of this page:

.. code-block:: sh

   cc main.c greeting.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o main

On Windows, compile it with MinGW (``gcc``), which links against
``libvsql.dll.a``, and leave out the ``-rpath``:

.. code-block:: sh

   gcc main.c greeting.c -Iinclude -Lbin -lvsql -o bin/main.exe

These extensions are static: they are part of the program. The same
``greeting.c`` can also be a dynamic extension, which is a shared library that
the program loads on a connection while it runs. The Makefile of the
amalgamation builds it (``bin/greeting.so``, ``.dylib`` or ``.dll``), and the
``-extension`` option of ``vsql cli`` and ``vsql server`` loads it on each
connection:

.. code-block:: sh

   make vsql
   make extension EXTENSIONS=greeting.c
   echo "VALUES hello();" | bin/vsql cli -extension bin/greeting.so :memory:

A C program loads it on an established connection with ``VSQLLoadExtension``
(see :ref:`libvsql.h:Extensions`). The connection then has the extension
enabled, and other connections do not:

.. code-block:: c

   VSQLLoadExtension(dbc, "bin/greeting.so");

The shared library does not contain vsql. It gets the routines of ``libvsql.h``
from the program that loads it. On Windows it links against ``libvsql.dll``, so
only a program that uses ``libvsql.dll`` can load it, and not the ``vsql``
command. The ``LINKAGE`` column of :doc:`show-extensions` is ``DYNAMIC`` for
these extensions.

There is no unload or cleanup, because the functions live until the connection
closes, and the code is part of the program. The library or binary that has the
extension is the one that decides what it can do, so there are no privileges on
it.

Testing
-------

``libvsql.h`` also has macros that execute SQL and compare the result. They work
with any test suite, or without one. Thus, you can use them to test your program
or extension. For example, these are tests of ``libvsql/greeting.c``:

.. literalinclude:: ../libvsql/greeting_test.c
   :language: c
   :start-at: UTEST_F(db, greeting_not_enabled)
   :end-before: UTEST_F(db, greeting_show_extensions)

These tests use `utest.h <https://github.com/sheredom/utest.h>`_, and
``utest_fixture->stmt`` is a statement of a connection to ``:memory:``. See
:ref:`libvsql.h:Testing` for a test without a test suite, all of the macros, and
how to use a different test suite.
