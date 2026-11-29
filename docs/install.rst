Installing & Updating
=====================

There are lots of ways to install vsql depending on how you want to use it.

.. contents::

Prebuilt Binaries
-----------------

This is the best way to use the ``vsql`` command (see :doc:`cli`) on most
platforms, without installing anything else.

On Linux or macOS, this installs the latest ``vsql`` into ``~/.local/bin`` (or
the directory in ``VSQL_INSTALL_DIR``):

.. code-block:: sh

   curl -fsSL https://raw.githubusercontent.com/elliotchance/vsql/main/install.sh | sh

It only needs ``curl`` and ``unzip``. It installs only the command, not the
library (see :doc:`language-c`). A release's zips are added a while after it's
published (when they've been built), so it installs the newest release that has
a zip for your OS and architecture.

Otherwise, download the zip for your OS and architecture (such as
``vsql-<version>-macos-arm64.zip`` for Apple silicon, or
``vsql-<version>-linux-x86-64.zip``) from the
`latest release <https://github.com/elliotchance/vsql/releases/latest>`_ and
unzip it. There are zips for Linux, macOS and Windows on x86-64 and ARM64. The
``vsql`` command is in ``bin/``.

Whether it was installed with the script or by hand, ``vsql up`` updates it to
the latest release (see :doc:`cli`):

.. code-block:: sh

   vsql up

The binaries aren't signed, so macOS may refuse to open one that was downloaded
with a web browser. You can remove the quarantine flag with:

.. code-block:: sh

   xattr -dr com.apple.quarantine bin lib

Amalgamation
------------

This is the best way to build vsql (or libvsql, see :doc:`language-c`) for a
platform that doesn't have a prebuilt binary, or to build it with your own C
compiler and options, without installing V.

Download ``vsql-<version>-amalgamation.zip`` from the
`latest release <https://github.com/elliotchance/vsql/releases/latest>`_. It
has the C that V generates for vsql and libvsql on Linux, macOS and Windows, in
one file for each (``vsql.c`` and ``libvsql.c``), ``libvsql.h`` and a
``Makefile``:

.. code-block:: sh

   unzip vsql-<version>-amalgamation.zip
   cd vsql-<version>-amalgamation
   make

``make`` builds ``bin/vsql`` and the library (``bin/libvsql.so``,
``bin/libvsql.dylib`` or ``bin/libvsql.dll``). ``make vsql`` and
``make libvsql`` build only one of them, and ``make example`` builds and runs
``example.c`` with the library. ``CC``, ``CFLAGS`` and ``LDFLAGS`` can be set as
usual. On Windows it needs MinGW (``gcc`` and ``make``).

The folder also has ``VSQL_VERSION``, which has only the release version, such
as ``v1.8.43``, with no newline. It's next to the other files, so it stays with
them when they're copied into another project.

``vsql.c`` and ``libvsql.c`` don't need any other C files, so they can also be
built without the ``Makefile``, such as:

.. code-block:: sh

   cc -std=gnu11 -fwrapv -w -O2 vsql.c -o vsql -lpthread -lm

``vsql.mk`` has the libraries and linker options for each OS and architecture.

The amalgamation is tested on Linux, macOS and Windows on x86-64 and ARM64, and
the prebuilt binaries are built from it.

Docker
------

If you have `Docker installed <https://docs.docker.com/get-docker/>`_, pull the
latest stable version with:

.. code-block:: sh

   docker pull elliotchance/vsql:latest

See :doc:`docker` for more information.

V Package Manager
-----------------

This is the best method if you intend to build :doc:`V applications <language-v>` using it
as a library:

.. code-block:: sh

   v install elliotchance.vsql

Run the same command to update it. vsql is built and tested with the latest V
(V master), and older versions of V may not be able to compile it, so update V
first with ``v up``.

Compiling From Source
---------------------

This is the best choice if you want to modify vsql or contribute to the project
(see :doc:`contributing`):

.. code-block:: sh

   git clone https://github.com/elliotchance/vsql.git
   cd vsql
   make bin/vsql
