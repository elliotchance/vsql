Zig
===

Zig can call C directly, so a Zig program uses libvsql (see :doc:`language-c`)
with no other library. ``zig translate-c`` turns ``libvsql.h`` into Zig
declarations of the SQL/CLI routines, types and constants, which a program
imports like any other Zig file.

.. contents::

Requirements
------------

Zig 0.17 and a release of vsql (see :doc:`install`), which has ``libvsql.h``
in ``include/`` and the library in ``lib/``. Zig's language and standard
library still change between releases, so the example may need changes for
other versions of Zig. It's tested on Linux and macOS.

Example
-------

This is ``libvsql/example.zig``, which does the same as the C example (see
:ref:`language-c:Example`):

.. literalinclude:: ../libvsql/example.zig
   :language: zig

Copy it into the folder of a release, then make ``libvsql.zig`` from the header
and run the example:

.. code-block:: sh

   zig translate-c -lc include/libvsql.h > libvsql.zig
   zig run example.zig -Llib -lvsql -lc -rpath lib

It prints:

.. code-block:: text

   1.23
   4.56

From the root of the repository, ``make zig-example`` does the same with the
libvsql built from the source (``ZIG`` is the ``zig`` to use).

Using the SQL/CLI
-----------------

Every routine, type and constant of the SQL/CLI is in ``libvsql.zig`` with the
same name as in C (see :doc:`language-c`), so the C documentation applies.
These are the differences in Zig:

- A routine returns an ``SQLRETURN`` instead of a Zig error. The example's
  ``check`` turns a failure into an error with ``SQLGetDiagRec``, so ``try``
  passes it back to the caller.
- A handle is an ``SQLINTEGER``, not a pointer, so it's passed to the routines
  as it is. ``defer`` frees each handle when the function returns, even after
  an error.
- A string parameter is an ``SQLCHAR *``, which is a ``[*c]u8`` in Zig. A
  string literal is constant, so it's passed with ``@constCast`` (libvsql
  doesn't change it). ``SQL_NTS`` means the string ends with a zero byte, which
  a Zig string literal has.
- A character buffer that a routine fills in, such as the SQLSTATE or the
  message of ``SQLGetDiagRec``, ends with a zero byte, so ``std.mem.sliceTo``
  gets the text from it.
