V
=

vsql is written in V, so a V program uses it directly as the ``vsql`` module,
with no other library or SDK. It can run SQL statements, or use V's built-in ORM.
A V program can also add its own SQL functions and tables backed by its own
code, or run a PostgreSQL-compatible server:

.. toctree::
   :maxdepth: 1

   v-api.rst
   v-reference.rst
   custom-functions.rst
   v-orm.rst
   v-server.rst
   virtual-tables.rst

.. contents::

Requirements
------------

The V compiler (see `vlang.io <https://vlang.io>`_). vsql is built and tested
with the latest V, and older versions of V may not be able to compile it, so
update V first with ``v up``. macOS, Linux and Windows are supported.

Install/Update
--------------

Install or update to the latest with:

.. code-block:: sh

   v install elliotchance.vsql

Example
-------

Save this as ``main.v``:

.. code-block:: v

   import elliotchance.vsql.vsql

   fn main() {
   	mut db := vsql.open(':memory:')!
   	defer {
   		db.close()
   	}

   	db.query('CREATE TABLE products (id INTEGER, name VARCHAR(50))')!

   	mut insert := db.prepare('INSERT INTO products (id, name) VALUES (?, ?)')!
   	for i, name in ['Bolt', 'Nut'] {
   		insert.query({
   			'?1': vsql.new_integer_value(i + 1)
   			'?2': vsql.new_varchar_value(name)
   		})!
   	}

   	result := db.query('SELECT id, name FROM products ORDER BY id')!
   	for row in result {
   		println('${row.get_int('ID')!} ${row.get_string('NAME')!}')
   	}
   }

Then run it:

.. code-block:: sh

   v run main.v

Which prints:

.. code-block:: text

   1 Bolt
   2 Nut

See :doc:`v-api` for the rest of the API. More examples are in the
`examples directory <https://github.com/elliotchance/vsql/tree/main/examples>`_.
