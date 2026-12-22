.. vernacular: checked

Python
======

`vsql-python <https://github.com/elliotchance/vsql-python>`_ is a
`DB-API 2.0 (PEP 249) <https://peps.python.org/pep-0249/>`_ driver. It uses
libvsql (see :doc:`language-c`), which is compiled into the package. Thus, you
do not install other software.

The database is the path of the file, or ``:memory:``. If the file does not
exist, the driver creates it. A ``:memory:`` database exists only while the
connection is open. PEP 249 requires that autocommit is off. Thus,
``conn.commit()`` saves the changes. The README of the repository describes
transactions, parameters and the Python type of each SQL type.

.. contents::

Requirements
------------

Python 3.9 or later. There are wheels for these platforms, so pip does not
compile the package:

- macOS (ARM64 and x86-64)
- Linux with glibc or musl, such as Alpine (ARM64 and x86-64)
- Windows (ARM64 and x86-64)

On other platforms, pip builds the package from the source distribution. This
needs a C compiler.

Example
-------

Create a virtual environment and install the package from PyPI:

.. code-block:: sh

   mkdir example && cd example
   python3 -m venv .venv
   . .venv/bin/activate
   pip install vsql-python

Save this as ``main.py``:

.. code-block:: python

   import vsql

   with vsql.connect(":memory:") as conn:
       cur = conn.cursor()
       cur.execute("CREATE TABLE products (id INTEGER, name VARCHAR(50))")
       cur.executemany(
           "INSERT INTO products (id, name) VALUES (?, ?)",
           [(1, "Bolt"), (2, "Nut")],
       )
       conn.commit()

       cur.execute("SELECT id, name FROM products ORDER BY id")
       for id, name in cur.fetchall():
           print(id, name)

Then run it:

.. code-block:: sh

   python main.py

Which prints:

.. code-block:: text

   1 Bolt
   2 Nut
