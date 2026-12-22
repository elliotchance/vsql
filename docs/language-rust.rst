Rust
====

`vsql-rust <https://github.com/elliotchance/vsql-rust>`_ is the ``vsql`` crate,
with an API that follows `rusqlite <https://docs.rs/rusqlite>`_. It's built on
libvsql (see :doc:`language-c`), which is compiled into the crate, so there's
nothing else to install.

``Connection::open`` creates the database file if it doesn't exist, and
``Connection::open_in_memory`` is a database that only exists for the life of
the connection. The `documentation <https://docs.rs/vsql>`_ describes
parameters, transactions and the Rust type of each SQL type.

.. contents::

Requirements
------------

Rust 1.75 or later and a C compiler, on macOS (ARM64 and x86-64), Linux (ARM64
and x86-64) or Windows (x86-64). The first build compiles libvsql, which takes
about 30 seconds, after that it's cached by Cargo.

Example
-------

Create a project and add the crate from crates.io:

.. code-block:: sh

   cargo new example && cd example
   cargo add vsql

Replace ``src/main.rs`` with:

.. code-block:: rust

   use vsql::Connection;

   fn main() -> vsql::Result<()> {
       let conn = Connection::open_in_memory()?;
       conn.execute("CREATE TABLE products (id INTEGER, name VARCHAR(50))", ())?;
       for (id, name) in [(1, "Bolt"), (2, "Nut")] {
           conn.execute("INSERT INTO products (id, name) VALUES (?, ?)", (id, name))?;
       }

       let mut stmt = conn.prepare("SELECT id, name FROM products ORDER BY id")?;
       for row in stmt.query(())? {
           let row = row?;
           let id: i64 = row.get(0)?;
           let name: String = row.get("name")?;
           println!("{id} {name}");
       }

       Ok(())
   }

Then run it:

.. code-block:: sh

   cargo run

Which prints:

.. code-block:: text

   1 Bolt
   2 Nut
