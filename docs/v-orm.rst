.. vernacular: checked

V ORM
=====

The ``vorm`` module is a driver for V's built-in ORM (``sql db { ... }``).

.. contents::

ORM Example
-----------

.. code-block:: v

   import elliotchance.vsql.vorm

   struct Product {
   	id    int @[primary; sql: serial]
   	name  string
   	price f64
   }

   fn example() ! {
   	mut db := vorm.open('test.vsql')!

   	sql db {
   		create table Product
   	}!

   	product := Product{
   		name:  'Bagel'
   		price: 1.25
   	}
   	sql db {
   		insert product into Product
   	}!

   	cheap_products := sql db {
   		select from Product where price < 3.0 order by name
   	}!
   	println(cheap_products)
   }

``db.conn`` is the ``vsql.Connection``, so ORM statements can be mixed with SQL
in the same connection (and transaction) with ``db.conn.query()``. An existing
connection can also be used with ``vorm.new()``:

.. code-block:: v

   mut conn := vsql.open('test.vsql')!
   mut db := vorm.new(conn)

See also
`examples/orm.v <https://github.com/elliotchance/vsql/blob/main/examples/orm.v>`_.

Tables and Columns
------------------

Table and column names are always quoted, so they keep the same case as the ORM
uses (the ORM uses the struct name in lower case, unless you use
``@[table: 'name']``). Names that are reserved words in SQL, such as ``order``,
can be used. When you query an ORM table with SQL, remember to quote the names:

.. code-block:: sql

   SELECT "name", "price" FROM "product" WHERE "id" = 1

The V types are stored as:

.. list-table::
  :header-rows: 1

  * - V Type
    - SQL Type

  * - ``bool``
    - ``BOOLEAN``

  * - ``i8``, ``i16``, ``u8``
    - ``SMALLINT``

  * - ``int``, ``u16``, enums
    - ``INTEGER``

  * - ``i64``, ``u32``
    - ``BIGINT``

  * - ``u64``
    - ``NUMERIC(20)`` (since it can be larger than a ``BIGINT``)

  * - ``f32``
    - ``REAL``

  * - ``f64``
    - ``DOUBLE PRECISION``

  * - ``string``
    - ``CHARACTER VARYING(2048)``

  * - ``time.Time``
    - ``TIMESTAMP(6) WITHOUT TIME ZONE``

Fields that are not options are ``NOT NULL``. The driver converts each value to
the type of the column. Thus, the V type of a field can be different from its
SQL type, such as a ``string`` that is stored as ``NUMERIC(5,2)``.

Attributes
----------

.. list-table::
  :header-rows: 1

  * - Attribute
    - Description

  * - ``@[table: 'name']``
    - On the struct, sets the table name.

  * - ``@[sql: 'name']``
    - Sets the column name.

  * - ``@[sql: i8]``
    - Uses the SQL type of a different V type (``SMALLINT`` in this case).

  * - ``@[sql_type: 'NUMERIC(5,2)']``
    - Sets the SQL type. Do not include ``NOT NULL``. The driver adds it for
      fields that are not options.

  * - ``@[primary]``
    - Makes the field the ``PRIMARY KEY``.

  * - ``@[sql: serial]``
    - See `Serial Fields`_.

  * - ``@[unique]``
    - Adds a ``UNIQUE`` constraint for the field.

  * - ``@[unique: 'group']``
    - Adds one ``UNIQUE`` constraint for all of the fields in the group.

  * - ``@[unique_key: 'a, b']``
    - On the struct, adds a ``UNIQUE`` constraint for the fields.

  * - ``@[references]``
    - Adds a ``REFERENCES`` constraint. A field named ``parent_id`` references
      the ``id`` of the ``parent`` table. Use ``@[references: 'table']`` or
      ``@[references: 'table(field)']`` to name the table or field. The
      referenced table must be created first.

  * - ``@[index]``
    - Adds the field to the table's index, see `Indexes`_.

  * - ``@[index: 'a, b']``
    - On the struct, adds the columns to the table's index, see `Indexes`_.

  * - ``@[default: 7]``
    - Sets the column default. The value is SQL, so it must be a literal,
      ``NULL``, or one of the values that vsql permits for a default, such as
      ``CURRENT_TIMESTAMP``. Put a string in backticks (``@[default:
      '`none`']``).

  * - ``@[skip]`` or ``@[sql: '-']``
    - The field is not stored.

  * - ``@[comment: 'text']``
    - Sets the comment of the table (on the struct), or of the column (on a
      field), see :doc:`comment`. A field that is not stored does not get a
      comment.

Indexes
-------

When the driver creates the table, it puts some columns in one index called
``"idx_<table>"`` (see :doc:`create-index`). These are the fields with
``@[index]``, and the columns of ``@[index: 'a, b']`` on the struct. The
columns are in the order that you name them, with the columns of the struct
first. This is the same index that V's ORM
creates for PostgreSQL and SQLite. The index is dropped with the table.

Serial Fields
-------------

When the driver creates the table, each ``@[sql: serial]`` field gets a
sequence called ``"<table>_<field>_seq"``. If you insert a row with zero in the
field, the row gets the next value of the sequence. The sequence is dropped
with the table. The field is not an identity column (see
:ref:`create-table:Identity Columns`). The ORM gets the next value itself, so
that it knows the value of each row that it inserts.

Where
-----

A ``where`` can use ``==``, ``!=``, ``<``, ``<=``, ``>``, ``>=``, ``like``,
``ilike``, ``in``, ``!in``, ``is none`` and ``!is none``, combined with ``&&``,
``||`` and parentheses:

.. code-block:: v

   products := sql db {
   	select from Product where (price < 3.0 || name like 'Ice%') && id != 1
   }!

   ids := [1, 3]
   others := sql db {
   	select from Product where name ilike 'ice%' && id !in ids
   }!

``ilike`` is ``ILIKE``, which is not standard SQL (see :ref:`expressions:ILIKE`).

Transactions
------------

``orm_begin()``, ``orm_commit()`` and ``orm_rollback()`` use ``START
TRANSACTION``, ``COMMIT`` and ``ROLLBACK``. ``orm_savepoint()``,
``orm_rollback_to()`` and ``orm_release_savepoint()`` use :doc:`savepoint`, which
is how nested transactions work.
