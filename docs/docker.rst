.. vernacular: checked

Docker
======

.. contents::

If you have `Docker installed <https://docs.docker.com/get-docker/>`_, you
can use vsql without other software. Pull the latest stable version with:

.. code-block:: sh

   docker pull elliotchance/vsql:latest

Each release has these tags:

.. list-table::
  :header-rows: 1

  * - Tag
    - Example
    - Image

  * - ``latest``
    - ``elliotchance/vsql:latest``
    - The latest release

  * - Major version
    - ``elliotchance/vsql:1``
    - The latest release of that major version

  * - Minor version
    - ``elliotchance/vsql:1.8``
    - The latest release of that minor version

  * - Patch version
    - ``elliotchance/vsql:1.8.5``
    - That release only

See all of the tags on
`hub.docker.com/repository/docker/elliotchance/vsql/tags <https://hub.docker.com/repository/docker/elliotchance/vsql/tags?page=1&ordering=last_updated>`_.

CLI
---

Run the CLI directly:

.. code-block:: sh

   docker run --mount type=bind,source="$(pwd)",target=/db -it elliotchance/vsql:latest cli /db/mydb.vsql

Change ``source`` to the directory of the host that you want to use. In this
example, it is the current directory. To stop the CLI, type ``exit``. See
:doc:`cli`.

**Important:** Use a mount. Without a mount, the database file is in the file
system of the container. When you remove the container, you also remove the
database file. If you do not need to keep the database, you can use:

.. code-block:: sh

   docker run -it elliotchance/vsql:latest cli mydb.vsql

Server
------

Start the PostgreSQL-compatible server, and publish its port:

.. code-block:: sh

   docker run --mount type=bind,source="$(pwd)",target=/db -p 3210:3210 -it elliotchance/vsql:latest server -host 0.0.0.0 /db/mydb.vsql

You must use ``-host 0.0.0.0``. By default, the server listens only on
``127.0.0.1``, and connections from outside the container (also from ``-p``)
do not come to that address. See :doc:`server`.

With `Docker Compose <https://docs.docker.com/compose/>`_, you can put this in
``compose.yaml``:

.. code-block:: yaml

   services:
     vsql:
       image: elliotchance/vsql:latest
       command: ["server", "-host", "0.0.0.0", "/db/mydb.vsql"]
       volumes:
         - ./data:/db
       ports:
         - "3210:3210"

Then start it with ``docker compose up -d``. The database file is
``data/mydb.vsql``.

Apple Silicon Macs
------------------

The image is only for ``linux/amd64``. On an Apple silicon Mac, Docker can show
this message when the container starts:

.. code-block:: text

   WARNING: The requested image's platform (linux/amd64) does not match the detected host platform (linux/arm64/v8) and no specific platform was requested

The container works correctly. To stop the message, set
``DOCKER_DEFAULT_PLATFORM`` before you start the container:

.. code-block:: sh

   export DOCKER_DEFAULT_PLATFORM=linux/amd64
