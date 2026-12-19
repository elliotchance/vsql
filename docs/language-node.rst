.. vernacular: checked

Node.js
=======

`vsql-node <https://github.com/elliotchance/vsql-node>`_ is a Node.js driver.
It uses libvsql (see :doc:`language-c`), which is compiled into the package.
Thus, you do not install other software.

The API is synchronous, like ``node:sqlite`` and better-sqlite3. Each call runs
vsql on the thread that calls it, and returns when vsql is done. The database is
the path of the file, or ``:memory:``. If the file does not exist, the driver
creates it. A ``:memory:`` database exists only while the connection is open.

Each row is an object, with a key for each column name. vsql changes a column
name to uppercase, unless the name is quoted. The README of the repository
describes all of the API and the JavaScript type of each SQL type.

.. contents::

Requirements
------------

Node 22 or later. The addon is prebuilt for these platforms, so npm does not
compile it:

- macOS (ARM64 and x86-64)
- Linux with glibc 2.31 or later (ARM64 and x86-64)
- Linux with musl, such as Alpine (ARM64 and x86-64)
- Windows (ARM64 and x86-64)

On other platforms, npm compiles the addon when it installs it. This needs
Python and a C compiler.

Example
-------

Create a project and install the package from npm:

.. code-block:: sh

   mkdir example && cd example
   npm init -y
   npm install vsql-node

Save this as ``main.js``:

.. code-block:: js

   const vsql = require('vsql-node');

   const db = vsql.connect(':memory:');
   db.run('CREATE TABLE products (id INTEGER, name VARCHAR(50))');

   const insert = db.prepare('INSERT INTO products (id, name) VALUES (?, ?)');
   insert.run([1, 'Bolt']);
   insert.run([2, 'Nut']);
   insert.close();

   for (const row of db.all('SELECT id, name FROM products ORDER BY id')) {
     console.log(row.ID, row.NAME);
   }

   db.close();

Then run it:

.. code-block:: sh

   node main.js

Which prints:

.. code-block:: text

   1 Bolt
   2 Nut
