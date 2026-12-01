Command Line Interface (CLI)
============================

Installing
----------

See :doc:`install` for how to install the ``vsql`` command. The prebuilt
binaries don't need V to be installed. Run ``vsql up`` to update it (see
:doc:`cli-up`).

Commands
--------

Run ``vsql help`` to list the commands, or ``vsql <command> -help`` to see the
options for a command. Options can be before or after the files, so
``vsql cli -execute 'VALUES 1' mydb.vsql`` is the same as
``vsql cli mydb.vsql -execute 'VALUES 1'``.

- :doc:`cli-app`: Browse and query database files in a web browser.
- :doc:`cli-bench`: Run a benchmark.
- :doc:`cli-cli`: A command prompt for running SQL statements.
- :doc:`cli-in`: Load a SQL, CSV, TSV or JSON file into a database.
- :doc:`cli-module`: Compile an SQL-client module into C.
- :doc:`cli-out`: Export a database as SQL, or a query as CSV, TSV or JSON.
- :doc:`cli-precompile`: Turn an embedded SQL C program into C.
- :doc:`cli-server`: Start a PostgreSQL-compatible server.
- :doc:`cli-up`: Update vsql to the latest release.
- :doc:`cli-version`: Show the version.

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
