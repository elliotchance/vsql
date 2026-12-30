V
=

vsql is written in V. Thus, a V program uses it directly as the ``vsql``
module, with no other library or SDK. It can run SQL statements, or use the
built-in ORM of V. A V program can also add its own SQL functions, and tables
that its own code fills. It can also run a PostgreSQL-compatible server (see
`Server`_). :doc:`v-api` shows each public function and type, and
:doc:`v-orm` describes the ORM of V:

.. toctree::
   :maxdepth: 1

   v-api.rst
   v-orm.rst

.. contents::

Requirements
------------

- The V compiler (see `vlang.io <https://vlang.io>`_). vsql is built and
  tested with the latest V. Older versions of V can fail to compile it. Thus,
  update V first with ``v up``.
- macOS, Linux or Windows.

Install/Update
--------------

To install or update to the latest version, use:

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

The remaining sections of this page describe the API. :doc:`v-api` shows each
function and type. There are more examples in the
`examples directory <https://github.com/elliotchance/vsql/tree/main/examples>`_.

Opening a Connection
--------------------

The subsequent examples use a ``shop.vsql`` file. The first example below
makes it. Each example is a function that returns ``!``. Thus, ``!`` gives each
error back to the caller.

``vsql.open(path)`` opens a database file, and creates it if it does not
exist. The special path ``:memory:`` is a database that is only in memory (see
:doc:`in-memory-database`). ``vsql.open_database(path, options)`` is the same,
but with ``ConnectionOptions``. Always start the options from
``vsql.default_connection_options()``:

.. code-block:: v

   import time
   import elliotchance.vsql.vsql

   fn open_example() ! {
   	mut options := vsql.default_connection_options()
   	options.cache_size = 10000
   	options.lock_timeout = 30 * time.second
   	options.isolation_level = .read_committed

   	mut db := vsql.open_database('shop.vsql', options)!
   	defer {
   		db.close()
   	}

   	result := db.query('CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(50), price NUMERIC(5, 2), in_stock BOOLEAN)')!
   	println(result.msg)
   }

Outputs:

.. code-block:: text

   CREATE TABLE 1

``close()`` releases the files (and their locks) that the connection has open.
The last connection to a file also removes its write-ahead log (see
:doc:`file-format`). Do not use a connection after you close it.

The options are:

.. list-table::
  :header-rows: 1

  * - Option
    - Default
    - Description

  * - ``page_size``
    - ``16384``
    - The size of each page in bytes, which must be more than 16 and at most
      65535. vsql uses it only for a new file or a ``:memory:`` database. A
      file always uses the page size that it has from when it was made. A
      larger page has more keys, thus the B-tree has fewer levels and a
      statement reads fewer pages. Before v1.11, the default was ``4096``. To
      use the larger pages for a file from before v1.11, write the file as SQL
      and read the SQL into a new file (see :doc:`cli-out` and :doc:`cli-in`).

  * - ``cache_size``
    - ``500``
    - The number of pages of a file that vsql keeps in memory (8 MiB with the
      default ``page_size``). Thus, vsql does not read a page from the file
      again when it uses the page again. ``0`` does not keep pages. vsql keeps
      the pages for the next statement, unless a different connection changed
      the file between the two statements. A file from before v1.11 can have
      pages of 4096 bytes. For such a file, ``2000`` keeps 8 MiB.

  * - ``lock_timeout``
    - 5 seconds
    - The maximum time that a ``SERIALIZABLE`` transaction waits for the
      ``SERIALIZABLE`` transaction of a different connection to end. Then it
      fails with ``40001`` (serialization failure). This also applies to a
      statement that changes the database outside of a transaction. See
      :doc:`transactions`.

  * - ``create_index_timeout``
    - 60 seconds
    - The maximum time that :doc:`create-index` waits for other transactions
      that changed the table to end. Then it fails with ``55P03`` (lock not
      available).

  * - ``isolation_level``
    - ``.serializable``
    - The isolation level of a transaction that does not set one with
      :doc:`start-transaction` or :doc:`set-transaction`, and of a statement
      outside of a transaction. It can be ``.read_uncommitted``,
      ``.read_committed``, ``.repeatable_read`` or ``.serializable`` (see
      :doc:`transactions`).

  * - ``full_fsync``
    - ``false``
    - This option changes only macOS. On macOS, a sync (``fsync``) gives the
      changes to the drive, but the drive can keep them in its cache for some
      time. If the power fails, the database can lose committed statements,
      and the file can become corrupt. ``full_fsync`` uses ``F_FULLFSYNC``,
      which also waits for the drive to write its cache. It is much slower. On
      Linux and Windows, the option has no effect.

  * - ``mutex``
    - A new ``sync.RwMutex``
    - Connections to the same file in the same process must share it (see
      `Threads`_).

  * - ``files``
    - None
    - The only files and folders that the file functions (such as
      ``READ_FILE`` and ``WRITE_FILE``, see :doc:`functions-file`) can use.
      With none, the file functions cannot use files.

  * - ``disabled_optimizations``
    - Empty
    - The query optimizations that are off when the connection opens, such as
      ``'Q301-01, Q401'`` (see :doc:`query-optimizations`). This is the same as
      ``SET OPTIMIZATIONS DISABLE`` with that value (see
      :doc:`set-optimizations`).

