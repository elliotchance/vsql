V
=

vsql is written in V, so a V program uses it directly as the ``vsql`` module,
with no other library or SDK. It can run SQL statements, or use V's built-in ORM.
A V program can also add its own SQL functions and tables backed by its own
code, or run a PostgreSQL-compatible server (see `Server`_). Every public
function and type is listed in :doc:`v-api`, and V's ORM is covered in
:doc:`v-orm`:

.. toctree::
   :maxdepth: 1

   v-api.rst
   v-orm.rst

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

The rest of this page covers the API, and :doc:`v-api` lists every
function and type. More examples are in the
`examples directory <https://github.com/elliotchance/vsql/tree/main/examples>`_.

Opening a Connection
--------------------

The examples from here on use a ``shop.vsql`` file that's created by the first
one below. Each example is a function that returns ``!``, so ``!`` passes any
error back to the caller.

``vsql.open(path)`` opens a database file, and creates it if it doesn't exist.
The special path ``:memory:`` is a database that's only kept in memory, see
:doc:`in-memory-database`. ``vsql.open_database(path, options)`` is the same,
but with ``ConnectionOptions``, which should always start from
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
The last connection to a file also removes its write-ahead log, see
:doc:`file-format`. A connection must not be used after it's closed.

The options are:

.. list-table::
  :header-rows: 1

  * - Option
    - Default
    - Description

  * - ``page_size``
    - ``4096``
    - The size of each page in bytes, which must be more than 16 and at most
      65535. It's only used for a new file or a ``:memory:`` database, since a
      file always uses the page size it was created with.

  * - ``cache_size``
    - ``2000``
    - The number of pages of a file that are kept in memory (8 MiB with the
      default ``page_size``), so that a page that's used again doesn't need to
      be read from the file again. ``0`` doesn't keep any. The pages are kept
      for the next statement, unless another connection changed the file in
      between.

  * - ``lock_timeout``
    - 5 seconds
    - How long a ``SERIALIZABLE`` transaction (including a statement that changes
      the database outside of a transaction) waits for another connection's
      ``SERIALIZABLE`` transaction to finish, before it fails with ``40001``
      (serialization failure). See :doc:`transactions`.

  * - ``create_index_timeout``
    - 60 seconds
    - How long :doc:`create-index` waits for other transactions that have changed
      the table to finish, before it fails with ``55P03`` (lock not available).

  * - ``isolation_level``
    - ``.serializable``
    - The isolation level of a transaction that doesn't set one with
      :doc:`start-transaction` or :doc:`set-transaction` (including a statement
      outside of a transaction). It can be ``.read_uncommitted``,
      ``.read_committed``, ``.repeatable_read`` or ``.serializable``, see
      :doc:`transactions`.

  * - ``full_fsync``
    - ``false``
    - Only makes a difference on macOS, where a sync (``fsync``) hands the
      changes to the drive, but the drive may keep them in its cache for a
      while. If the power fails, committed statements can be lost, and the file
      can even be left corrupt. ``full_fsync`` uses ``F_FULLFSYNC``, which also
      waits for the drive to write its cache, but is much slower. On Linux and
      Windows it's accepted but does nothing.

  * - ``mutex``
    - A new ``sync.RwMutex``
    - Connections to the same file in the same process must share it, see
      `Threads`_.

Running Statements
------------------

``query()`` runs one SQL statement and returns a ``Result``. A statement that
isn't inside a :doc:`start-transaction` runs in a transaction of its own, which
is committed when the statement finishes.

A ``Result`` has:

- ``columns``, the ``Column`` of each value in a row (even if there are no
  rows).
- ``msg``, the status of a statement that doesn't return rows, such as
  ``CREATE TABLE 1``, ``INSERT 3`` or ``DELETE 1``. It's empty for a query.
- ``elapsed_parse`` and ``elapsed_exec``, how long it took to parse and to run
  the statement.

The rows of a ``Result`` are read by iterating over it with ``for``.

Reading Rows
------------

A value of a row is read by the name of its column, which is in upper case
unless it was quoted (see
:doc:`identifiers`):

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
    - Any value as a string. ``NULL`` is
      ``NULL`` (or ``UNKNOWN`` for a ``BOOLEAN``), so use ``get_null`` to tell
      them apart.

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

