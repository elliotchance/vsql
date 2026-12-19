.. vernacular: checked

Quick Start
===========

.. contents::

Run Some SQL
------------

Download ``vsql`` for macOS, Linux or Windows from the
`latest release <https://github.com/elliotchance/vsql/releases/latest>`_ and
unzip it (or see :doc:`install` for other ways to get it). Then open a
database. If the file does not exist, vsql creates it:

.. code-block:: text

   $ vsql cli shop.vsql
   vsql> CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2));
   CREATE TABLE 1 (0s)

   vsql> INSERT INTO products (name, price) VALUES ('Coffee', 4.50), ('Bagel', 2.25);
   INSERT 2 (0.001s)

   vsql> SELECT * FROM products ORDER BY name;
   NAME   | PRICE
   -------+------
   Bagel  |  2.25
   Coffee |  4.50
   2 rows (0.001s)

   vsql> exit

For a database that is only in memory, use ``:memory:`` instead of a file
name (see :doc:`in-memory-database`). See :doc:`cli` for the other commands,
such as ``vsql in``, which loads a file of SQL.

vsql follows the SQL standard, so some things are different from other
databases:

.. list-table::
  :header-rows: 1

  * - Other databases
    - vsql

  * - ``products`` and ``PRODUCTS`` can be different names.
    - A name without quotes is in upper case, so ``products`` is ``PRODUCTS``.

  * - ``LIMIT 10``
    - ``FETCH FIRST 10 ROWS ONLY`` is the standard. ``LIMIT 10`` also works.

  * - ``SELECT 1 + 2``
    - ``VALUES 1 + 2`` is the standard. ``SELECT 1 + 2`` (without ``FROM``)
      also works.

See the :doc:`faq` for more.

Connect With a PostgreSQL Client
--------------------------------

Start the server:

.. code-block:: text

   $ vsql server shop.vsql
   ready on 127.0.0.1:3210

Then connect with any of the :doc:`postgresql-clients`, such as ``psql``:

.. code-block:: text

   $ psql -h 127.0.0.1 -p 3210 -c 'SELECT * FROM products ORDER BY name'
     name  | price
   --------+-------
    Bagel  |  2.25
    Coffee |  4.50
   (2 rows)

The server ignores the user name, password and database name. See
:doc:`server`.

Use It From V
-------------

Install the module:

.. code-block:: sh

   v install elliotchance.vsql

Then open a database and run SQL:

.. code-block:: text

   import elliotchance.vsql.vsql

   fn main() {
   	mut db := vsql.open('shop.vsql')!

   	db.query('CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2))')!
   	db.query("INSERT INTO products (name, price) VALUES ('Coffee', 4.50), ('Bagel', 2.25)")!

   	mut stmt := db.prepare('SELECT name, price FROM products WHERE price < ? ORDER BY name')!
   	for row in stmt.query({
   		'?1': vsql.new_numeric_value('3.00')
   	})! {
   		println('${row.get_string('NAME')!} costs ${row.get_string('PRICE')!}')
   	}
   }

This prints ``Bagel costs 2.25``. See :doc:`using vsql from V <language-v>`, which
also shows how to use V's built-in ORM.