Running Statements
------------------

``query()`` runs one SQL statement and returns a ``Result``. A statement that
is not in a :doc:`start-transaction` runs in a transaction of its own. The
transaction commits when the statement ends.

A ``Result`` has these fields:

.. list-table::
  :header-rows: 1

  * - Field
    - What it is

  * - ``columns``
    - The ``Column`` of each value in a row (also when there are no rows).

  * - ``msg``
    - The status of a statement that does not return rows, such as ``CREATE
      TABLE 1``, ``INSERT 3`` or ``DELETE 1``. It is empty for a query.

  * - ``elapsed_parse``
    - The time to parse (and compile) the statement.

  * - ``elapsed_exec``
    - The time to execute the statement.

  * - ``elapsed_lock``
    - The time that the statement waited for locks.

  * - ``elapsed_io``
    - The time that the statement waited for the database files.

  * - ``elapsed_sleep``
    - The time that ``SLEEP`` waited.

To read the rows of a ``Result``, use a ``for`` loop on it.

Reading Rows
------------

To read a value of a row, use the name of its column. The name is in upper
case, unless it was quoted (see :doc:`identifiers`):

.. code-block:: v

   fn rows_example() ! {
   	mut db := vsql.open('shop.vsql')!
   	defer {
   		db.close()
   	}

   	db.query("INSERT INTO products VALUES (1, 'Bagel', 1.25, TRUE)")!
   	db.query("INSERT INTO products VALUES (2, 'Muffin', NULL, FALSE)")!

   	result := db.query('SELECT * FROM products ORDER BY id')!
   	for column in result.columns {
   		println(column)
   	}

   	for row in result {
   		id := row.get_int('ID')!
   		name := row.get_string('NAME')!
   		price := if row.get_null('PRICE')! { 'unknown' } else { row.get_string('PRICE')! }
   		in_stock := row.get_bool('IN_STOCK')! == .is_true
   		println('${id} ${name} ${price} ${in_stock}')
   	}
   }

Outputs:

.. code-block:: text

   "shop".PUBLIC.PRODUCTS.ID INTEGER NOT NULL
   "shop".PUBLIC.PRODUCTS.NAME CHARACTER VARYING(50)
   "shop".PUBLIC.PRODUCTS.PRICE NUMERIC(5, 2)
   "shop".PUBLIC.PRODUCTS.IN_STOCK BOOLEAN
   1 Bagel 1.25 true
   2 Muffin unknown false

.. list-table::
  :header-rows: 1

  * - Function
    - Description

  * - ``get_string(name)``
    - All values as a string. ``NULL`` is ``NULL`` (or ``UNKNOWN`` for a
      ``BOOLEAN``). Thus, use ``get_null`` to know which it is.

  * - ``get_int(name)``
    - A ``SMALLINT``, ``INTEGER`` or ``BIGINT`` as an ``int``.

  * - ``get_f64(name)``
    - A ``REAL`` or ``DOUBLE PRECISION`` as an ``f64``.

  * - ``get_bool(name)``
    - A ``BOOLEAN`` as a ``vsql.Boolean``, which is ``.is_true`` or
      ``.is_false``.

  * - ``get_null(name)``
    - ``true`` if the value is ``NULL``. The other functions return ``0`` (or
      an empty string) for ``NULL``.

  * - ``get_lob(name)``
    - A reader for a string, see `Large Objects`_.

  * - ``get(name)``
    - The ``Value`` itself.

  * - ``get_column(column)``
    - The ``Value`` of a ``Column`` of the result, see below.

Each function returns an error if there is no column with that name. The
functions other than ``get_string``, ``get_null``, ``get`` and ``get_column``
also return an error if they cannot read the type of the value:

