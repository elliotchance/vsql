.. vernacular: checked

CREATE TABLE
============

``CREATE TABLE`` creates a table.

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ TEMPORARY ] TABLE [ IF NOT EXISTS ] <table_name> ( <element> , ... )

  CREATE [ TEMPORARY ] TABLE [ IF NOT EXISTS ] <table_name> [ ( <column_name> , ... ) ]
    AS ( <query> ) WITH [ NO ] DATA

  <element> ::= <column_name> <data_type> [ DEFAULT <default> | <identity> | <generated> ]
                [ [ CONSTRAINT <constraint_name> ] <column_constraint>
                  [ <characteristics> ] ... ]
              | <column_name> <generated>
                [ [ CONSTRAINT <constraint_name> ] <column_constraint>
                  [ <characteristics> ] ... ]
              | [ CONSTRAINT <constraint_name> ] <table_constraint>
                [ <characteristics> ]
              | LIKE <table_name> [ <like_option> ... ]

  <like_option> ::= { INCLUDING | EXCLUDING } { IDENTITY | DEFAULTS | GENERATED }

  <table_constraint> ::= PRIMARY KEY ( <column_name> , ... )
                       | UNIQUE [ NULLS [ NOT ] DISTINCT ] ( <column_name> , ... )
                       | FOREIGN KEY ( <column_name> , ... ) <references>
                       | CHECK ( <condition> )

  <default> ::= <literal>
              | CURRENT_DATE | CURRENT_TIME | CURRENT_TIMESTAMP
              | LOCALTIME | LOCALTIMESTAMP
              | CURRENT_CATALOG | CURRENT_SCHEMA
              | NULL

  <identity> ::= GENERATED { ALWAYS | BY DEFAULT } AS IDENTITY
                 [ ( <sequence_option> ... ) ]

  <generated> ::= GENERATED ALWAYS AS ( <expr> )

  <sequence_option> ::= START WITH <value>
                      | INCREMENT BY <value>
                      | MINVALUE <value> | NO MINVALUE
                      | MAXVALUE <value> | NO MAXVALUE
                      | CYCLE | NO CYCLE

  <column_constraint> ::= NOT NULL
                        | PRIMARY KEY
                        | UNIQUE
                        | <references>
                        | CHECK ( <condition> )

  <references> ::= REFERENCES <table_name> [ ( <column_name> , ... ) ]
                   [ MATCH { SIMPLE | FULL | PARTIAL } ]
                   [ ON UPDATE <referential_action> ]
                   [ ON DELETE <referential_action> ]

  <referential_action> ::= CASCADE | SET NULL | SET DEFAULT | RESTRICT | NO ACTION

  <characteristics> ::= [ NOT ] DEFERRABLE [ INITIALLY { DEFERRED | IMMEDIATE } ]
                      | INITIALLY { DEFERRED | IMMEDIATE } [ [ NOT ] DEFERRABLE ]

The names of the table, columns and constraints are identifiers (see
:doc:`identifiers`). Each ``<data_type>`` is one of the :doc:`data-types`. A
table can have a maximum of 1600 columns (see :doc:`limitations`).

A column can contain ``NULL`` (see :doc:`null`), unless it is ``NOT NULL``.

IF NOT EXISTS
-------------

With ``IF NOT EXISTS``, a table with the same name in the same schema does not
cause an error. Nothing changes, and the result is ``CREATE TABLE 0``. The
table that exists keeps its definition and rows. vsql does not compare the new
definition with it, and it checks only the syntax of the new definition. If the
table does not exist, the statement is the same as ``CREATE TABLE``, and the
result is ``CREATE TABLE 1``. A schema that does not exist is still an error.

``IF NOT EXISTS`` is a vsql extension, not standard SQL. The SQL flagger flags
it with ``V103-01`` (see :doc:`sql-flagging`). vsql does not keep it, so it is
not in the output of ``vsql out`` (see :doc:`cli`) or in the
``INFORMATION_SCHEMA``.

.. code-block:: sql

  CREATE TABLE IF NOT EXISTS products (title VARCHAR(100));
  CREATE TABLE IF NOT EXISTS products (price FLOAT);
  -- msg: CREATE TABLE 1
  -- msg: CREATE TABLE 0

