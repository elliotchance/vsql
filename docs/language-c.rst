.. vernacular: checked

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


Extensions
----------

An extension adds SQL functions and virtual tables of a program to its
connections. They are C functions (or any language that calls C). They use the
same routines as the rest of the program (see
:ref:`libvsql.h:Custom functions` and :ref:`libvsql.h:Virtual tables`).

An extension is compiled into the program, into the library that the program
uses, or into the ``vsql`` command. A program can also load one from a shared
library with ``VSQLLoadExtension`` (see :ref:`libvsql.h:Extensions`). There is
nothing to install in the database and nothing to call for a compiled-in
extension. Each connection gets the objects of the extension, and they stay
until the connection closes.

``libvsql/greeting.c`` is a small extension, with a function ``hello()`` and a
virtual table ``produce``:

.. literalinclude:: ../libvsql/greeting.c
   :language: c

``VSQL_EXTENSION(greeting)`` declares the entry point of the extension,
``greeting_extension_init``. It also registers the entry point when the
program loads the extension (see :ref:`libvsql.h:Extensions`). When a
connection is established, vsql calls the entry point with the connection
handle. The entry point registers the objects with ``VSQL_CREATE_FUNCTION``
and ``VSQL_CREATE_VIRTUAL_TABLE``. The program does not call anything.

The connection handle is an SQL-connection. Thus, the entry point can also use
the other routines of the SQL/CLI on it, such as ``SQLExecDirect`` to run a
statement.

The amalgamation (``vsql-VERSION-amalgamation.zip`` of the release) has
``greeting.c``. Its Makefile compiles the extensions in ``EXTENSIONS`` into the
``vsql`` command or into libvsql:

.. code-block:: sh

   make vsql EXTENSIONS=greeting.c
   echo "VALUES hello();" | bin/vsql cli :memory:

   make libvsql EXTENSIONS=greeting.c

Each program that uses that libvsql then has the extension on each connection.
``EXTENSIONS`` is a list of files separated by spaces, such as
``EXTENSIONS="greeting.c geo.c"``. An extension can have more than one file, and
one of its files has its ``VSQL_EXTENSION``. A build with different
``EXTENSIONS`` needs ``make clean`` first.

You can also compile the extension into your program, and link it with libvsql
like any other program of this page:

.. code-block:: sh

   cc main.c greeting.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o main

On Windows, compile it with MinGW (``gcc``), which links against
``libvsql.dll.a``, and leave out the ``-rpath``:

.. code-block:: sh

   gcc main.c greeting.c -Iinclude -Lbin -lvsql -o bin/main.exe

There is no unload or cleanup, because the functions live until the connection
closes, and the code stays loaded while the process runs. The library or binary
that has the extension is the one that decides what it can do, so there are no
privileges on it.

To load an extension from a shared library, build it as one and call
``VSQLLoadExtension(dbc, path, SQL_NTS)`` on an established connection. The
constructor of the extension registers its entry point, and ``VSQLLoadExtension``
runs the entry points that have not run on that connection yet:

.. code-block:: sh

   cc -shared -fPIC greeting.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o libgreeting.so

On Windows, use MinGW and export all symbols so that the constructor is visible:

.. code-block:: sh

   gcc -shared -Wl,--export-all-symbols greeting.c -Iinclude -Lbin -lvsql -o greeting.dll

A library is loaded one time in the process. A program that links the library
does not need ``VSQLLoadExtension``.