.. code-block:: v

   fn value_example() ! {
   	mut db := vsql.open('shop.vsql')!
   	defer {
   		db.close()
   	}

   	result := db.query('SELECT price, name FROM products WHERE id = 1')!
   	for row in result {
   		price := row.get('PRICE')!
   		println('${price.typ} ${price.is_null} ${price}')

   		row.get_int('NAME') or { println(err) }
   		row.get_string('name') or { println(err) }
   	}
   }

Outputs:

.. code-block:: text

   NUMERIC(5, 2) false 1.25
   cannot use get_int('NAME') when type is CHARACTER VARYING(50)
   no such column name, did you mean NAME?

A ``Value`` has its data type (``typ``), and ``is_null`` if it is ``NULL``.
It also has functions for its value, such as ``int_value()``, ``f64_value()``,
``string_value()``, ``bool_value()``, ``time_value()`` and
``numeric_value()``. ``str()`` is the same as ``get_string``. The ``new_*``
functions make a ``Value``, such as ``vsql.new_integer_value(42)`` or
``vsql.new_json_value('{"a": 1}')!``. There is one for each SQL type. A
prepared statement and a custom function (see `Custom Functions`_) get these
values.

A query can have more than one column with the same name. The name finds only
one of them. Thus, use ``get_column`` with each of the ``columns`` of the
result:

.. code-block:: v

   fn same_name_example() ! {
   	mut db := vsql.open('shop.vsql')!
   	defer {
   		db.close()
   	}

   	result := db.query('SELECT a.name, b.name FROM products a JOIN products b ON a.id = b.id + 1')!
   	for row in result {
   		for column in result.columns {
   			println(row.get_column(column)!)
   		}
   	}
   }

Outputs:

.. code-block:: text

   Muffin
   Bagel

Large Objects
^^^^^^^^^^^^^

vsql keeps a long ``CHARACTER LARGE OBJECT`` or ``BINARY LARGE OBJECT``
outside of its row, and does not read it with the row (see :doc:`text` and
:doc:`binary`). ``get_string`` reads all of it. ``get_lob`` returns a ``Lob``
that reads only the part that you ask for:

- ``len()`` is its length in octets.
- ``read_at(offset, mut buf)`` reads the octets from ``offset`` into ``buf``.
  It returns the number of octets that it read. At the end, this is less than
  ``buf.len``, and after the end it is ``0``.

.. code-block:: v

   fn lob_example() ! {
   	mut db := vsql.open(':memory:')!
   	defer {
   		db.close()
   	}

   	db.query('CREATE TABLE documents (id INTEGER, body CLOB)')!
   	db.query("INSERT INTO documents VALUES (1, REPEAT('abcdefghij', 10000))")!

   	result := db.query('SELECT body FROM documents WHERE id = 1')!
   	for row in result {
   		lob := row.get_lob('BODY')!
   		println(lob.len())

   		mut buf := []u8{len: 4096}
   		mut offset := i64(0)
   		for {
   			n := lob.read_at(offset, mut buf)!
   			if n == 0 {
   				break
   			}
   			// Use buf[..n] here.
   			offset += n
   		}
   		println(offset)
   	}
   }

Outputs:

.. code-block:: text

   100000
   100000

``get_lob`` can read all character and binary strings. A ``NULL`` has a length
of ``0``. You can read a value that is outside of its row until a different
transaction changes the row and commits, or until the connection closes.

Prepared Statements
-------------------

``prepare()`` parses and checks a statement one time. Then you can run it many
times, with a value for each dynamic parameter (``?``). The names of the
parameters are ``?1``, ``?2`` and so on. :doc:`prepared-statements` tells how
vsql finds the data type of each parameter. ``dynamic_parameter_count()`` and
``dynamic_parameter_type()`` (by its position, from 1) describe the parameters.
vsql casts each value that you give to the type of its parameter:

.. code-block:: v

   fn prepare_example() ! {
   	mut db := vsql.open('shop.vsql')!
   	defer {
   		db.close()
   	}

   	mut stmt := db.prepare('SELECT name FROM products WHERE price < ?')!
   	println(stmt.dynamic_parameter_count())
   	if typ := stmt.dynamic_parameter_type(1) {
   		println(typ)
   	}

   	result := stmt.query({
   		'?1': vsql.new_varchar_value('2.00')
   	})!
   	for row in result {
   		println(row.get_string('NAME')!)
   	}
   }

Outputs:

.. code-block:: text

   1
   NUMERIC(5, 2)
   Bagel

Errors and Warnings
-------------------

An error from vsql is an ``SQLState`` (see :doc:`errors-and-warnings` and
:doc:`sqlstate`). Its ``code()`` is the SQLSTATE as an ``int``.
``vsql.sqlstate_from_int`` changes it back into the five characters. Each
SQLSTATE is also its own type, so you can examine it with ``is``.

