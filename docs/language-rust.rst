.. vernacular: checked

Rust
====

`vsql-rust <https://github.com/elliotchance/vsql-rust>`_ is the ``vsql`` crate,
with an API that follows `rusqlite <https://docs.rs/rusqlite>`_. It uses libvsql
(see :doc:`language-c`), which is compiled into the crate. Thus, you do not
install other software.

``Connection::open`` creates the database file if it does not exist.
``Connection::open_in_memory`` gives a database that exists only while the
connection is open. The `documentation <https://docs.rs/vsql>`_ describes
parameters, transactions and the Rust type of each SQL type.

.. contents::

Requirements
------------

- Rust 1.75 or later, and a C compiler.
- macOS, Linux (glibc or musl) or Windows, on ARM64 or x86-64. On Windows, the
  MSVC target works on the two architectures, and the GNU target works on
  x86-64.

The first build compiles libvsql, which takes approximately 30 seconds. After
that, Cargo keeps it in its cache.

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
