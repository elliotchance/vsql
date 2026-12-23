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
