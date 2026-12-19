.. vernacular: checked

vsql precompile
===============

``precompile`` changes a C program with embedded SQL (``EXEC SQL`` statements)
into a C file next to it, which calls libvsql (see :doc:`embedded-sql-c`):

.. code-block:: sh

   vsql precompile example.sqc           # creates example.c
   vsql precompile -module example.sqc   # also creates example.mod

If the program has an error, ``precompile`` creates no file and shows the
error, such as
``Error 42601: syntax error: line 12: host variable :id is not defined``.