Each of them returns an error if there's no column with that name, or if the
value isn't of a type that the function can read (other than ``get_string``,
``get_null``, ``get`` and ``get_column``, which work for any type):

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

A ``Value`` has its data type (``typ``), whether it's ``NULL`` (``is_null``),
and functions for its value, such as ``int_value()``, ``f64_value()``,
``string_value()``, ``bool_value()``, ``time_value()`` and
``numeric_value()``. ``str()`` is the same as ``get_string``. The ``new_*``
functions (such as ``vsql.new_integer_value(42)``) make a ``Value``, which is
what a prepared statement and a custom function (see `Custom Functions`_)
are given.

When a query has more than one column with the same name, use ``get_column``
with each of the ``columns`` of the result, since the name alone only finds one
of them:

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

A long ``CHARACTER LARGE OBJECT`` or ``BINARY LARGE OBJECT`` is stored outside
of its row, and isn't read with the row (see :doc:`text` and :doc:`binary`).
``get_string`` reads all of it, but ``get_lob`` returns a ``Lob`` that only reads
the part that's asked for. ``len()`` is its length in octets, and
``read_at(offset, mut buf)`` reads the octets from ``offset`` into ``buf``, and
returns how many were read, which is less than ``buf.len`` at the end (and ``0``
after the end):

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

Any character or binary string can be read with ``get_lob``, and a ``NULL`` has
a length of ``0``. A value that's stored outside of its row can be read until
the row is changed by another transaction that commits, or the connection is
closed.

Prepared Statements
-------------------

``prepare()`` parses and checks a statement once, so it can be run many times
with a value for each dynamic parameter (``?``), named ``?1``, ``?2``, etc. See
:doc:`prepared-statements` for how the data type of each parameter is
determined. ``dynamic_parameter_count()`` and ``dynamic_parameter_type()`` (by
its position, starting at 1) describe the parameters, and the value that's given
is cast to that type:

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
:doc:`sqlstate`). Its ``code()`` is
the SQLSTATE as an ``int``, which ``vsql.sqlstate_from_int`` turns back into the
five characters. Each SQLSTATE is also its own type, so it can be checked with
``is``. A warning doesn't stop the statement, so it's added to the connection's
``warnings`` instead. Only the most recent 100 are kept (or the ``DIAGNOSTICS
SIZE`` of the transaction), and they're never removed until
``clear_warnings()`` is called:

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

The same is in the :doc:`information-schema` views, which can be queried with
SQL.

``add_catalog(name, path, options)`` adds another database file to the
connection, as the catalog ``name``. The file must already exist (only
``vsql.open`` creates a new file), or be ``:memory:``. Every catalog is in the
same transaction. A table in another catalog is named with the catalog, which
must be quoted if it isn't in upper case, or the catalog can be selected with
:doc:`set-catalog`. ``current_catalog_name()`` is the current catalog:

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

Adding a catalog with a name that's already used is an error ``42P04``.

Dumping a Database
------------------

``dump(mut w, options)`` writes the schemas, sequences, tables and rows of the
current catalog as SQL to any ``io.Writer``, the same as ``vsql out`` (see
:doc:`cli`). Each option is the same as an option of ``vsql out``:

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

The ``DumpOptions`` are:

- ``include`` and ``exclude``: ``schema.name`` patterns (which can have the
  wildcards ``*`` and ``?``, ignoring case) of the objects to include or leave
  out. A pattern of ``include`` that doesn't match anything is an error.
- ``transaction``: puts ``START TRANSACTION`` and ``COMMIT`` around the output.
- ``data_only`` or ``schema_only``: only the rows (and the positions of the
  sequences), or only the definitions.
- ``no_schema``: leaves the schema out of every name.
- ``create_public_schema``: includes ``CREATE SCHEMA "PUBLIC"``.
- ``compat``: ``.vsql`` (the default), ``.sqlite3``, ``.mysql`` or
  ``.postgresql``, for the database that will load the output.

The output can be loaded into a new database by running each statement of
``vsql.split_statements(sql)``.

