V Server
========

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
- ``select_without_from``, ``ignore_pg_set``, ``rewrite_pg_syntax`` and
  ``lower_case_names``: the things ``vsql server`` does for PostgreSQL
  clients, see :doc:`server`. They're all off by default.
- ``verbose``: prints every message to and from the server.

``connect`` can configure each connection, such as with a custom function. The
connections must share a ``mutex`` (see :ref:`v-api:Threads`), which the server does for
itself when it opens ``db_file``:

.. code-block:: v

   fn server_connect_example() ! {
   	mut options := vsql.default_connection_options()
   	options.mutex = sync.new_rwmutex()

   	mut server := vsql.new_server(
   		connect: fn [options] (database string) !&vsql.Connection {
   			mut db := vsql.open_database('shop.vsql', options)!
   			db.register_function('double(x INTEGER) INTEGER', fn (_ vsql.FunctionContext, args []vsql.Value) !vsql.Value {
   				return vsql.new_integer_value(int(args[0].int_value() * 2))
   			})!
   			return db
   		}
   	)
   	server.start()!
   }
