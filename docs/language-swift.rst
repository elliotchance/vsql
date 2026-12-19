.. vernacular: checked

Swift
=====

`vsql-swift <https://github.com/elliotchance/vsql-swift>`_ is a Swift package
(the ``VSQL`` library). It uses libvsql (see :doc:`language-c`), which is
compiled into the package. Thus, you do not install other software.

``Connection(path:)`` creates the database file if it does not exist.
``Connection()`` gives a database that exists only in memory while the
connection is open. Each ``?`` is an argument. A row is a collection of values,
which you can get by position or by name. You can also decode a row as a
``Decodable``. The README of the repository describes queries, transactions and
the Swift type of each SQL type.

.. contents::

Requirements
------------

- Swift 6.0 or later.
- macOS 13 or later (ARM64 and x86-64), iOS 16 or later, Linux (ARM64 and
  x86-64) or Windows (x86-64). The package does not support tvOS, watchOS or
  visionOS at this time.

The first build compiles libvsql, which takes approximately 15 seconds.

Example
-------

Create a package:

.. code-block:: sh

   mkdir -p example/Sources/example && cd example

Save this as ``Package.swift``, which adds vsql-swift (from its git
repository) as a dependency:

.. code-block:: swift

   // swift-tools-version:6.0

   import PackageDescription

   let package = Package(
       name: "example",
       platforms: [.macOS(.v13)],
       dependencies: [
           .package(url: "https://github.com/elliotchance/vsql-swift", from: "1.0.0"),
       ],
       targets: [
           .executableTarget(
               name: "example",
               dependencies: [.product(name: "VSQL", package: "vsql-swift")]
           ),
       ]
   )

Save this as ``Sources/example/main.swift``:

.. code-block:: swift

   import VSQL

   let db = try Connection()
   try db.execute("CREATE TABLE products (id INTEGER, name VARCHAR(50))")
   try db.execute("INSERT INTO products (id, name) VALUES (?, ?)", 1, "Bolt")
   try db.execute("INSERT INTO products (id, name) VALUES (?, ?)", 2, "Nut")

   for row in try db.query("SELECT id, name FROM products ORDER BY id") {
       let id: Int = try row.get(0)
       let name: String = try row.get("name")
       print(id, name)
   }

Then run it:

.. code-block:: sh

   swift run

Which prints (after the build):

.. code-block:: text

   1 Bolt
   2 Nut