Threads
-------

A connection must only be used by one thread at a time (other than
``cancel()``, see below). Each thread can open its own connection, but
connections to the same file in the same process must be given the same
``mutex``:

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

Connections in different processes don't need anything, since they lock the
file itself. Each connection has its own transaction, see :doc:`transactions`.

Canceling a Statement
---------------------

``cancel()`` asks the statement that's running on the connection to stop, and
is the only function that can be called from another thread while the
connection is in use. The statement fails soon after with ``57014`` (query
canceled), which leaves the database as it was before the statement, like any
other error. ``cancel()`` returns ``true`` if a statement was running. Nothing
happens if it isn't, so a statement that starts later isn't canceled:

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

You can create custom functions to use in expressions with a
``CREATE FUNCTION`` statement, whose body is your function (a C program can
too, see :ref:`libvsql.h:Custom functions`, which has the same statements):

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
``EXTERNAL`` body. It must have ``LANGUAGE C`` (without a ``LANGUAGE`` it would
be ``LANGUAGE SQL``, which can't be ``EXTERNAL``, and the standard doesn't have
a language for V) and ``NO SQL``. The other characteristics, the errors and
what isn't supported are the same as for a C program (see
:ref:`libvsql.h:Custom functions`).

Unlike the builtin functions (which return ``NULL`` if any argument is
``NULL``), a custom function is always called (``CALLED ON NULL INPUT``), so it
uses ``is_null`` on the argument values to handle ``NULL`` itself, such as
``no_pennies`` returning ``NULL`` for ``NULL``. With
``RETURNS NULL ON NULL INPUT``, it isn't called when any argument is ``NULL``,
and the result is ``NULL``. An error with an SQLSTATE as
its code (``error_with_code`` with ``sqlstate_to_int``) fails the statement
with that SQLSTATE and message.

A function is identified by its name and argument types, so a function with the
same name can be registered more than once with different argument types. A
function with the same name and argument types as one that already exists (a
custom or builtin function) is an error ``42723``, even if the return type is
different, because only the arguments choose which function is called.
``create_function`` returns the function's definition (an
``ExternalFunction``), with the names and types of its parameters and its
return type.

An argument doesn't have to have exactly the type of the parameter. A number
can be passed to a wider numeric parameter (such as an ``INTEGER`` to a
``FLOAT``), and a ``DATE`` can be passed to a ``TIMESTAMP`` (or
``TIMESTAMP WITH TIME ZONE``) parameter, where it's midnight at the start of
that day (this is feature F054, "TIMESTAMP in DATE type precedence list"). A
character string can be passed to a ``CHARACTER LARGE OBJECT`` parameter, and
a binary string to a ``BINARY LARGE OBJECT`` parameter. If there's more than
one function that the arguments can be passed to, the one with the closest
parameter types is called, so a function with a ``DATE`` parameter is chosen
over one with a ``TIMESTAMP`` parameter for a ``DATE``, and one with a
``VARCHAR`` parameter over one with a ``CLOB`` parameter for a ``VARCHAR``.

A parameter can have a name before its type, such as
``no_pennies(amount DOUBLE PRECISION)``. The name is only shown by the
``PARAMETERS`` view (see :doc:`information-schema`), where it's in upper case
unless it's quoted (``"amount" FLOAT``). A parameter without a name is ``NULL``
there.

A function is called with a ``FunctionContext`` before its arguments. It has
the values that a function can know besides its arguments:

- ``current_timestamp()`` is the same value as ``CURRENT_TIMESTAMP``: when the
  statement started, which is the same for every call in the statement.
- ``clock_timestamp()`` is the time now, read from the wall clock each time
  it's called (this is what ``NOW()`` returns).
- ``statement_timestamp()`` is the same time as ``current_timestamp()`` (in
  UTC) and the time zone of the session (in minutes from UTC).
- ``current_catalog()`` and ``current_schema()`` are the same as
  ``CURRENT_CATALOG`` and ``CURRENT_SCHEMA``.
- ``in_transaction()`` is true if the statement is in a transaction started with
  ``START TRANSACTION``.
- ``version()`` is the version of vsql.

