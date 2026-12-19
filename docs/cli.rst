.. vernacular: checked

Command Line Interface (CLI)
============================

Installing
----------

To install the ``vsql`` command, see :doc:`install`. The prebuilt binaries do
not need V. To update ``vsql``, run ``vsql up`` (see :doc:`cli-up`).

Commands
--------

To list the commands, run ``vsql help``. To see the options of a command, run
``vsql <command> -help``. The options can be before or after the files. Thus,
``vsql cli -execute 'VALUES 1' mydb.vsql`` is the same as
``vsql cli mydb.vsql -execute 'VALUES 1'``.

.. list-table::
  :header-rows: 1

  * - Command
    - What it does

  * - :doc:`cli-app`
    - Shows database files in a web browser, where you can query them.

  * - :doc:`cli-bench`
    - Runs a benchmark.

  * - :doc:`cli-cli`
    - Gives a command prompt for SQL statements.

  * - :doc:`cli-in`
    - Loads an SQL, CSV, TSV or JSON file into a database.

  * - :doc:`cli-module`
    - Compiles an SQL-client module into C.

  * - :doc:`cli-out`
    - Exports a database as SQL, or a query as CSV, TSV or JSON.

  * - :doc:`cli-precompile`
    - Changes a C program with embedded SQL into C.

  * - :doc:`cli-server`
    - Starts a PostgreSQL-compatible server.

  * - :doc:`cli-up`
    - Updates vsql to the latest release.

  * - :doc:`cli-version`
    - Shows the version.

.. toctree::
   :hidden:

   cli-app.rst
   cli-bench.rst
   cli-cli.rst
   cli-in.rst
   cli-module.rst
   cli-out.rst
   cli-precompile.rst
   cli-server.rst
   cli-up.rst
   cli-version.rst