A warning does not stop the statement. Thus, vsql adds it to the ``warnings``
of the connection. vsql keeps only the most recent 100 warnings (or the
``DIAGNOSTICS SIZE`` of the transaction). It does not remove them until you
call ``clear_warnings()``:

.. code-block:: v

   fn errors_example() ! {
   	mut db := vsql.open(':memory:')!
   	defer {
   		db.close()
   	}

   	db.query('SELECT * FROM missing') or {
   		println(vsql.sqlstate_from_int(err.code()))
   		println(err.msg())
   		if err is vsql.SQLState42P01 {
   			println('the table does not exist')
   		}
   	}

   	db.query("VALUES CAST('abcdef' AS VARCHAR(3))")!
   	for warning in db.warnings {
   		println('${vsql.sqlstate_from_int(warning.code())}: ${warning.msg()}')
   	}
   	db.clear_warnings()
   }

Outputs:

.. code-block:: text

   42P01
   no such table: ":memory:".PUBLIC.MISSING
   the table does not exist
   01004: string data, right truncation

Catalogs
--------

``catalog()`` is the current catalog (the database file, see
:doc:`set-catalog`). It can list its ``schemas()``, and the ``schema_tables()``,
``sequences()`` and ``indexes()`` of a schema:

.. code-block:: v

   fn catalog_example() ! {
   	mut db := vsql.open('shop.vsql')!
   	defer {
   		db.close()
   	}

   	mut catalog := db.catalog()
   	for schema in catalog.schemas()! {
   		println('${schema.name} ${schema.is_virtual}')
   	}
   	for table in catalog.schema_tables('PUBLIC')! {
   		println('${table.name} ${table.column_names()} ${table.primary_key}')
   	}
   }

Outputs:

.. code-block:: text

   PUBLIC false
   INFORMATION_SCHEMA true
   VSQL true
   "shop".PUBLIC.PRODUCTS ['ID', 'NAME', 'PRICE', 'IN_STOCK'] ['ID']

The :doc:`information-schema` views have the same data, and you can query them
with SQL.

``add_catalog(name, path, options)`` adds a different database file to the
connection, as the catalog ``name``. The file must exist (only ``vsql.open``
makes a new file), or be ``:memory:``. All catalogs are in the same
transaction.

To use a table in a different catalog, put the catalog in the
name of the table. Quote the catalog if it is not in upper case. Or, select
the catalog with :doc:`set-catalog`. ``current_catalog_name()`` is the current
catalog:

.. code-block:: v

   fn add_catalog_example() ! {
   	mut archive := vsql.open('archive.vsql')!
   	archive.query('CREATE TABLE old_products (id INTEGER, name VARCHAR(50))')!
   	archive.close()

   	mut db := vsql.open('shop.vsql')!
   	defer {
   		db.close()
   	}

   	db.add_catalog('archive', 'archive.vsql', vsql.default_connection_options())!
   	println(db.current_catalog_name())

   	db.query('INSERT INTO "archive".public.old_products SELECT id, name FROM products')!

   	db.query("SET CATALOG 'archive'")!
   	result := db.query('SELECT COUNT(*) AS c FROM old_products')!
   	for row in result {
   		println(row.get_int('C')!)
   	}
   }

Outputs:

.. code-block:: text

   shop
   2

If the connection has a catalog with that name, ``add_catalog`` causes the
error ``42P04``.

Dumping a Database
------------------

``dump(mut w, options)`` writes the schemas, sequences, tables and rows of the
current catalog as SQL to an ``io.Writer``. This is the same as ``vsql out``
(see :doc:`cli`). Each option is the same as an option of ``vsql out``:

.. code-block:: v

   import os
   import strings

   fn dump_example() ! {
   	mut db := vsql.open('shop.vsql')!
   	defer {
   		db.close()
   	}

   	mut sb := strings.new_builder(1024)
   	db.dump(mut sb, include: ['public.products'], transaction: true)!
   	print(sb.str())

   	mut out := os.stdout()
   	db.dump(mut out, schema_only: true, compat: .sqlite3)!
   }

Outputs:

