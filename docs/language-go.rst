.. vernacular: checked

Go
==

`vsql-go <https://github.com/elliotchance/vsql-go>`_ is a driver for the
`database/sql <https://pkg.go.dev/database/sql>`_ package of Go. It uses libvsql
(see :doc:`language-c`), which cgo compiles into the package. Thus, you do not
install other software.

The data source name is the path of the database file, or ``:memory:``. If the
file does not exist, the driver creates it. A ``:memory:`` database exists only
while the connection is open. The
`package documentation <https://pkg.go.dev/github.com/elliotchance/vsql-go/vsql>`_
describes transactions, parameters and the Go type of each SQL type.

.. contents::

Requirements
------------

- Go 1.22 or later.
- cgo, with a C compiler. cgo is on (``CGO_ENABLED=1``) by default when you
  build for the same OS.
- macOS, Linux or Windows, on ARM64 or x86-64.

The first build compiles libvsql, which takes approximately 20 seconds. After
that, Go keeps it in its cache.

Example
-------

Create a module and add the package:

.. code-block:: sh

   mkdir example && cd example
   go mod init example
   go get github.com/elliotchance/vsql-go/vsql

Save this as ``main.go``:

.. code-block:: go

   package main

   import (
   	"database/sql"
   	"fmt"
   	"log"

   	_ "github.com/elliotchance/vsql-go/vsql"
   )

   func main() {
   	db, err := sql.Open("vsql", ":memory:")
   	if err != nil {
   		log.Fatal(err)
   	}
   	defer db.Close()

   	// Each connection to ":memory:" is a different database.
   	db.SetMaxOpenConns(1)

   	_, err = db.Exec("CREATE TABLE products (id INTEGER, name VARCHAR(50))")
   	if err != nil {
   		log.Fatal(err)
   	}

   	for id, name := range []string{"Bolt", "Nut"} {
   		_, err = db.Exec("INSERT INTO products (id, name) VALUES (?, ?)", id+1, name)
   		if err != nil {
   			log.Fatal(err)
   		}
   	}

   	rows, err := db.Query("SELECT id, name FROM products ORDER BY id")
   	if err != nil {
   		log.Fatal(err)
   	}
   	defer rows.Close()

   	for rows.Next() {
   		var id int
   		var name string
   		if err := rows.Scan(&id, &name); err != nil {
   			log.Fatal(err)
   		}
   		fmt.Println(id, name)
   	}
   	if err := rows.Err(); err != nil {
   		log.Fatal(err)
   	}
   }

Then run it:

.. code-block:: sh

   go run .

Which prints:

.. code-block:: text

   1 Bolt
   2 Nut