CREATE TEMPORARY TABLE
----------------------

``CREATE TEMPORARY TABLE`` creates a table that only this connection can use.
vsql drops the table when the connection closes.

.. code-block:: sql

  CREATE TEMPORARY TABLE tmp_songs (title VARCHAR(100));
  INSERT INTO tmp_songs VALUES ('Yesterday');

  SELECT * FROM tmp_songs;
  -- TITLE: Yesterday

- The table is in a schema, the same as a different table. The schema cannot have
  a permanent table or view with the same name (``42P07``). No connection can
  create one while the temporary table exists. Thus, use a name that no permanent
  table will have (see :ref:`catalogs-and-schemas:Temporary Objects`).
- The table and its rows are always in memory, also when the database is a file.
  vsql does not write them to a file. Thus, all of the rows must fit in the
  memory of the computer.
- Transactions include the table. A ``ROLLBACK`` undoes the changes to its rows,
  and also the ``CREATE TEMPORARY TABLE``. A ``COMMIT`` keeps the rows.
- A ``READ ONLY`` transaction cannot create or change the table.
- The table can have constraints, indexes, an identity column and generated
  columns. A ``FOREIGN KEY`` cannot be between a temporary table and a permanent
  table (``0A000``).
- A permanent view or function cannot use the table, because other connections can
  use the view or function.
- ``vsql out`` does not include the table.

