.. vernacular: checked

Embedding
=========

You can embed vsql in a program, so there is no server to run. C and C++
programs use libvsql, the SQL/CLI library. The libraries for the other
languages (but not V) use libvsql:

.. list-table::
  :header-rows: 1

  * - Language
    - What it is

  * - :doc:`C/C++ <language-c>`
    - The SQL/CLI routines

  * - :doc:`Go <language-go>`
    - A ``database/sql`` driver

  * - :doc:`Java <language-java>`
    - A JDBC driver

  * - :doc:`Node.js <language-node>`
    - A synchronous driver, like better-sqlite3

  * - :doc:`Python <language-python>`
    - A DB-API 2.0 (PEP 249) driver

  * - :doc:`Rust <language-rust>`
    - A crate with an API like rusqlite

  * - :doc:`Swift <language-swift>`
    - A package that can decode rows as ``Decodable``

  * - :doc:`V <language-v>`
    - The ``vsql`` module (with the ORM of V)

  * - :doc:`Zig <language-zig>`
    - The SQL/CLI routines of libvsql, from its C header

From V, you can also add your own SQL functions (see
:ref:`language-v:Custom Functions`) and tables that your own code gives (see
:ref:`language-v:Virtual Tables`). From C, you can also write SQL in
:doc:`SQL-client modules <sql-client-modules>`, or embed it in the C source
(see :doc:`embedded-sql-c`).

.. toctree::
   :maxdepth: 1

   language-c.rst
   language-go.rst
   language-java.rst
   language-node.rst
   language-python.rst
   language-rust.rst
   language-swift.rst
   language-v.rst
   language-zig.rst