.. code-block:: text

   START TRANSACTION;

   CREATE TABLE "PUBLIC"."PRODUCTS" (
     "ID" INTEGER NOT NULL,
     "NAME" CHARACTER VARYING(50),
     "PRICE" NUMERIC(5, 2),
     "IN_STOCK" BOOLEAN,
     PRIMARY KEY ("ID")
   );

   INSERT INTO "PUBLIC"."PRODUCTS" ("ID", "NAME", "PRICE", "IN_STOCK") VALUES (1, 'Bagel', 1.25, TRUE);
   INSERT INTO "PUBLIC"."PRODUCTS" ("ID", "NAME", "PRICE", "IN_STOCK") VALUES (2, 'Muffin', NULL, FALSE);

   COMMIT;
   PRAGMA foreign_keys = OFF;

   CREATE TABLE "products" (
     "id" INTEGER NOT NULL,
     "name" CHARACTER VARYING(50),
     "price" NUMERIC(5, 2),
     "in_stock" BOOLEAN,
     PRIMARY KEY ("id")
   );

These are the ``DumpOptions``:

.. list-table::
  :header-rows: 1

  * - Option
    - What it does

  * - ``include``, ``exclude``
    - The ``schema.name`` patterns of the objects to include or to not
      include. A pattern can have the wildcards ``*`` and ``?``, and the case
      of letters is not important. A pattern of ``include`` that does not
      match an object is an error.

  * - ``transaction``
    - Puts ``START TRANSACTION`` and ``COMMIT`` around the output.

  * - ``data_only``
    - Writes only the rows (and the positions of the sequences).

  * - ``schema_only``
    - Writes only the definitions.

  * - ``no_schema``
    - Removes the schema from each name.

  * - ``create_public_schema``
    - Includes ``CREATE SCHEMA "PUBLIC"``.

  * - ``compat``
    - The database that will load the output: ``.vsql`` (the default),
      ``.sqlite3``, ``.mysql`` or ``.postgresql``.

To load the output into a new database, run each statement of
``vsql.split_statements(sql)``.

Threads
-------

Only one thread at a time can use a connection (but not for ``cancel()``, see
below). Each thread can open its own connection. But give the same ``mutex`` to
all connections to the same file in the same process:

.. code-block:: v

   import sync

   fn threads_example() ! {
   	mut options := vsql.default_connection_options()
   	options.mutex = sync.new_rwmutex()

   	mut threads := []thread !{}
   	for i in 0 .. 4 {
   		threads << spawn fn (i int, options vsql.ConnectionOptions) ! {
   			mut db := vsql.open_database('shop.vsql', options)!
   			defer {
   				db.close()
   			}
   			db.query("INSERT INTO products VALUES (${i + 10}, 'Item ${i}', 2.50, TRUE)")!
   		}(i, options)
   	}
   	for t in threads {
   		t.wait()!
   	}
   }

Connections in different processes do not need a ``mutex``, because they lock
the file. Each connection has its own transaction (see :doc:`transactions`).

Canceling a Statement
---------------------

``cancel()`` asks the statement that runs on the connection to stop. It is the
only function that a different thread can call while the connection is in use.
Soon after, the statement fails with ``57014`` (query canceled). The database
stays as it was before the statement, the same as for other errors.
``cancel()`` returns ``true`` if a statement was running.

If no statement is
running, ``cancel()`` does nothing. Thus, it does not cancel a statement that
starts later:

.. code-block:: v

   fn cancel_example() ! {
   	mut db := vsql.open(':memory:')!
   	defer {
   		db.close()
   	}

   	db.query('CREATE TABLE n (x INTEGER)')!
   	for i in 0 .. 100 {
   		db.query('INSERT INTO n VALUES (${i})')!
   	}

   	t := spawn fn (db &vsql.Connection) {
   		time.sleep(100 * time.millisecond)
   		db.cancel()
   	}(db)

   	db.query('SELECT COUNT(*) FROM n a, n b, n c, n d') or {
   		println('${vsql.sqlstate_from_int(err.code())}: ${err.msg()}')
   	}
   	t.wait()
   }

Outputs:

.. code-block:: text

   57014: query canceled

Custom Functions
----------------

To make a custom function for expressions, use a ``CREATE FUNCTION``
statement. The body of the SQL function is your V function. A C program can
also do this, with the same statements (see
:ref:`libvsql.h:Custom functions`):

