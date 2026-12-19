.. vernacular: checked

vsql bench
==========

``bench`` runs a benchmark, in memory unless ``-file`` is used:

.. code-block:: sh

   vsql bench                                       # in memory
   vsql bench -file bench.vsql                      # on disk, in bench.vsql
   vsql bench -suite speedtest1 -size 1             # SQLite's speedtest1, a quick test

See :ref:`benchmark:Usage` for the suites and the options (``-memory``,
``-file``, ``-suite``, ``-size``, ``-duration``, ``-isolation`` and
``-full-fsync``).
