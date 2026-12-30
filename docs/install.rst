Installing & Updating
=====================

There are different ways to install vsql. Use the one that agrees with how you
use vsql:

.. list-table::
  :header-rows: 1

  * - Way
    - Use it for
    - What it needs

  * - `Prebuilt Binaries`_
    - The ``vsql`` command (see :doc:`cli`) on most platforms
    - Nothing

  * - `Amalgamation`_
    - vsql or libvsql (see :doc:`language-c`) on a platform that does not have
      a prebuilt binary, or with your own C compiler and options
    - A C compiler

  * - `Docker`_
    - vsql in a container
    - Docker

  * - `V Package Manager`_
    - :doc:`V applications <language-v>` that use vsql as a library
    - V

  * - `Compiling From Source`_
    - Changes to vsql, or contributions to the project
    - V and git

.. contents::

Prebuilt Binaries
-----------------

On Linux or macOS, this installs the latest ``vsql`` into ``~/.local/bin`` (or
the directory in ``VSQL_INSTALL_DIR``):

.. code-block:: sh

   curl -fsSL https://raw.githubusercontent.com/elliotchance/vsql/main/install.sh | sh

It needs only ``curl`` and ``unzip``. It installs only the command, not the
library (see :doc:`language-c`). The zips of a release are added some time
after the release, when they are built. Thus, the script installs the newest
release that has a zip for your OS and architecture.

You can also download the zip for your OS and architecture from the
`latest release <https://github.com/elliotchance/vsql/releases/latest>`_ and
unzip it. There are zips for Linux, macOS and Windows on x86-64 and ARM64, such
as ``vsql-<version>-macos-arm64.zip`` for Apple silicon, or
``vsql-<version>-linux-x86-64.zip``. The ``vsql`` command is in ``bin/``.

To update to the latest release, use ``vsql up`` (see :doc:`cli`). It works
for the two ways of installation:

.. code-block:: sh

   vsql up

The binaries do not have a signature. Thus, macOS can refuse to open a binary
that you downloaded with a web browser. To remove the quarantine flag, use:

.. code-block:: sh

   xattr -dr com.apple.quarantine bin lib

Amalgamation
------------

The amalgamation lets you build vsql without V. Download
``vsql-<version>-amalgamation.zip`` from the
`latest release <https://github.com/elliotchance/vsql/releases/latest>`_. It
has the C that V generates for vsql and libvsql on Linux, macOS and Windows. It
has these files:

.. list-table::
  :header-rows: 1

  * - File
    - What it is

  * - ``vsql.c``
    - All of the C for the ``vsql`` command

  * - ``libvsql.c``
    - All of the C for the library

  * - ``libvsql.h``
    - The header of the library

  * - ``Makefile``
    - The rules that build vsql and libvsql

  * - ``vsql.mk``
    - The libraries and linker options for each OS and architecture

  * - ``example.c``
    - A program that uses the library

  * - ``pg.c``
    - The extension with the functions of PostgreSQL clients, which is a part of
      the ``vsql`` command

  * - ``VSQL_VERSION``
    - The release version only, such as ``v1.8.43``, without a newline

To build vsql and libvsql, use:

.. code-block:: sh

   unzip vsql-<version>-amalgamation.zip
   cd vsql-<version>-amalgamation
   make

.. list-table::
  :header-rows: 1

  * - Command
    - What it builds

  * - ``make``
    - ``bin/vsql`` and the library (``bin/libvsql.so``, ``bin/libvsql.dylib``
      or ``bin/libvsql.dll``)

  * - ``make vsql``
    - Only ``bin/vsql``

  * - ``make libvsql``
    - Only the library

  * - ``make example``
    - The library and ``example.c``, then it runs the example

You can set ``CC``, ``CFLAGS`` and ``LDFLAGS`` as usual. On Windows, it needs
MinGW (``gcc`` and ``make``).

``VSQL_VERSION`` is in the same folder as the other files. Thus, it stays with
them when you copy them into another project.

``vsql.c`` and ``libvsql.c`` do not need other C files. Thus, you can also
build them without the ``Makefile``, for example:

.. code-block:: sh

   cc -std=gnu11 -fwrapv -w -O2 vsql.c -o vsql -lpthread -lm

The amalgamation is tested on Linux, macOS and Windows on x86-64 and ARM64. The
prebuilt binaries are built from it.

Docker
------

If you have `Docker installed <https://docs.docker.com/get-docker/>`_, pull the
latest stable version with:

.. code-block:: sh

   docker pull elliotchance/vsql:latest

See :doc:`docker` for more information.

V Package Manager
-----------------

To use vsql as a library of a :doc:`V application <language-v>`, install it
with:

.. code-block:: sh

   v install elliotchance.vsql

To update it, use the same command. vsql is built and tested with the latest V
(V master). Older versions of V possibly cannot compile it, so update V first
with ``v up``.

Compiling From Source
---------------------

To change vsql or to contribute to the project (see :doc:`contributing`), use:

.. code-block:: sh

   v install cli
   git clone https://github.com/elliotchance/vsql.git
   cd vsql
   make bin/vsql