.. code-block:: v

   // no_pennies rounds an amount to 0.05. It's NULL for NULL, and a negative
   // amount is an error.
   db.create_function('CREATE FUNCTION no_pennies(amount DOUBLE PRECISION) RETURNS DOUBLE PRECISION LANGUAGE C NO SQL EXTERNAL', fn (_ vsql.FunctionContext, a []vsql.Value) !vsql.Value {
   	if a[0].is_null {
   		return vsql.new_null_value(.is_double_precision)
   	}
   	amount := a[0].f64_value()
   	if amount < 0 {
   		return error_with_code('amount is negative', vsql.sqlstate_to_int('22003'))
   	}

   	return vsql.new_double_precision_value(math.round(amount / 0.05) * 0.05)
   })!

   db.query('CREATE TABLE products (product_name VARCHAR(100), price FLOAT)')!
   db.query("INSERT INTO products (product_name, price) VALUES ('Ice Cream', 5.99)")!
   db.query("INSERT INTO products (product_name, price) VALUES ('Ham Sandwich', 3.47)")!
   db.query("INSERT INTO products (product_name, price) VALUES ('Bagel', 1.25)")!

   result := db.query('SELECT product_name, no_pennies(price) as total FROM products')!
   for row in result {
   	total := row.get_f64('TOTAL')!
   	println('${row.get_string('PRODUCT_NAME')!} $${total:.2f}')
   }

   db.query('VALUES no_pennies(-1.0)') or {
   	println('${vsql.sqlstate_from_int(err.code())}: ${err.msg()}')
   }

Outputs:

.. code-block:: text

   Ice Cream $6.00
   Ham Sandwich $3.45
   Bagel $1.25
   22003: amount is negative

The statement is ``CREATE FUNCTION`` from the SQL standard, with an
``EXTERNAL`` body. It must have ``LANGUAGE C`` and ``NO SQL``. Without a
``LANGUAGE``, the language is ``SQL``, which cannot be ``EXTERNAL``. The
standard does not have a language for V. The other characteristics, the errors
and the limits are the same as for a C program (see
:ref:`libvsql.h:Custom functions`).

Many built-in functions return ``NULL`` if an argument is ``NULL``. But vsql
always calls a custom function (``CALLED ON NULL INPUT``). Thus, the function
uses ``is_null`` on the argument values to handle ``NULL`` itself. For example,
``no_pennies`` returns ``NULL`` for ``NULL``. With ``RETURNS NULL ON NULL
INPUT``, vsql does not call the function when an argument is ``NULL``, and the
result is ``NULL``. An error with an SQLSTATE as its code (``error_with_code``
with ``sqlstate_to_int``) causes the statement to fail with that SQLSTATE and
message.

The name and the argument types identify a function. Thus, you can register
more than one function with the same name and different argument types. A
function with the same name and argument types as a function that exists
(custom or built-in) causes the error ``42723``. This is also true when the
return type is different, because only the arguments select the function.
``create_function`` returns the definition of the function (an
``ExternalFunction``), with the names and types of its parameters and its
return type.

An argument can have a type that is different from the type of the parameter:

- A number can go to a wider numeric parameter (such as an ``INTEGER`` to a
  ``FLOAT``).
- A ``DATE`` can go to a ``TIMESTAMP`` (or ``TIMESTAMP WITH TIME ZONE``)
  parameter. The value is midnight at the start of that day (feature F054,
  "TIMESTAMP in DATE type precedence list").
- A character string can go to a ``CHARACTER LARGE OBJECT`` parameter.
- A binary string can go to a ``BINARY LARGE OBJECT`` parameter.

If the arguments can go to more than one function, vsql calls the function
with the nearest parameter types. For example, for a ``DATE``, vsql selects a
function with a ``DATE`` parameter before a function with a ``TIMESTAMP``
parameter. For a ``VARCHAR``, it selects a ``VARCHAR`` parameter before a
``CLOB`` parameter.

A parameter can have a name before its type, such as
``no_pennies(amount DOUBLE PRECISION)``. Only the ``PARAMETERS`` view (see
:doc:`information-schema`) shows the name. The name is in upper case, unless
it is quoted (``"amount" FLOAT``). A parameter without a name is ``NULL`` in
that view.

vsql calls a function with a ``FunctionContext`` before its arguments. It has
the values that a function can know, other than its arguments:

.. list-table::
  :header-rows: 1

  * - Function
    - Value

  * - ``current_timestamp()``
    - The same value as ``CURRENT_TIMESTAMP``: when the statement started.
      It is the same for each call in the statement.

  * - ``clock_timestamp()``
    - The time now, from the wall clock at each call (this is what ``NOW()``
      returns).

  * - ``statement_timestamp()``
    - The same time as ``current_timestamp()`` (in UTC), and the time zone of
      the session (in minutes from UTC).

  * - ``current_catalog()``
    - The same as ``CURRENT_CATALOG``.

  * - ``current_schema()``
    - The same as ``CURRENT_SCHEMA``.

  * - ``in_transaction()``
    - ``true`` if the statement is in a transaction that ``START TRANSACTION``
      started.

  * - ``version()``
    - The version of vsql.

For example:

.. code-block:: v

   db.create_function('CREATE FUNCTION started() RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (ctx vsql.FunctionContext, _ []vsql.Value) !vsql.Value {
   	return vsql.new_varchar_value(ctx.current_timestamp()!.str())
   })!

A function must return a value of the return type. `Reading Rows`_ describes
the ``new_*`` functions that make a ``Value``.

See also
`examples/custom-functions.v <https://github.com/elliotchance/vsql/blob/main/examples/custom-functions.v>`_.

Virtual Tables
--------------

You can register a virtual table. Each time that vsql reads the table, your
code gives its rows. A C program can also do this (see
:ref:`libvsql.h:Virtual tables`):

.. code-block:: v

   db.create_virtual_table('CREATE VIRTUAL TABLE produce (name VARCHAR(50), price NUMERIC(5, 2), organic BOOLEAN, picked DATE)',
   	fn (mut t vsql.VirtualTable) ! {
   		t.next_values([
   			vsql.new_varchar_value('Apple'),
   			vsql.new_numeric_value('0.42'),
   			vsql.new_boolean_value(true),
   			vsql.new_date_value('2026-11-20')!,
   		])

   		t.next_values([
   			vsql.new_varchar_value('Banana'),
   			vsql.new_numeric_value('0.28'),
   			vsql.new_boolean_value(false),
   			vsql.new_date_value('2026-11-25')!,
   		])

   		t.next_values([
   			vsql.new_varchar_value('Avocado'),
   			vsql.new_numeric_value('1.67'),
   			vsql.new_boolean_value(true),
   			vsql.new_null_value(.is_date),
   		])

   		t.done()
   	})!

   result := db.query('SELECT name, price, picked FROM produce WHERE organic ORDER BY price')!
   for row in result {
   	name := row.get_string('NAME')!
   	price := row.get_string('PRICE')!
   	picked := row.get_string('PICKED')!
   	println('${name} ${price} ${picked}')
   }

Outputs:

.. code-block:: text

   Apple 0.42 2026-11-20
   Avocado 1.67 NULL

See also
`examples/virtual-tables.v <https://github.com/elliotchance/vsql/blob/main/examples/virtual-tables.v>`_.

Registering a Virtual Table
^^^^^^^^^^^^^^^^^^^^^^^^^^^

The first argument of ``create_virtual_table`` must be a
``CREATE VIRTUAL TABLE`` statement. It has only the name of the table, and the
name and type of each column:

.. code-block:: text

   CREATE VIRTUAL TABLE <table name> ( <column name> <data type> [ , ... ] )

All other text causes the error ``42601``. Examples are a ``CREATE TABLE``, a
constraint (such as ``NOT NULL`` or ``PRIMARY KEY``), a ``DEFAULT``, a
generated or identity column, ``LIKE``, and ``AS`` with a query. You cannot run
``CREATE VIRTUAL TABLE`` with ``query``, because then there is no function to
give the rows (an error ``42601``). It is not the same as ``CREATE VIRTUAL
TABLE`` in SQLite, which has ``USING`` and a module instead of the columns.

The table is in the current schema, unless the name has a schema. That schema
must exist. A virtual table cannot be in ``INFORMATION_SCHEMA`` (an error
``42501``).

A virtual table cannot have the same name as a table (or a different virtual
table). You cannot create a table with the name of a virtual table. The two
cause the error ``42P07``.

A virtual table is part of the connection that registered it. It is not in the
database file. Thus, a different connection to the same file does not have it.
The same connection, after you open it again, also does not have it. For the
same reason, it is not in the :doc:`information-schema` views or in a dump.
You cannot drop it.

When the Rows Are Read
^^^^^^^^^^^^^^^^^^^^^^

vsql calls the function each time that it reads the table. This is one time
for each time that a statement names the table. Thus, each ``SELECT`` sees the
rows as they are at that time. A ``SELECT`` that names the table two times
(such as a join of the table with itself) calls the function two times. vsql
does not keep the rows between the calls, also in a transaction.

Each call adds rows with ``t.next_values()``. vsql calls the function again
until it calls ``t.done()``, also when a call does not add rows. Thus, the
function can give the rows in batches. If the function returns an error, the
statement fails with that error.

Values and Types
^^^^^^^^^^^^^^^^

Each row must have a value for each column, in the order of the columns. If
not, the statement that reads the table fails with an error ``42601``, such
as:

.. code-block:: text

   virtual table PUBLIC.BAD has 2 columns, but a row has 1 value

vsql converts the values to the types of the columns, the same as an
``INSERT`` (see :doc:`insert`). Thus, a value that vsql cannot convert causes
an error when vsql reads the table. These are some examples:

.. list-table::
  :header-rows: 1

  * - Value
    - Column
    - Result

  * - An ``INTEGER``, ``SMALLINT`` or ``BIGINT`` that fits
    - ``INTEGER``
    - The value

  * - A ``BIGINT`` that is too large
    - ``INTEGER``
    - ``22003`` (numeric value out of range)

  * - A ``CHARACTER VARYING`` (also ``'12'``)
    - ``INTEGER``
    - ``42846`` (cannot coerce), the same as for an ``INSERT``

  * - A string that is too long
    - ``VARCHAR(n)``
    - ``22001`` (string data right truncation)

  * - A number
    - A string type
    - ``42846`` (cannot coerce)

  * - ``NULL`` (of all types)
    - All types
    - ``NULL``

A virtual table does not have constraints (such as ``NOT NULL``, ``CHECK`` and
``PRIMARY KEY``). Thus, the function must give the rows correctly.

Queries
^^^^^^^

You can use a virtual table in all places where vsql reads a table:

- In a join with other tables (also tables in the file, and other virtual
  tables).
- In a subquery.
- In a view (see :doc:`create-view`). The view works only on a connection that
  registered the virtual table.
- As the source of an ``INSERT INTO ... SELECT``.

``EXPLAIN`` shows it as a ``VIRTUAL_TABLE`` step:

.. code-block:: text

   Read all of virtual table PRODUCE

You cannot change a virtual table. An ``INSERT``, ``UPDATE``, ``DELETE`` or
``CREATE INDEX`` on it causes the error ``42P01`` (no such table).

Transactions
^^^^^^^^^^^^

A virtual table is not part of a transaction. vsql reads its rows again each
time, also in a transaction. Thus, two reads in the same transaction can see
different rows. A ``ROLLBACK`` does not change it.

Server
------

``vsql.new_server(options)`` makes a PostgreSQL-compatible server (see
:doc:`server`) in a V program. ``start()`` listens and serves clients until a
different thread calls ``stop()``. ``listen()`` and ``serve()`` do the same in
two steps. Thus, you can read ``address()`` and ``port()`` between the two
steps. This is useful when the port is ``0`` (the default), which uses a free
port:

.. code-block:: v

   fn server_example() ! {
   	mut server := vsql.new_server(db_file: 'shop.vsql', port: 3299)
   	server.listen()!
   	println('listening on ${server.address()!}')

   	t := spawn fn (mut server vsql.Server) ! {
   		server.serve()!
   	}(mut server)

   	// Clients can connect until stop() is called.
   	time.sleep(100 * time.millisecond)
   	server.stop()!
   	t.wait()!
   }

Outputs:

.. code-block:: text

   listening on 127.0.0.1:3299

The server serves each client in its own thread, with its own connection.
``stop()`` stops new clients, but does not disconnect the clients that are
connected. These are the ``ServerOptions``:

.. list-table::
  :header-rows: 1

  * - Option
    - What it is

  * - ``db_file``
    - The file that the server opens for each client.

  * - ``host``
    - The address to listen on. The default is ``127.0.0.1``, which accepts
      only clients on the same machine. ``0.0.0.0`` or ``::`` accept clients
      from other machines.

  * - ``port``
    - The port to listen on, or ``0`` for a free port.

  * - ``connect``
    - A function that opens the connection for each client, instead of
      ``db_file``. It gets the database name that the client connected with
      (which can be empty). The server closes the connection when the client
      disconnects.

  * - ``ignore_pg_set``, ``rewrite_pg_syntax``, ``lower_case_names``
    - The changes that ``vsql server`` makes for PostgreSQL clients (see
      :doc:`server`). They are all off by default.

  * - ``verbose``
    - Prints each message to and from the server.

``connect`` can configure each connection, such as with a custom function. The
connections must share a ``mutex`` (see :ref:`language-v:Threads`). When the
server opens ``db_file``, it does this itself:

.. code-block:: v

   fn server_connect_example() ! {
   	mut options := vsql.default_connection_options()
   	options.mutex = sync.new_rwmutex()

   	mut server := vsql.new_server(
   		connect: fn [options] (database string) !&vsql.Connection {
   			mut db := vsql.open_database('shop.vsql', options)!
   			db.create_function('CREATE FUNCTION double(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL', fn (_ vsql.FunctionContext, args []vsql.Value) !vsql.Value {
   				return vsql.new_integer_value(int(args[0].int_value() * 2))
   			})!
   			return db
   		}
   	)
   	server.start()!
   }