For example:

.. code-block:: v

   db.create_function('CREATE FUNCTION started() RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (ctx vsql.FunctionContext, _ []vsql.Value) !vsql.Value {
   	return vsql.new_varchar_value(ctx.current_timestamp()!.str())
   })!

A function must return a value to match the return type. The ``new_*``
functions that make a ``Value`` are in `Reading Rows`_.

See also
`examples/custom-functions.v <https://github.com/elliotchance/vsql/blob/main/examples/custom-functions.v>`_.

Virtual Tables
--------------

You can register virtual tables that have their rows provided by your own code
each time they're read (a C program can too, see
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
``CREATE VIRTUAL TABLE`` statement, which only has the name of the table and the
name and type of each column:

.. code-block:: text

   CREATE VIRTUAL TABLE <table name> ( <column name> <data type> [ , ... ] )

Anything else is an error ``42601``, including a ``CREATE TABLE``, a constraint
(such as ``NOT NULL`` or ``PRIMARY KEY``), a ``DEFAULT``, a generated or identity
column, ``LIKE`` and ``AS`` with a query. ``CREATE VIRTUAL TABLE`` isn't a
statement that can be run with ``query``, since there's no function to provide
the rows (an error ``42601``). It isn't the same as ``CREATE VIRTUAL TABLE`` in
SQLite, which has ``USING`` and a module instead of the columns.

The table is in the current schema, unless the name has a schema, which must
already exist. A virtual table can't be in ``INFORMATION_SCHEMA`` (an error
``42501``).

A virtual table can't have the same name as a table (or another virtual table),
and a table can't be created with the name of a virtual table. Both are an error
``42P07``.

A virtual table belongs to the connection that registered it. It isn't stored
in the database file, so another connection to the same file (or the same
connection after it's opened again) doesn't have it. That's also why it isn't
in the :doc:`information-schema` views, or in a dump. It can't be dropped.

When the Rows Are Read
^^^^^^^^^^^^^^^^^^^^^^

The function is called each time the table is read, which is once for each time
the table is named in a statement. So each ``SELECT`` sees the rows as they are
at that time, and a ``SELECT`` that names the table twice (such as a join of the
table with itself) calls the function twice. Nothing is kept between them,
including inside a transaction.

Each call adds rows with ``t.next_values()``. The function is called again and
again until it calls ``t.done()``, even if a call doesn't add any rows, so the
rows can be provided in batches. If the function returns an error, the
statement fails with that error.

Values and Types
^^^^^^^^^^^^^^^^

Each row must have a value for each column, in the order of the columns.
Otherwise the statement that reads the table fails with an error ``42601``,
such as:

.. code-block:: text

   virtual table PUBLIC.BAD has 2 columns, but a row has 1 value

The values are converted to the types of the columns, like an ``INSERT`` (see
:doc:`insert`), so a value that can't be converted is an error when the table is
read. For example, for an ``INTEGER`` column:

- An ``INTEGER``, ``SMALLINT`` or ``BIGINT`` value that fits is fine, and a
  ``BIGINT`` that's too large is ``22003`` (numeric value out of range).
- A ``CHARACTER VARYING`` value (even ``'12'``) is ``42846`` (cannot coerce),
  just like an ``INSERT`` of a string into an ``INTEGER`` column.

A string that's too long for a ``VARCHAR(n)`` column is ``22001`` (string data
right truncation), and a number for a string column is ``42846``. A ``NULL``
(of any type) is ``NULL``.

A virtual table doesn't have constraints (such as ``NOT NULL``, ``CHECK`` and
``PRIMARY KEY``), so the function must provide the rows the way they should be.

Queries
^^^^^^^

A virtual table can be used anywhere a table is read: joined with other tables
(including tables in the file, and other virtual tables), in a subquery, in a
view (see :doc:`create-view`), or as the source of an
``INSERT INTO ... SELECT``. A view that reads a virtual table only works on a
connection that has registered it. ``EXPLAIN`` shows it as a
``VIRTUAL_TABLE`` step:

.. code-block:: text

   Read all of virtual table PRODUCE