``CREATE TEMPORARY TABLE`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V103-04`` (see :doc:`sql-flagging`). The standard has
``GLOBAL TEMPORARY`` and ``LOCAL TEMPORARY``, which vsql does not support. For
these, the definition of the table is in the schema for all connections, and
only the rows are temporary.

CREATE TABLE AS
---------------

``CREATE TABLE ... AS`` creates a table with the columns of a query. Each
column has the name and type of the column of the query. A column is
``NOT NULL`` when the column of the query cannot be ``NULL`` (such as a column
of a table that is ``NOT NULL``). vsql does not copy other properties. Thus,
the new table has no defaults, identity columns, generated columns or
constraints.

``WITH DATA`` also inserts the rows of the query, the same as an :doc:`insert`
of the query. This includes the ``02000`` warning when there are no rows.
``WITH NO DATA`` only creates the table.

.. code-block:: sql

  CREATE TABLE products (title VARCHAR(100) NOT NULL, price FLOAT);
  INSERT INTO products (title, price) VALUES ('Box', 1.5), ('Bag', 2.25);
  CREATE TABLE cheap AS (SELECT title FROM products WHERE price < 2) WITH DATA;
  SELECT * FROM cheap;
  -- TITLE: Box

A list of column names after the table name gives the names of the columns. It
must have one name for each column of the query. Without the list, each column
of the query must have its own name (a column reference, or an ``AS``), and the
names must be different. If not, the error is ``42601``:

.. code-block:: sql

  CREATE TABLE totals AS (SELECT COUNT(*) FROM products) WITH DATA;
  -- error 42601: syntax error: column 1 of the query needs a name, or a column name list is needed

  CREATE TABLE totals (n) AS (SELECT COUNT(*) FROM products) WITH DATA;
  -- msg: CREATE TABLE 1

The query cannot use the new table, because the table does not exist yet.

In the standard, the query must be in parentheses, and it must have
``WITH DATA`` or ``WITH NO DATA``. Like other databases, vsql also accepts:

.. list-table::
  :header-rows: 1

  * - Extension
    - Flag

  * - The query without parentheses.
    - ``V103-02``

  * - No ``WITH DATA`` (the same as ``WITH DATA``).
    - ``V103-03``

See :doc:`sql-flagging`.

.. code-block:: sql

  CREATE TABLE cheap AS SELECT title FROM products WHERE price < 2;

A ``WITH`` immediately after a ``TIME`` or ``TIMESTAMP`` type is always the
start of ``WITH TIME ZONE``. Thus, if a query ends with one of these types
(such as ``x::TIME``), put the query in parentheses before ``WITH DATA``.

LIKE
----

``LIKE`` copies the columns of a different table, in that position among the
other columns. Each column has the same name and type. A column is
``NOT NULL`` if it is ``NOT NULL`` (or in the ``PRIMARY KEY``) of the other
table. vsql does not copy defaults, identity columns, generated columns,
constraints or rows. The new table can have its own constraints on the columns.

.. code-block:: sql

  CREATE TABLE products (id INT PRIMARY KEY, title VARCHAR(100));
  CREATE TABLE archived_products (LIKE products, archived_at TIMESTAMP);

The table can be in any schema. It can also be a view of the
``INFORMATION_SCHEMA``. A column that vsql copies cannot have the same name as
a different column of the new table (``42601``).

The options copy more of each column. You can use each option only one time.

.. list-table::
  :header-rows: 1

  * - Option
    - What it copies

  * - ``INCLUDING IDENTITY``
    - An identity column, with the options of its sequence (such as
      ``START WITH`` and ``INCREMENT BY``). The sequence of the new table
      starts again from its ``START WITH``.

  * - ``INCLUDING DEFAULTS``
    - The ``DEFAULT`` of each column.

  * - ``INCLUDING GENERATED``
    - The expression of each generated column. The expression then uses the
      columns of the new table.

``EXCLUDING`` (the default) does not copy it. A view of the
``INFORMATION_SCHEMA`` cannot have options.

.. code-block:: sql

  CREATE TABLE orders (
    id INT GENERATED ALWAYS AS IDENTITY,
    qty INT DEFAULT 1,
    total INT GENERATED ALWAYS AS (qty * 10)
  );
  CREATE TABLE orders_copy (LIKE orders INCLUDING IDENTITY INCLUDING DEFAULTS INCLUDING GENERATED);

Defaults
--------

vsql uses the ``DEFAULT`` of a column in two cases. The first case is an
:doc:`insert` that does not have the column. The second case is the value
``DEFAULT`` in an :doc:`insert` or :doc:`update`. A column without a
``DEFAULT`` has a default of ``NULL``. The ``DEFAULT`` must be before the
constraints, such as ``id INTEGER DEFAULT 0 NOT NULL``.

The default is a literal, a datetime function, ``CURRENT_CATALOG``,
``CURRENT_SCHEMA`` or ``NULL``. vsql calculates a datetime function each time
that it uses the default. The default cannot be an expression, such as
``1 + 2``.

The default must agree with the type of the column. If not, the error is
``42601``:

.. list-table::
  :header-rows: 1

  * - Column
    - Rule for the default

  * - All types
    - The default must be the same kind of value as the column (a number, text,
      a boolean, or a date or time). vsql does not convert it, thus a number
      column cannot have ``DEFAULT '12'``.

  * - Text
    - The default cannot be longer than the column.

  * - Exact number (such as ``INTEGER`` or ``NUMERIC``)
    - The default cannot be approximate (such as ``1e2``). It also cannot lose
      digits, such as ``1.5`` for an ``INTEGER`` or ``100000`` for a
      ``SMALLINT``.

  * - Date or time
    - The default must have the same fields (``DATE``, ``TIME`` or
      ``TIMESTAMP``). A column ``WITH TIME ZONE`` cannot have a literal default
      without a time zone.

  * - Not text
    - The default cannot be ``CURRENT_CATALOG`` or ``CURRENT_SCHEMA``.

Identity Columns
----------------

An identity column has its own sequence (see :doc:`create-sequence`). It gets
the next value of the sequence in the same cases as a ``DEFAULT`` (see
`Defaults`_). A table can have
only one identity column (``42601``). An identity column is ``NOT NULL``.

``GENERATED ALWAYS`` accepts only ``DEFAULT``. A different value causes
``428C9``. ``GENERATED BY DEFAULT`` accepts other values. These values do not
change the sequence, thus a value from the sequence can be the same as one of
them.

The column must be a ``SMALLINT``, ``INTEGER``, ``BIGINT``, or a ``NUMERIC``
or ``DECIMAL`` with a scale of 0 (``42601``). The options are the same as those
of :doc:`create-sequence`, but the values must fit in the type of the column.
Without a ``MINVALUE`` and a ``MAXVALUE``, the values are from 1 to the largest
value of the type. If the ``INCREMENT BY`` is negative, they are from the
smallest value of the type to -1. Thus, the first value is 1 (or -1), unless
there is a ``START WITH``.

Like a sequence, vsql does not use a value again. This is also true when the
statement fails or when the transaction rolls back. You can change the
sequence with :doc:`alter-table`.

.. code-block:: sql

  CREATE TABLE orders (
    id INTEGER GENERATED ALWAYS AS IDENTITY (START WITH 100),
    item VARCHAR(20)
  );
  INSERT INTO orders (item) VALUES ('apple'), ('banana');
  SELECT * FROM orders;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- ID: 100 ITEM: apple
  -- ID: 101 ITEM: banana

Generated Columns
-----------------

The value of a generated column is always the result of its expression for the
row. vsql sets it when it inserts a row, and again when it updates a row. Thus,
an :doc:`insert` or :doc:`update` can give it only the value ``DEFAULT``
(a different value causes ``428C9``). Without a data type, the column has the
type of the expression. With a data type, vsql converts the result to the data
type of the column, the same as a value in an :doc:`insert`.

The expression can use only the other columns of the table that are not
generated columns. It cannot contain these items (``42601``):

- A subquery, an aggregate function, a parameter or ``NEXT VALUE FOR``.
- An item that possibly does not give the same result each time, such as
  ``CURRENT_TIMESTAMP``.

A generated column can have constraints. vsql checks them with the value of
the column.

.. code-block:: sql

  CREATE TABLE products (
    price NUMERIC(10, 2),
    quantity INTEGER,
    total NUMERIC(12, 2) GENERATED ALWAYS AS (price * quantity)
  );
  INSERT INTO products (price, quantity) VALUES (1.25, 4);
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- PRICE: 1.25 QUANTITY: 4 TOTAL: 5.00

Primary Keys
------------

The ``PRIMARY KEY`` has one or more columns, of any type. Each column can be in
the ``PRIMARY KEY`` only one time.

You can also write a ``PRIMARY KEY`` of one column on the column. Thus,
``id INTEGER PRIMARY KEY`` is the same as ``id INTEGER, PRIMARY KEY (id)``. A
table can have only one ``PRIMARY KEY``.

The ``PRIMARY KEY`` prevents two rows with the same values (``23505``). Values
that are equal are the same. Examples are ``1.5`` and ``1.50``, ``'a'`` and
``'a '``, and two times with a time zone that are the same in UTC. vsql keeps
the rows in the order of the ``PRIMARY KEY``. Thus, a ``WHERE`` that compares
its columns with a value reads only the rows in that range (see
:doc:`explain`). Examples are ``id = 3`` and ``id BETWEEN 10 AND 20``.

A ``PRIMARY KEY`` cannot contain ``NULL``. Thus, all of the columns of the
``PRIMARY KEY`` are ``NOT NULL``, also when their definition does not have
``NOT NULL``.

Unique Constraints
------------------

A ``UNIQUE`` constraint prevents two rows with the same values in its columns
(``23505``), like a ``PRIMARY KEY``. Values that are equal are the same in the
same way. A row with a ``NULL`` in one of the columns never conflicts. Thus, a
``UNIQUE`` column can have any number of ``NULL`` values. This is
``NULLS DISTINCT``. When a constraint does not have ``NULLS DISTINCT`` or
``NULLS NOT DISTINCT``, the SQL standard lets each database select the
behavior.

With ``NULLS NOT DISTINCT``, a ``NULL`` is the same as a different ``NULL``.
Thus, two rows conflict when they have the same values and ``NULL`` in the same
columns (also when all of the values are ``NULL``). ``NULLS DISTINCT`` is the
same as no ``NULLS`` clause. A ``PRIMARY KEY`` cannot have a ``NULLS`` clause,
because its columns cannot be ``NULL``.

You can also write a ``UNIQUE`` of one column on the column. Thus,
``code INTEGER UNIQUE`` is the same as ``code INTEGER, UNIQUE (code)``. A table
can have any number of ``UNIQUE`` constraints. But each ``UNIQUE`` constraint
(and the ``PRIMARY KEY``) must have a different set of columns. Each column can
be in a ``UNIQUE`` only one time.

vsql checks the constraints after it changes all of the rows of an
:doc:`insert` or :doc:`update`. Thus, ``UPDATE t SET code = code + 1`` works. If
a row conflicts, vsql changes none of the rows. Each ``UNIQUE`` constraint has
its own index with the same name. Thus, to check the constraint, vsql reads
only the rows with the same values (see :doc:`create-index`).

Foreign Keys
------------

A ``FOREIGN KEY`` constraint (also known as a referential constraint) is a
reference from each row to a row of a different table, the referenced table.
The values of its columns must be the same as the values of the referenced
columns of a row of the referenced table. If not, the error is ``23503``. A row
with a ``NULL`` in one of the columns does not have to reference a row.

.. code-block:: sql

  CREATE TABLE categories (category_id INTEGER PRIMARY KEY);
  CREATE TABLE products (
      product_id INTEGER PRIMARY KEY,
      category_id INTEGER REFERENCES categories
  );
  INSERT INTO categories (category_id) VALUES (1);
  INSERT INTO products (product_id, category_id) VALUES (1, 1);
  INSERT INTO products (product_id, category_id) VALUES (2, 2);
  -- msg: CREATE TABLE 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: INSERT 1
  -- error 23503: violates foreign key constraint: FOREIGN KEY (CATEGORY_ID) REFERENCES ":memory:".PUBLIC.CATEGORIES (CATEGORY_ID) on ":memory:".PUBLIC.PRODUCTS

You can also write a ``FOREIGN KEY`` of one column on the column. Thus,
``category_id INTEGER REFERENCES categories`` is the same as
``category_id INTEGER, FOREIGN KEY (category_id) REFERENCES categories``. A
table can have any number of ``FOREIGN KEY`` constraints.

The referenced columns are the ``PRIMARY KEY`` of the referenced table, unless
the statement has a list of columns after the table name. Then, the list must
have the columns of the ``PRIMARY KEY`` or of a ``UNIQUE`` constraint of the
referenced table, in any order (``42830``). Each column of the ``FOREIGN KEY``
agrees with the referenced column in the same position. Thus,
``FOREIGN KEY (a, b) REFERENCES t (x, y)`` means that ``a`` must be the same as
``x``, and ``b`` the same as ``y``.

The types of the two columns must be compatible (``42804``). They are
compatible when both are integers (``SMALLINT``, ``INTEGER`` or ``BIGINT``),
both are ``REAL`` or ``DOUBLE PRECISION``, both are ``NUMERIC`` or
``DECIMAL``, or both are ``CHARACTER`` or ``CHARACTER VARYING``. Other types
must be the same type. vsql compares the values like a ``PRIMARY KEY``.

The referenced table must exist, and it must be in the same catalog. It can be
the table that the statement creates (such as an ``employees`` table where each
employee references the manager).

You cannot delete a row that is referenced, or change its referenced columns
(``23503``). vsql checks a ``FOREIGN KEY`` after it changes all of the rows of
an :doc:`insert`, :doc:`update` or :doc:`delete`. Thus, a statement can delete
a row and the rows that reference it. It can also insert a row and a row that
references it. If a row violates the constraint, vsql changes none of the rows.

``MATCH`` after the referenced table tells which rows must reference a row when
some of the columns of a ``FOREIGN KEY`` are ``NULL``:

.. list-table::
  :header-rows: 1

  * - ``MATCH``
    - Rows that do not have to reference a row

  * - ``SIMPLE`` (the default)
    - A row with a ``NULL`` in one or more of the columns.

  * - ``FULL``
    - A row with ``NULL`` in all of the columns. A row with ``NULL`` in only
      some of the columns causes ``23503``.

  * - ``PARTIAL``
    - A row with ``NULL`` in all of the columns. The other rows must reference
      a row that has the same values in the columns that are not ``NULL``.

With ``MATCH PARTIAL``, the referenced row can have a ``NULL`` in the other
columns. A row can reference more than one row. You can delete or change a
referenced row only if each of its rows still references a different row. To
find a row with a ``NULL``, vsql reads all of the rows of the referenced table.
Thus, it is slower. Also, a different transaction that changes a row of one of
the two tables at the same time causes ``40001``.

.. code-block:: sql

  CREATE TABLE rooms (building VARCHAR(10), room INTEGER, UNIQUE (building, room));
  CREATE TABLE bookings (
      building VARCHAR(10),
      room INTEGER,
      FOREIGN KEY (building, room) REFERENCES rooms (building, room) MATCH FULL
  );

``ON DELETE`` tells what occurs to the rows that reference a row when you
delete that row. ``ON UPDATE`` tells what occurs to the rows that reference a
row when an :doc:`update` changes its referenced columns. They can be in
either order:

.. list-table::
  :header-rows: 1

  * - Action
    - What occurs to the rows that reference the row

  * - ``NO ACTION`` (the default)
    - The statement causes ``23503`` (see above).

  * - ``RESTRICT``
    - The statement causes ``23001`` immediately (see below).

  * - ``CASCADE``
    - ``ON DELETE`` deletes the rows. ``ON UPDATE`` changes their columns of
      the ``FOREIGN KEY`` to the new values of the referenced columns. Other
      rows can reference these rows, thus the action can also delete or change
      those rows, and continue.

  * - ``SET NULL``
    - vsql sets each column of the ``FOREIGN KEY`` to ``NULL``.

  * - ``SET DEFAULT``
    - vsql sets each column of the ``FOREIGN KEY`` to its ``DEFAULT`` (or to
      ``NULL`` when it has no ``DEFAULT``).

``RESTRICT`` causes the error when vsql finds the first row that references
the row. This occurs before the other actions, also when the ``FOREIGN KEY`` is
deferred (see `Deferrable Constraints`_). The rows that reference the row are
the rows from before the statement. Thus, the error also occurs when the same
statement (or an action) deletes or changes those rows. An example is
``DELETE FROM emp`` when ``emp`` references itself.

``ON UPDATE`` changes only the columns that agree with the referenced columns
that the statement changed. But ``ON UPDATE SET NULL`` with ``MATCH FULL``
sets all of the columns to ``NULL``. With ``MATCH PARTIAL``, the actions change
only the rows that do not reference a different row. Also, ``ON UPDATE`` never
changes a column that is ``NULL``.

.. code-block:: sql

  CREATE TABLE orders (order_id INTEGER PRIMARY KEY);
  CREATE TABLE order_lines (
      order_id INTEGER REFERENCES orders ON DELETE CASCADE,
      line_number INTEGER
  );
  INSERT INTO orders (order_id) VALUES (1), (2);
  INSERT INTO order_lines (order_id, line_number) VALUES (1, 1), (1, 2), (2, 1);

  DELETE FROM orders WHERE order_id = 1;
  SELECT * FROM order_lines;
  -- ORDER_ID: 2 LINE_NUMBER: 1

  CREATE TABLE customers (customer_code VARCHAR(10) PRIMARY KEY);
  CREATE TABLE invoices (
      invoice_id INTEGER PRIMARY KEY,
      customer_code VARCHAR(10) REFERENCES customers ON UPDATE CASCADE
  );
  INSERT INTO customers (customer_code) VALUES ('ACME');
  INSERT INTO invoices (invoice_id, customer_code) VALUES (1, 'ACME');

  UPDATE customers SET customer_code = 'ACME2';
  SELECT * FROM invoices;
  -- INVOICE_ID: 1 CUSTOMER_CODE: ACME2

A row that ``SET NULL`` or ``SET DEFAULT`` changes must still satisfy all of
the constraints of its table. This includes the ``FOREIGN KEY`` itself. Thus,
``SET DEFAULT`` causes ``23503`` if the default does not reference a row. The
same is true for a row that ``ON UPDATE CASCADE`` changes. These changes are
part of the :doc:`delete` or :doc:`update`. Thus, if one of them fails, vsql
deletes or changes no rows.

The actions of one statement cannot change a column of a row to two different
values. They also cannot change and delete the same row (for example, when a
row has two foreign keys with different actions that both apply). This causes
``27000``. Thus, even a cycle of ``ON UPDATE CASCADE`` keys always ends.

You can drop a table that is referenced only with ``CASCADE``. This also drops
the ``FOREIGN KEY`` constraints that reference it (see :doc:`drop-table`).

A new row finds the row that it references with the ``PRIMARY KEY`` or with the
index of the ``UNIQUE`` constraint. Thus, vsql does not read all of the rows of
a table. A statement can delete or update a referenced row. To find the rows
that reference it, a ``FOREIGN KEY`` uses an index on its columns, if there is
one. If
not, vsql reads all of the rows of the table. See :doc:`create-index`.

Check Constraints
-----------------

A ``CHECK`` constraint is a condition that each row of the table must satisfy.
vsql checks it for each row of an :doc:`insert` or :doc:`update`, after it
converts the values to the types of the columns (and uses the defaults). A row
that makes the condition ``FALSE`` causes ``23514``, and vsql changes none of
the rows of the statement. Only ``FALSE`` violates the condition. Thus,
``CHECK (price > 0)`` accepts a ``NULL`` price. To prevent this, add
``NOT NULL``.

A ``CHECK`` on the table can use all of the columns of the table, such as
``CHECK (low <= high)``. A ``CHECK`` on a column can use only that column. A
table can have any number of ``CHECK`` constraints. vsql checks them in the
order of their definitions.

The condition must always give the same result for the same row. Thus, it
cannot contain these items (``42601``):

- An aggregate function (such as ``COUNT(*)``), ``NEXT VALUE FOR`` or a
  parameter.
- ``CURRENT_DATE``, ``CURRENT_TIME``, ``CURRENT_TIMESTAMP``, ``LOCALTIME``,
  ``LOCALTIMESTAMP``, ``CURRENT_CATALOG`` or ``CURRENT_SCHEMA``.
- A function that is not ``DETERMINISTIC`` (see :doc:`create-function`).
- An item that uses the time zone of the session:

  - A comparison of a date or time without a time zone with one that has a
    time zone.
  - A ``CAST`` to a type ``WITH TIME ZONE`` from one without a time zone.
  - A ``CAST`` from a ``TIME`` to a ``TIMESTAMP`` (which uses
    ``CURRENT_DATE``).

A condition that is not a ``BOOLEAN`` causes ``42804``.

Constraint Names
----------------

Each constraint has a name. You use the name to drop the constraint (see
:doc:`alter-table`), and the name is in the :doc:`information-schema`. To give
a name to a constraint, put ``CONSTRAINT <constraint_name>`` before it, on a
column or on the table:

.. code-block:: sql

  CREATE TABLE products (
      id INTEGER CONSTRAINT products_pk PRIMARY KEY,
      price INTEGER CONSTRAINT price_not_null NOT NULL,
      CONSTRAINT positive_price CHECK (price > 0)
  );

A constraint without a name gets a name from its table:

.. list-table::
  :header-rows: 1

  * - Constraint
    - Name

  * - ``PRIMARY KEY``
    - ``<table>_PRIMARY_KEY``

  * - ``NOT NULL``
    - ``<table>_NOT_NULL_<n>``

  * - ``UNIQUE``
    - ``<table>_UNIQUE_<n>``

  * - ``FOREIGN KEY``
    - ``<table>_FOREIGN_KEY_<n>``

  * - ``CHECK``
    - ``<table>_CHECK_<n>``

``n`` is the first number (from 1) that gives a name that the schema does not
already have. For example, the ``CHECK`` constraints of
``CREATE TABLE t (a INT CHECK (a > 0), b INT CHECK (b > 0))`` are
``T_CHECK_1`` and ``T_CHECK_2``. For a ``NOT NULL``, ``n`` starts at the
position of its column. A second ``PRIMARY KEY`` name is
``<table>_PRIMARY_KEY_2``. A constraint keeps its name when you add or drop
other constraints. A constraint that you add after you drop a different
constraint can get the name of the dropped constraint.

The names of the constraints must be unique in the schema (``42710``), but
different schemas can have the same name. A name can have the schema of the
table before it, such as ``CONSTRAINT s.positive_price``, but not a different
schema (``42601``). A column can have only one named ``NOT NULL``.

Deferrable Constraints
----------------------

vsql checks a constraint at the end of each statement that changes a table,
unless the constraint is ``DEFERRABLE`` and deferred. Then vsql checks it only
at the ``COMMIT`` (see :doc:`commit`), or when :doc:`set-constraints` makes it
immediate again. Thus, a transaction can break the constraint for a short
time, such as to insert a row before the row that it references.

.. list-table::
  :header-rows: 1

  * - Characteristics
    - When vsql checks the constraint

  * - ``INITIALLY DEFERRED`` (also ``DEFERRABLE``)
    - At the end of the transaction. The constraint is deferred at the start of
      each transaction.

  * - ``DEFERRABLE`` or ``DEFERRABLE INITIALLY IMMEDIATE``
    - Immediately, unless :doc:`set-constraints` makes it deferred.

  * - ``NOT DEFERRABLE``, ``INITIALLY IMMEDIATE``, or no characteristics
    - Always immediately.

Outside of a transaction, each statement is its own transaction. Thus, vsql
checks a deferred constraint when the statement finishes. You can defer all
kinds of constraints. The referential actions of a ``FOREIGN KEY``
(such as ``ON DELETE CASCADE``) are never deferred.

A ``DEFERRABLE PRIMARY KEY`` operates like a ``UNIQUE``. vsql keeps the rows
in the order that it inserted them (not in the order of the ``PRIMARY KEY``).
Thus, to find a row with its ``PRIMARY KEY``, vsql uses the index of the
constraint. The columns are still ``NOT NULL`` immediately. A ``FOREIGN KEY``
cannot reference a ``DEFERRABLE PRIMARY KEY`` (``42830``).

A column with a ``DEFERRABLE NOT NULL`` is nullable (see ``IS_NULLABLE`` in
:doc:`information-schema`). vsql checks the ``NOT NULL`` like a ``CHECK``, but
the error is still ``23502``.

vsql checks a deferred constraint on all of the rows of its table, not only on
the rows that changed. ``NOT ENFORCED`` is not supported.

.. code-block:: sql

  CREATE TABLE parent (id INT PRIMARY KEY);
  CREATE TABLE child (
    parent_id INT REFERENCES parent INITIALLY DEFERRED
  );

  START TRANSACTION;
  INSERT INTO child (parent_id) VALUES (1);
  INSERT INTO parent (id) VALUES (1);
  COMMIT;

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``23001``
    - A ``RESTRICT`` action found a row that references the row.

  * - ``23502``
    - A column that is ``NOT NULL`` gets ``NULL``.

  * - ``23503``
    - A row violates a ``FOREIGN KEY``.

  * - ``23505``
    - A row violates a ``PRIMARY KEY`` or a ``UNIQUE`` constraint.

  * - ``23514``
    - A row violates a ``CHECK`` constraint.

  * - ``27000``
    - The actions of a statement change a row two times.

  * - ``3F000``
    - The schema does not exist.

  * - ``40001``
    - A ``MATCH PARTIAL`` key and a different transaction change the tables at
      the same time.

  * - ``428C9``
    - A statement gives a value to a ``GENERATED ALWAYS`` column.

  * - ``42601``
    - The definition is not valid (see each section).

  * - ``42710``
    - A constraint with the same name is in the schema.

  * - ``42804``
    - The types of a ``FOREIGN KEY`` are not compatible, or a ``CHECK`` is not
      a ``BOOLEAN``.

  * - ``42830``
    - The referenced columns are not a ``PRIMARY KEY`` or ``UNIQUE`` (that is
      not ``DEFERRABLE``).

  * - ``42P07``
    - A table with the same name is in the schema (without
      ``IF NOT EXISTS``). Or, a different connection has a temporary table with
      the name of a new permanent table.

Examples
--------

.. code-block:: sql

  CREATE TABLE products (
      product_id INTEGER NOT NULL,
      title CHARACTER VARYING(100),
      price NUMERIC(10, 2),
      PRIMARY KEY (product_id)
  );

  CREATE TABLE categories (
      category_id INTEGER PRIMARY KEY,
      name CHARACTER VARYING(100) NOT NULL UNIQUE
  );

  CREATE TABLE orders (
      order_id INTEGER PRIMARY KEY,
      product_id INTEGER NOT NULL REFERENCES products,
      quantity INTEGER DEFAULT 1 NOT NULL CHECK (quantity > 0),
      created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
  );

  CREATE TABLE discounts (
      min_quantity INTEGER,
      max_quantity INTEGER,
      CHECK (min_quantity <= max_quantity)
  );

See Also
--------

- :doc:`alter-table`
- :doc:`drop-table`
- :doc:`insert`
- :doc:`set-constraints`