A virtual table can't be changed. An ``INSERT``, ``UPDATE`` or ``DELETE``, or a
``CREATE INDEX`` on it, is an error ``42P01`` (no such table).

Transactions
^^^^^^^^^^^^

A virtual table isn't part of a transaction. Its rows are read again each time,
even inside a transaction, so two reads in the same transaction can see
different rows. A ``ROLLBACK`` doesn't change it.

Extensions
----------

An extension is a bundle of SQL objects and functions that you register once,
and then install in a database:

.. code-block:: v

   db.register_extension(vsql.Extension{
   	name:    'greeting'
   	version: '1.0.0'
   	install: fn (mut ctx vsql.ExtensionContext) ! {
   		ctx.create_function('CREATE FUNCTION hello() RETURNS varchar LANGUAGE C NO SQL EXTERNAL',
   			fn (_ vsql.FunctionContext, _ []vsql.Value) !vsql.Value {
   				return vsql.new_varchar_value('hello')
   			})!
   	}
   })!

   db.query('CREATE EXTENSION greeting')!

   result := db.query('SELECT hello() AS greeting')!
   for row in result {
   	println(row.get_string('GREETING')!)
   }

Outputs:

.. code-block:: text

   hello

``register_extension`` makes an extension available on the connection. It has
the name of the extension, its version, the names of the extensions that it
requires (which must be registered first), and two functions: ``register`` and
``install`` (each can be omitted). ``register`` runs immediately, and it adds
the native functions of the extension to the connection. ``CREATE EXTENSION``
runs ``install`` one time, and keeps the extension in the database. Both get an
``ExtensionContext``, which can register functions (``create_function``) and
virtual tables (``create_virtual_table``).

The name is a regular identifier, and it is uppercase (``GREETING``), like
every name in the catalog. Registering a name twice is ``42710``, and an empty
version is ``22023``.

The native functions are not in the file (like the library of a PostgreSQL
extension, which must be on the server), so the program registers the extension
each time that it opens the database. ``CREATE EXTENSION`` installs the objects
(once), and ``VSQL.EXTENSIONS`` has a row for each registered or installed
extension, with the installed version (see :doc:`vsql-schema`). The PostgreSQL
catalogs ``pg_extension`` and ``pg_available_extensions`` have them too (see
:doc:`server`).

A later version of the extension upgrades an installed one with
``ALTER EXTENSION ... UPDATE``, which runs the upgrades in its ``upgrade``
list. See :doc:`create-extension`, :doc:`alter-extension` and
:doc:`drop-extension`.

A server registers the extensions for each client connection in
``ServerOptions.connect`` (see :doc:`server`), since each client has its own
connection.

See also
`examples/extensions.v <https://github.com/elliotchance/vsql/blob/main/examples/extensions.v>`_.

Server
------

``vsql.new_server(options)`` makes a PostgreSQL-compatible server (see
:doc:`server`) inside a V program. ``start()`` listens and serves clients until
``stop()`` is called (from another thread). ``listen()`` and ``serve()`` do the
same in two steps, so that ``address()`` and ``port()`` can be read in between,
which is useful when the port is ``0`` (the default), which uses any free port:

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

Each client is served in its own thread, with its own connection. ``stop()``
stops accepting clients, but doesn't disconnect the clients that are already
connected. The ``ServerOptions`` are:

- ``db_file``: the file that's opened for each client.
- ``host``: the address to listen on, ``127.0.0.1`` by default (only clients on
  the same machine). ``0.0.0.0`` or ``::`` accept clients from other machines.
- ``port``: the port to listen on, or ``0`` for any free port.
- ``connect``: a function that opens the connection for each client, instead of
  ``db_file``. It's given the database name that the client connected with
  (which may be empty), and the server closes the connection when the client
  disconnects.
- ``ignore_pg_set``, ``rewrite_pg_syntax`` and ``lower_case_names``: the things ``vsql server`` does for PostgreSQL
  clients, see :doc:`server`. They're all off by default.
- ``verbose``: prints every message to and from the server.

``connect`` can configure each connection, such as with a custom function. The
connections must share a ``mutex`` (see :ref:`language-v:Threads`), which the server does for
itself when it opens ``db_file``:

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
