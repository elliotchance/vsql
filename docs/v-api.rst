.. scripts/generate-v-client-library-docs.vsh makes this file. Do not edit
.. it.

V API
=====

This page shows each public function and type of the ``vsql`` module.

.. contents::
   :local:

Constants
---------

.. vconst:: pub const default_schema_name = 'PUBLIC'

   default_schema_name is the schema that a connection starts with (its
   CURRENT_SCHEMA), which every catalog has.

Functions
---------

.. vfunc:: pub fn all_keywords() []string

   :vfunc:`all_keywords` returns all of the key words, sorted by name and without
   duplicates:

   - The reserved words (see :vfunc:`reserved_words`).
   - The non-reserved words of the SQL standard (such as NAME and SCHEMA).
   - The key words of vsql extensions (see :vfunc:`extension_keywords`).

   Only the reserved words need quotes to be a name. A regular identifier can
   be each of the others, so they are for display, such as to highlight SQL.

   ISO/IEC 9075-2:2023, 5.2, <token> and <separator>

.. vfunc:: pub fn build_c_compiler() string

   :vfunc:`build_c_compiler` returns the C compiler that compiled vsql, such as "clang".

.. vfunc:: pub fn build_commit() string

   :vfunc:`build_commit` returns the git commit that vsql was released or built from
   (such as "6b3d76f0a1..."). It is an empty string if vsql was not built for a
   release or from a git checkout.

.. vfunc:: pub fn build_date() string

   :vfunc:`build_date` returns the date (in UTC) that vsql was compiled, such as
   "2026-11-12". Every build has one. For a release, it is the date of the
   release.

.. vfunc:: pub fn build_v_commit() string

   :vfunc:`build_v_commit` returns the commit of the V compiler that built vsql (such as
   "5634a1f"), the same as "v version" shows.

.. vfunc:: pub fn build_v_version() string

   :vfunc:`build_v_version` returns the version of the V compiler that built vsql (such
   as "0.5.2").

.. vfunc:: pub fn build_version() string

   :vfunc:`build_version` returns the version of vsql, such as "v0.34.0" for a release.
   A build from a git checkout (with make) has the version from "git describe",
   such as "v1.8.5-12-g1a2b3c4" (12 commits after v1.8.5). It ends with "-dirty"
   when the checkout has changes that are not committed. It is an empty string
   for any other build.

.. vfunc:: pub fn catalog_name_from_path(path string) string

   :vfunc:`catalog_name_from_path` is the name of the catalog of a database file. It is
   the file name up to the first period, without the folder, such as ``foo`` for
   ``/data/foo.vsql``.

.. vfunc:: pub fn compile_module(source string, name string) !CompiledModule

   :vfunc:`compile_module` compiles an SQL-client module (with LANGUAGE C) into C. The C
   source includes the header as name + ".h", so name is usually the file name
   of the module without its extension. Compile the C source with libvsql.h,
   and link it with libvsql.

   ISO/IEC 9075-2:2023, 13.1, <SQL-client module definition>, Conformance Rules, 6

.. vfunc:: pub fn condition_table(err IError) ?Identifier

   :vfunc:`condition_table` is the table that a condition identifies, for the
   CATALOG_NAME, SCHEMA_NAME and TABLE_NAME of a diagnostics area, with the
   column (for its COLUMN_NAME) as the sub_entity_name. The table is:

   - the table that contains the violated constraint, for an integrity
     constraint violation (class 23) or a transaction rollback because of one
     (40002).
   - the table that does not exist, for no such table (42P01). It is none if a
     different object (such as a sequence) does not exist.
   - the table that already exists, for a duplicate table (42P07).
   - the table (if there is one) and the column, for no such column (42703).
   - the table that the statement defines, for a syntax error in a CREATE TABLE
     or ALTER TABLE (such as a column that is defined more than once).
   - the view, for a with check option violation (44000).

   It is none for any other error. Its parts are empty if the condition does not
   know them.

   ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 4.f.ii.1.B, 4.h.i.1.A, 4.h.ii and 4.j

   ISO/IEC 9075-3:2003, 6.33, GetDiagField, General Rules, 12.i.ii.2.A, 12.i.iii.1, 12.i.iii.2 and 12.i.v

.. vfunc:: pub fn conflicting_cursor(err IError) ?string

   :vfunc:`conflicting_cursor` returns the name of the cursor that caused a warning:
   cursor operation conflict (01001), or none for any other condition.

.. vfunc:: pub fn default_connection_options() ConnectionOptions

   :vfunc:`default_connection_options` returns the sensible defaults that :vfunc:`open`\ () uses,
   and the correct base for your own options. See :vtype:`ConnectionOptions`.

.. vfunc:: pub fn direct_features(sql_stmt string) ![]string

   :vfunc:`direct_features` returns the Feature IDs outside of Core SQL that a <direct
   SQL statement> of :vfunc:`Connection.direct` or :vfunc:`Agent.direct` uses (see the SQL Flagging
   docs), sorted and without duplicates. The statement is only parsed, not
   executed.

   ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, Conformance Rules, 1

.. vfunc:: pub fn extension_keywords() []string

   :vfunc:`extension_keywords` are the key words of vsql extensions (sorted by name) that
   a regular identifier can still be, so they are not in :vfunc:`reserved_words`. They
   are for display, such as to highlight SQL, and must not decide if a
   name needs quotes.

.. vfunc:: pub fn function_docs() []FunctionDoc

   :vfunc:`function_docs` returns the description of each built-in function, sorted by
   name. scripts/generate-function-docs.vsh makes the docs from it.

.. vfunc:: pub fn invalid_cursor(err IError) ?string

   :vfunc:`invalid_cursor` is the name of the cursor that is in the invalid state, for an
   invalid cursor state (24000). It is none for any other error.

.. vfunc:: pub fn new_agent(default_server string, options AgentOptions) Agent

   :vfunc:`new_agent` creates an SQL-agent that does not have any SQL-connections yet.
   default_server is the path of the default SQL-server, which is a database
   file or ":memory:". The default SQL-connection is established when a
   statement is run, or with CONNECT TO DEFAULT.

.. vfunc:: pub fn new_bigint_value(x i64) Value

   :vfunc:`new_bigint_value` creates a ``BIGINT`` value.

.. vfunc:: pub fn new_binary_value(x []u8) Value

   :vfunc:`new_binary_value` creates a ``BINARY`` value of the octets of x. The size is
   the number of octets.

.. vfunc:: pub fn new_blob_value(x []u8) Value

   :vfunc:`new_blob_value` creates a ``BINARY LARGE OBJECT`` value of the octets of x. The
   size is the number of octets.

.. vfunc:: pub fn new_boolean_value(b bool) Value

   :vfunc:`new_boolean_value` creates a ``TRUE`` or ``FALSE`` value. For ``UNKNOWN`` (the
   ``BOOLEAN`` equivalent of NULL) use :vfunc:`new_unknown_value`\ ().
   It is also the value of a <boolean literal>, which is a BOOLEAN.

   ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 47

.. vfunc:: pub fn new_character_value(x string) Value

   :vfunc:`new_character_value` creates a ``CHARACTER`` value. Its size is the length of
   the string, in characters (not bytes).

.. vfunc:: pub fn new_clob_value(x string) Value

   :vfunc:`new_clob_value` creates a ``CHARACTER LARGE OBJECT`` value.

.. vfunc:: pub fn new_date_value(ts string) !Value

   :vfunc:`new_date_value` creates a ``DATE`` value.

.. vfunc:: pub fn new_decfloat_value(x string) !Value

   :vfunc:`new_decfloat_value` creates a ``DECFLOAT(34)`` value of a number, such as
   "-1.50" or "1.5E+20". It rounds the number to 34 digits. The error is 22018 if x
   is not a number.

.. vfunc:: pub fn new_decimal_value(x string) Value

   :vfunc:`new_decimal_value` expects a valid value, and gets the size and scale from the
   value as::

     123     -> DECIMAL(3, 0)
     123.    -> DECIMAL(3, 0)
     1.23    -> DECIMAL(3, 2)
     -1.23   -> DECIMAL(3, 2)
     12.00   -> DECIMAL(4, 2)

.. vfunc:: pub fn new_double_precision_value(x f64) Value

   :vfunc:`new_double_precision_value` creates a ``DOUBLE PRECISION`` value.

.. vfunc:: pub fn new_integer_value(x int) Value

   :vfunc:`new_integer_value` creates an ``INTEGER`` value.

.. vfunc:: pub fn new_interval_value(x string) !Value

   :vfunc:`new_interval_value` creates an ``INTERVAL`` value of an interval literal, such as
   "INTERVAL '1-2' YEAR TO MONTH". The error is 22006 if x is not an interval
   literal.

.. vfunc:: pub fn new_json_value(x string) !Value

   :vfunc:`new_json_value` creates a ``JSON`` value of a JSON text, such as '{"a": 1}'. The
   error is 22032 if x is not a JSON text.

.. vfunc:: pub fn new_null_value(typ SQLType) Value

   :vfunc:`new_null_value` creates a NULL value of a specific type. In SQL, all NULL
   values need to have a type.

.. vfunc:: pub fn new_numeric_value(x string) Value

   :vfunc:`new_numeric_value` expects a valid value, and gets the size and scale from the
   value as::

     123     -> NUMERIC(3, 0)
     123.    -> NUMERIC(3, 0)
     1.23    -> NUMERIC(3, 2)
     -1.23   -> NUMERIC(3, 2)
     12.00   -> NUMERIC(4, 2)

.. vfunc:: pub fn new_real_value(x f32) Value

   :vfunc:`new_real_value` creates a ``REAL`` value.

.. vfunc:: pub fn new_result(columns Columns, rows []Row, elapsed_parse time.Duration, elapsed_exec time.Duration) Result

   :vfunc:`new_result` creates a :vtype:`Result` with the columns and rows, and how long the
   statement took to parse and to execute.

.. vfunc:: pub fn new_server(options ServerOptions) &Server

   :vfunc:`new_server` creates a server. Start it with start(), or with listen() and
   serve() to find its port before it accepts clients.

.. vfunc:: pub fn new_smallint_value(x i16) Value

   :vfunc:`new_smallint_value` creates a ``SMALLINT`` value.

.. vfunc:: pub fn new_time_value(ts string) !Value

   :vfunc:`new_time_value` creates a ``TIME`` value.

.. vfunc:: pub fn new_timestamp_value(ts string) !Value

   :vfunc:`new_timestamp_value` creates a ``TIMESTAMP`` value.

.. vfunc:: pub fn new_unknown_value() Value

   :vfunc:`new_unknown_value` returns an ``UNKNOWN`` value. This is the ``NULL``
   representation of ``BOOLEAN``.

.. vfunc:: pub fn new_varbinary_value(x []u8) Value

   :vfunc:`new_varbinary_value` creates a ``BINARY VARYING`` value of the octets of x. The
   size is the number of octets.

.. vfunc:: pub fn new_varchar_value(x string) Value

   :vfunc:`new_varchar_value` creates a ``CHARACTER VARYING`` value.

.. vfunc:: pub fn open(path string) !&Connection

   open is the convenience function for :vfunc:`open_database`\ () with default options.

.. vfunc:: pub fn open_database(path string, options ConnectionOptions) !&Connection

   :vfunc:`open_database` opens an existing database file, or creates a new file if the
   path does not exist.

   If the file exists, :vfunc:`open_database` assumes that the file is a valid database
   file (not corrupt). If it is not, the behavior is not known, and a crash can
   occur.

   Use the special file name ":memory:" to create a database that is only in
   memory. This is faster, but all its data is gone after the connection closes.

   More than one connection can use :vfunc:`open_database`\ () to read and write the same
   file at the same time, with these default protections:

   - Fine: Multiple processes :vfunc:`open_database`\ () the same file.

   - Fine: Multiple goroutines share an :vfunc:`open_database`\ () on the same file.

   - Bad: Multiple goroutines :vfunc:`open_database`\ () the same file.

   See :vtype:`ConnectionOptions` and :vfunc:`default_connection_options`\ ().

.. vfunc:: pub fn parse_file_alias(arg string, access FileAccess) !FileAlias

   :vfunc:`parse_file_alias` reads the "path" or "path:name" of the -fs-read-only,
   -fs-write-only and -fs-read-write options of the vsql command. Without a
   name, the name is the last component of the path, so "my/directory" is
   "/directory". On Windows, the colon of a drive letter (such as "C:\data") is
   part of the path.

.. vfunc:: pub fn pluralize(n int, word string) string

   pluralize returns word with an "s" on the end, unless n is 1, such as
   ``pluralize(2, 'row')`` for ``rows``.

.. vfunc:: pub fn precompile_c(source string, file_name string) !PrecompiledProgram

   :vfunc:`precompile_c` precompiles an <embedded SQL C program>. file_name is used for
   the #line of the C, so that the C compiler reports the lines of the program.

.. vfunc:: pub fn reserved_words() []string

   :vfunc:`reserved_words` are the key words of the grammar that a regular identifier
   cannot be, such as SELECT and FROM, sorted by name. Non-reserved key words,
   such as NAME, are not included, because an identifier can be one.

.. vfunc:: pub fn set_connection_hooks(on_open ConnectionHook, on_close ConnectionHook)

   :vfunc:`set_connection_hooks` sets the functions that vsql calls after :vfunc:`open_database`
   opens a connection (on_open), and before close closes it (on_close). If
   on_open fails, the connection closes, and :vfunc:`open_database` returns the error.
   The program sets them one time, before it opens a connection. The vsql
   command uses them to run the extensions on each connection (see
   libvsql.h).

.. vfunc:: pub fn split_statements(script string) []string

   :vfunc:`split_statements` splits a SQL script into its statements, which semicolons
   separate. A semicolon inside a string, a delimited identifier or a comment
   does not end the statement. It returns the statements without the semicolon,
   and leaves out empty statements (also ones that are only comments).

.. vfunc:: pub fn split_terminated_statements(script string) ([]string, string)

   :vfunc:`split_terminated_statements` is :vfunc:`split_statements` for statements that must end
   with a semicolon, such as a <direct SQL statement>. It returns the text after
   the last semicolon separately (as it is, so that you can append more text to
   it), or an empty string if that text is only white space and comments.

.. vfunc:: pub fn sql_implementation_info(server_name string, catalog &CatalogConnection) []ImplementationInfo

   :vfunc:`sql_implementation_info` returns the rows of
   INFORMATION_SCHEMA.SQL_IMPLEMENTATION_INFO, ordered by their ID.
   server_name is the name of the SQL-server that was connected to (the path of
   the database file, or ":memory:"), which is the DATA SOURCE NAME and SERVER
   NAME. The FILE READ VERSION and FILE WRITE VERSION are of the file of the
   catalog, which are NULL for ":memory:" (it has no file).

.. vfunc:: pub fn sql_sizing() []SizingItem

   :vfunc:`sql_sizing` returns the rows of INFORMATION_SCHEMA.SQL_SIZING, ordered by
   their ID.

.. vfunc:: pub fn sqlstate_from_int(code int) string

   :vfunc:`sqlstate_from_int` converts an integer from :vfunc:`sqlstate_to_int` back to its
   SQLSTATE code.

.. vfunc:: pub fn sqlstate_to_int(code string) int

   :vfunc:`sqlstate_to_int` converts the 5 character SQLSTATE code (such as "42P01") into
   an integer. :vfunc:`sqlstate_from_int`\ () converts the integer back to the code.

   If code is not valid, the result has no meaning.

.. vfunc:: pub fn start_timer() Timer

   :vfunc:`start_timer` starts a :vtype:`Timer`, see :vfunc:`Timer.elapsed`.

.. vfunc:: pub fn statement_ranges(script string) ([]StatementRange, StatementRange)

   :vfunc:`statement_ranges` finds the statements of a script that end with a semicolon,
   and leaves out empty ones (also ones that are only comments). It returns the
   range of the text after the last semicolon separately. Its first is less than
   zero if there is nothing but white space and comments, possibly because more
   of the script is still to come.

.. vfunc:: pub fn violated_constraint(err IError) ?Identifier

   :vfunc:`violated_constraint` is the constraint that was violated, for an integrity
   constraint violation (class 23), or a transaction rollback because of one
   (40002). It is none for any other error.

Types
-----

Agent
~~~~~

.. vtype:: pub struct Agent

   .. code-block:: v

      pub struct Agent {
      pub mut:
      	warnings []IError
      	// ... private fields
      }

   An :vtype:`Agent` is an SQL-agent, which runs <direct SQL statement>s on its
   SQL-connections, and is how "vsql cli" runs statements. Unlike a :vtype:`Connection`,
   it can run the connection statements: CONNECT TO, SET CONNECTION and
   DISCONNECT. The SQL-connections that are not current are dormant, and each
   keeps its own SQL-session context.

   Each SQL-connection is to a different SQL-server (a database file, or a new
   in-memory database). An SQL-transaction can affect more than one SQL-server
   (T262). The part of it on each SQL-connection is a branch, which starts with
   the same characteristics (unless SET LOCAL TRANSACTION changes them). A
   COMMIT or ROLLBACK on any of them ends every branch.

   ISO/IEC 9075-2:2023, 4.43.7.2, Encompassing transaction belonging to the SQL-agent

   .. vfield:: Agent.warnings []IError

      warnings are the warnings of the last statement.

   .. vfunc:: pub fn (mut a Agent) direct(sql_stmt string, options DirectOptions) !Result

      direct executes a <direct SQL statement> (see :vfunc:`Connection.direct`) on the
      current SQL-connection, or a connection statement.

   .. vfunc:: pub fn (mut a Agent) connect_default() !

      :vfunc:`connect_default <Agent.connect_default>` makes the default SQL-connection the current SQL-connection,
      and establishes it if needed. This happens before the first statement that is
      not a connection statement, so call it only to connect sooner. It does
      nothing if there is already a current SQL-connection.

   .. vfunc:: pub fn (a &Agent) cancel() bool

      cancel asks the statement that runs on the current SQL-connection to stop
      (see :vfunc:`Connection.cancel`), and returns true if there was one. You can call it
      from another thread, or from a signal handler, while direct runs.

   .. vfunc:: pub fn (a Agent) in_transaction() bool

      :vfunc:`in_transaction <Agent.in_transaction>` is true when any SQL-connection has an active branch of the
      SQL-transaction (see :vfunc:`Connection.in_transaction`).

   .. vfunc:: pub fn (mut a Agent) close(commit bool) !

      close ends every SQL-connection, which is the end of the SQL-session. If
      commit is true, it commits an active SQL-transaction first (and rolls it back
      if a deferred constraint is not satisfied). If not, it rolls it back.

AgentOptions
~~~~~~~~~~~~

.. vtype:: pub struct AgentOptions

   .. code-block:: v

      @[params]
      pub struct AgentOptions {
      pub:
      	catalogs []string
      	files []FileAlias
      }

   :vtype:`AgentOptions` are the options for :vfunc:`new_agent`.

   .. vfield:: AgentOptions.catalogs []string

      catalogs are the paths of more files that are attached as catalogs to the
      default SQL-connection (see :vfunc:`Connection.add_catalog`).

   .. vfield:: AgentOptions.files []FileAlias

      files are the files and directories that the file functions can use on
      each SQL-connection (see :vfield:`ConnectionOptions.files`).

Boolean
~~~~~~~

.. vtype:: pub enum Boolean

   .. code-block:: v

      pub enum Boolean {
      	// These values must not be negative, because the file has them as a u8.
      	// In the file, 0 is NULL, but 0 is not a valid value in memory.
      	is_false = 1
      	is_true  = 2
      }

   :vtype:`Boolean` is the value of a BOOLEAN (see :vfunc:`Value.bool_value`).

   .. vfunc:: pub fn (b Boolean) str() string

      str returns ``TRUE``, ``FALSE`` or ``UNKNOWN``.

CallParameter
~~~~~~~~~~~~~

.. vtype:: pub struct CallParameter

   .. code-block:: v

      pub struct CallParameter {
      pub:
      	mode ParameterMode
      	typ  Type
      	position int
      	specific_catalog string
      	specific_schema  string
      	specific_name    string
      }

   A :vtype:`CallParameter` is the SQL parameter for a dynamic parameter ("?") of a CALL
   (see :vfunc:`PreparedStmt.call_parameters`).

   ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 7.e

   .. vfield:: CallParameter.mode ParameterMode

   .. vfield:: CallParameter.typ Type

   .. vfield:: CallParameter.position int

      position is the ordinal position of the SQL parameter. The first is 1.

   .. vfield:: CallParameter.specific_catalog string

      The specific name of the procedure.

   .. vfield:: CallParameter.specific_schema string

   .. vfield:: CallParameter.specific_name string

CatalogConnection
~~~~~~~~~~~~~~~~~

.. vtype:: pub struct CatalogConnection

   .. code-block:: v

      @[heap]
      pub struct CatalogConnection {
      	// ... private fields
      }

   A :vtype:`CatalogConnection` is a catalog of a :vtype:`Connection`: a database file, or
   ``:memory:``. The current one is :vfunc:`Connection.catalog`.

   .. vfunc:: pub fn (mut conn CatalogConnection) schemas() ![]Schema

      schemas returns the schemas in this catalog (database). This includes the
      INFORMATION_SCHEMA and VSQL schemas (and the schema of any other virtual
      table), which have ``is_virtual`` set.

   .. vfunc:: pub fn (mut conn CatalogConnection) sequences(schema string) ![]Sequence

      sequences returns the sequences in the provided schema. If the schema does
      not exist, it returns an empty list.

   .. vfunc:: pub fn (mut conn CatalogConnection) indexes(schema string) ![]Index

      indexes returns the indexes (see CREATE INDEX) of the tables in the provided
      schema, sorted by table name and then index name. If the schema does not
      exist, it returns an empty list.

   .. vfunc:: pub fn (mut conn CatalogConnection) schema_tables(schema string) ![]Table

      :vfunc:`schema_tables <CatalogConnection.schema_tables>` returns tables for the provided schema. This includes virtual
      tables (such as the views of the INFORMATION_SCHEMA, or one registered with
      :vfunc:`Connection.create_virtual_table`\ ()), which have ``is_virtual`` set. If the
      schema does not exist, it returns an empty list.

Column
~~~~~~

.. vtype:: struct Column

   A :vtype:`Column` is a column of a :vtype:`Table`, or a column of a :vtype:`Result`.

   .. vfunc:: pub fn (c Column) str() string

      str returns the column definition like::

        "foo" INT
        BAR DOUBLE PRECISION NOT NULL

      The result does not have the DEFAULT, because only the table definition has
      it (see ``Table.bytes``).

CompiledModule
~~~~~~~~~~~~~~

.. vtype:: pub struct CompiledModule

   .. code-block:: v

      pub struct CompiledModule {
      pub:
      	header string
      	source string
      	features []string
      }

   :vtype:`CompiledModule` is the C header (.h) and source (.c) of an SQL-client module.

   .. vfield:: CompiledModule.header string

      header is the C header (``.h``) of the module.

   .. vfield:: CompiledModule.source string

      source is the C source (``.c``) of the module, which includes the header.

   .. vfield:: CompiledModule.features []string

      features are the Feature IDs outside of Core SQL that the module uses
      (see the SQL Flagging docs), sorted and without duplicates.

ConnectFn
~~~~~~~~~

.. vtype:: pub type ConnectFn = fn (database string) !&Connection

   :vtype:`ConnectFn` opens the database for a client of a :vtype:`Server`. database is the
   database name that the client connected with, which may be empty.

Connection
~~~~~~~~~~

.. vtype:: pub struct Connection

   .. code-block:: v

      @[heap]
      pub struct Connection {
      pub mut:
      	condition_area_limit int = max_conditions
      	now fn () (time.Time, i16) @[required]
      	warnings []IError
      	more_conditions bool
      	// ... private fields
      }

   A :vtype:`Connection` lets you query a database file, and get information about it.
   Use :vfunc:`open`\ () or :vfunc:`open_database`\ () to create a :vtype:`Connection`.

   .. vfield:: Connection.condition_area_limit int = max_conditions

      :vfield:`condition_area_limit <Connection.condition_area_limit>` is the most warnings that the current
      SQL-transaction keeps. DIAGNOSTICS SIZE sets it (see
      ``initiate_transaction``).

   .. vfield:: Connection.now fn () (time.Time, i16) @[required]

      now lets you override the wall clock that vsql uses. The :vtype:`Time` must be in
      UTC, with a separate offset for the current local timezone (in positive
      or negative minutes).

   .. vfield:: Connection.warnings []IError

      warnings are SQLSTATE errors that do not stop the execution, such as when
      a runtime CAST must truncate a value.

      vsql never resets the warnings, but it keeps only the 100 most recent
      warnings (or the DIAGNOSTICS SIZE of the SQL-transaction). This lets the
      application collect all warnings during a process that it defines. To get
      only the warnings of a block of work, call :vfunc:`clear_warnings <Connection.clear_warnings>`\ () before it.

   .. vfield:: Connection.more_conditions bool

      :vfield:`more_conditions <Connection.more_conditions>` is true if vsql dropped a warning from warnings since the
      last :vfunc:`clear_warnings <Connection.clear_warnings>`\ (), because there were more than the limit.

      ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.b

   .. vfunc:: pub fn (mut conn Connection) close()

      close releases the session lock of each file catalog, closes its files, and
      releases the closures it kept (see ``keep``). The last connection to a file
      also removes its write-ahead log and lock files, see ``remove_log`` and
      ``remove_lock_files``. Do not use the connection after you close it.

   .. vfunc:: pub fn (mut conn Connection) add_catalog(catalog_name string, path string, options ConnectionOptions) !

      :vfunc:`add_catalog <Connection.add_catalog>` adds another database file (path) to the connection, as the
      catalog catalog_name. The file must already exist (only :vfunc:`open`\ () creates a new
      file), or be ``:memory:``. Every catalog is in the same SQL-transaction. A
      table in another catalog is named with the catalog, or SET CATALOG selects
      the catalog. It is an error 42P04 if the connection already has a catalog
      with the name.

   .. vfunc:: pub fn (mut conn Connection) prepare(sql_stmt string) !PreparedStmt

      prepare returns a precompiled statement that you can execute many times, with
      different parameters. The tables and columns that it uses must exist (see
      :vfunc:`PreparedStmt.resolve_names`), but vsql finds them again each time that it
      executes.

   .. vfunc:: pub fn (mut conn Connection) parse(sql_stmt string) !PreparedStmt

      parse returns a statement that is only parsed, like prepare, but it does not
      resolve the names that it uses. Execution resolves them, so a statement that
      executes immediately (such as with query) does not need to resolve them
      first.

   .. vfunc:: pub fn (mut conn Connection) query(sql_stmt string) !Result

      query executes a statement, and returns its result set if it has one.

   .. vfunc:: pub fn (conn &Connection) cancel() bool

      cancel asks the statement that runs on the connection (on another thread) to
      stop, and returns true if there was one. It is the only function that you can
      call while another thread uses the connection. The statement fails soon after
      with a 57014 query canceled, which (like any other error) leaves the database
      as it was before the statement. If no statement runs, nothing happens, so
      cancel does not stop a statement that starts after it returns.

   .. vfunc:: pub fn (conn Connection) in_transaction() bool

      :vfunc:`in_transaction <Connection.in_transaction>` is true while START TRANSACTION is active. Every catalog is in
      the same SQL-transaction.

   .. vfunc:: pub fn (conn Connection) current_catalog_name() string

      :vfunc:`current_catalog_name <Connection.current_catalog_name>` is the CURRENT_CATALOG of the connection.

   .. vfunc:: pub fn (mut conn Connection) catalog() &CatalogConnection

      catalog is the current catalog (see :vfunc:`current_catalog_name <Connection.current_catalog_name>`), which SET CATALOG
      changes.

   .. vfunc:: pub fn (mut conn Connection) create_virtual_table(create_table string, data VirtualTableProviderFn) !

      :vfunc:`create_virtual_table <Connection.create_virtual_table>` registers a function that gives data at runtime to a
      virtual table. create_table is a CREATE VIRTUAL TABLE, which has only the
      name and type of each column, such as
      "CREATE VIRTUAL TABLE produce (name VARCHAR(50), price NUMERIC(5, 2))".

   .. vfunc:: pub fn (mut conn Connection) clear_warnings()

      :vfunc:`clear_warnings <Connection.clear_warnings>` removes all the warnings of this connection. vsql never resets
      the warnings, but it keeps only the 100 most recent warnings.

      This lets the application collect all warnings during a process that it
      defines. To get only the warnings of a block of work, call :vfunc:`clear_warnings <Connection.clear_warnings>`\ ()
      before it.

   .. vfunc:: pub fn (mut conn Connection) dump(mut w io.Writer, options DumpOptions) !

      dump writes the schemas, collations, sequences, tables, rows, indexes,
      foreign keys, functions and views of the current catalog as SQL. To load the output into a new database,
      run each statement from :vfunc:`split_statements`. A pattern of include that does not
      match anything is an error. dump cannot include INFORMATION_SCHEMA or VSQL.

   .. vfunc:: pub fn (mut conn Connection) create_function(statement string, func fn (FunctionContext, []Value) !Value) !ExternalFunction

      :vfunc:`create_function <Connection.create_function>` registers func as the body of a function that a CREATE
      FUNCTION defines, such as:

        CREATE FUNCTION no_pennies(amount DOUBLE PRECISION)
          RETURNS DOUBLE PRECISION LANGUAGE C NO SQL RETURNS NULL ON NULL INPUT
          EXTERNAL

      The body is EXTERNAL (func), and the statement must have LANGUAGE C (without
      a LANGUAGE it would be LANGUAGE SQL, and the standard does not have a
      language for V) and NO SQL. It returns the function's definition, which
      libvsql uses for VSQLCreateFunction.

      A BINARY LARGE OBJECT or CHARACTER LARGE OBJECT parameter can be AS LOCATOR.
      Then func gets an INTEGER locator that identifies the value, not the value.
      If the result is AS LOCATOR (RETURNS CLOB AS LOCATOR), func returns an
      INTEGER locator, and the result is the value that it identifies. A locator is
      valid until the transaction ends. A locator that is not valid is an error
      0F001.

      A statement that is not valid is an error 42601. A function with the same
      name and parameter types as one that already exists is 42723. A valid
      statement that is not supported is 0A000.

   .. vfunc:: pub fn (mut conn Connection) position_cursor(name string, row int) !

      :vfunc:`position_cursor <Connection.position_cursor>` positions an open cursor on a row of its result (the first
      row is 0), or on no row if row is outside of the result. The row is then the
      current row of the cursor for a positioned DELETE or UPDATE. This is for a
      cursor that :vfunc:`PreparedStmt.open_cursor` opened, and that the SQL/CLI fetched.

   .. vfunc:: pub fn (mut conn Connection) close_cursor(name string)

      :vfunc:`close_cursor <Connection.close_cursor>` closes a cursor, if there is one with the name, but the cursor
      is still declared. A positioned DELETE or UPDATE of it is then an invalid
      cursor state (rather than an invalid cursor name), until :vfunc:`remove_cursor <Connection.remove_cursor>`
      removes it.
      This is for a cursor opened by :vfunc:`PreparedStmt.open_cursor`.

      ISO/IEC 9075-2:2023, 15.4, Effect of closing a cursor, General Rules, 4-6

   .. vfunc:: pub fn (mut conn Connection) remove_cursor(name string)

      :vfunc:`remove_cursor <Connection.remove_cursor>` closes and removes a cursor, if there is one with the name.
      Another cursor can then be declared (or opened) with the name.

   .. vfunc:: pub fn (conn Connection) transaction_isolation_level() string

      :vfunc:`transaction_isolation_level <Connection.transaction_isolation_level>` returns the isolation level of the current
      SQL-transaction (or the previous one, if there is no current one), such as
      "SERIALIZABLE". It is the level that was asked for, which is not always how
      the SQL-transaction runs (see the "Transactions" documentation).

   .. vfunc:: pub fn (conn Connection) next_transaction_characteristics() string

      :vfunc:`next_transaction_characteristics <Connection.next_transaction_characteristics>` returns the <transaction characteristics>
      that a SET TRANSACTION set for the next SQL-transaction, such as
      "ISOLATION LEVEL READ COMMITTED, DIAGNOSTICS SIZE 1", or an empty string if
      there was not one. A client that starts each SQL-transaction itself (such as
      libvsql) uses this, so that its START TRANSACTION has them. When the next
      SQL-transaction is a branch (see :vfunc:`set_branch_of <Connection.set_branch_of>`) and there was not a SET LOCAL
      TRANSACTION, they are the characteristics of the SQL-transaction.

   .. vfunc:: pub fn (mut conn Connection) set_branch_of(other &Connection)

      :vfunc:`set_branch_of <Connection.set_branch_of>` makes the next SQL-transaction of conn a branch of the
      SQL-transaction that is active on other (T262), with the same characteristics
      (unless a SET LOCAL TRANSACTION changes them). A call where other is conn, or
      where other does not have an active SQL-transaction, ends the branch. It is
      for a client that has more than one SQL-connection in an SQL-agent (such as
      libvsql), like :vtype:`Agent`, before each statement. While it is a branch, START
      TRANSACTION and SET TRANSACTION are 25001. So a client that starts each
      SQL-transaction itself gets :vfunc:`next_transaction_characteristics <Connection.next_transaction_characteristics>` first, and then
      calls :vfunc:`set_branch_of <Connection.set_branch_of>` with conn.

      ISO/IEC 9075-2:2023, 4.43.7.2, Encompassing transaction belonging to the SQL-agent

   .. vfunc:: pub fn (conn Connection) next_diagnostics_size() int

      :vfunc:`next_diagnostics_size <Connection.next_diagnostics_size>` returns the <number of conditions> of the DIAGNOSTICS
      SIZE that a SET TRANSACTION set for the next SQL-transaction, or 0 if there
      was not one. libvsql uses this for an SQL-transaction that SQLStartTran
      starts, which only has an access mode and isolation level.

   .. vfunc:: pub fn (conn Connection) transaction_read_only() bool

      :vfunc:`transaction_read_only <Connection.transaction_read_only>` returns true if the current SQL-transaction (or the
      previous one, if there is no current one) is READ ONLY.

   .. vfunc:: pub fn (conn Connection) enduring_isolation_level() string

      :vfunc:`enduring_isolation_level <Connection.enduring_isolation_level>` returns the isolation level of an SQL-transaction
      that does not set its own, such as "SERIALIZABLE".

   .. vfunc:: pub fn (mut conn Connection) direct(sql_stmt string, options DirectOptions) !Result

      direct executes a <direct SQL statement>, which is one statement that ends
      with a semicolon. This is how "vsql cli" runs statements.

      Without autocommit, a statement that is not inside a START TRANSACTION does
      not run in a transaction of its own, unlike query. Instead, a
      transaction-initiating statement starts an SQL-transaction that stays active
      until a COMMIT or ROLLBACK. All statements are transaction-initiating, but
      not START TRANSACTION, the SQL-session statements, the connection
      statements, SET CONSTRAINTS, SET TRANSACTION, RELEASE SAVEPOINT and ROLLBACK
      TO SAVEPOINT. A schema statement and a data statement can be in the same
      SQL-transaction.
      EXPLAIN is transaction-initiating, like the statement that it explains. But
      with autocommit, it does not consume a SET TRANSACTION.

      An empty result of a query also has the warning 02000 (no data). A query
      cannot have an <updatability clause> (see ``check_direct_query``).

      ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 2, 6.b.i and 8.a

      ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 13.a and 22

   .. vfunc:: pub fn (mut conn Connection) cast(value Value, target Type) !Value

      cast is CAST ( v AS target ), see the General Rules of 6.13, <cast
      specification>. Unlike :vfunc:`store_assignment <Connection.store_assignment>`, a string can be cast to a number or
      datetime, and a string that is too long is truncated with a warning.

   .. vfunc:: pub fn (mut conn Connection) store_assignment(v Value, to Type) !Value

      :vfunc:`store_assignment <Connection.store_assignment>` converts a value to a type, such as a string to a NUMERIC.
      The conversion is the same as when a column of that type stores the value. It
      returns an error if a column of that type cannot store the value.

   .. vfunc:: pub fn (mut conn Connection) add_extension(extension ExtensionInfo)

      :vfunc:`add_extension <Connection.add_extension>` records an extension that the connection has, which can be
      enabled or not. SHOW EXTENSIONS and VSQL.EXTENSIONS show it until the
      connection closes.

   .. vfunc:: pub fn (mut conn Connection) enable_extension(name string) !

      :vfunc:`enable_extension <Connection.enable_extension>` enables an extension of the connection (see :vfunc:`add_extension <Connection.add_extension>`),
      the same as SET EXTENSIONS ENABLE. It does nothing if the extension is enabled
      already. If the extension fails, the connection does not keep the functions
      and virtual tables that the extension registered before it failed.

ConnectionHook
~~~~~~~~~~~~~~

.. vtype:: pub type ConnectionHook = fn (mut conn Connection) !

   :vtype:`ConnectionHook` is a function that vsql calls for each connection that
   :vfunc:`open_database` opens, or that close closes (see :vfunc:`set_connection_hooks`).

ConnectionOptions
~~~~~~~~~~~~~~~~~

.. vtype:: pub struct ConnectionOptions

   .. code-block:: v

      pub struct ConnectionOptions {
      pub mut:
      	page_size int
      	mutex &sync.RwMutex = unsafe { nil }
      	create_index_timeout time.Duration
      	cache_size int
      	lock_timeout time.Duration
      	isolation_level IsolationLevel = .serializable
      	full_fsync bool
      	files []FileAlias
      	disabled_optimizations string
      }

   :vtype:`ConnectionOptions` can change the behavior of a connection when it is opened.
   Do not create the :vtype:`ConnectionOptions` instance manually. Instead, use
   :vfunc:`default_connection_options`\ () as a starting point and change the attributes.

   .. vfield:: ConnectionOptions.page_size int

      :vfield:`page_size <ConnectionOptions.page_size>` is the size of each page in bytes, which must be more than 16
      and at most 65535. It is only used for ``:memory:`` databases and new
      files, a file always uses the page size it was created with. The default
      is 16384 (16 KiB). Before v1.11, the default was 4096 (4 KiB).

      A larger page has more keys, so the B-tree has fewer levels and a search
      reads fewer pages. A scan also reads fewer pages. On a disk that must
      seek, a read of 16 KiB takes approximately the same time as a read of 4
      KiB.

   .. vfield:: ConnectionOptions.mutex &sync.RwMutex = unsafe { nil }

      mutex protects a file that more than one connection in the same process
      opens. vsql (with the default options) gives these protections for
      concurrent reads and writes of a file:

      - Fine: Multiple processes :vfunc:`open`\ () the same file.
      - Fine: Multiple goroutines share an :vfunc:`open`\ () on the same file.
      - Bad: Multiple goroutines :vfunc:`open`\ () the same file.

      The mutex option protects against the third (Bad) case if the same mutex is
      given to every :vfunc:`open_database`\ () of the file::

        mutex := sync.new_rwmutex() // only create one of these

        mut options := :vfunc:`default_connection_options`\ ()
        options.mutex = mutex

      A lock on every database is not ideal, so it can be a mutex for each file
      instead, such as from a map.

   .. vfield:: ConnectionOptions.create_index_timeout time.Duration

      :vfield:`create_index_timeout <ConnectionOptions.create_index_timeout>` is how long CREATE INDEX waits for other
      transactions that changed the table to finish, before it fails with a
      55P03 lock not available. The index cannot include rows that it cannot
      see yet. The default is 60 seconds.

   .. vfield:: ConnectionOptions.cache_size int

      :vfield:`cache_size <ConnectionOptions.cache_size>` is the number of pages of a file that vsql keeps in memory.
      When vsql uses a page again (such as for a scan or a search of the
      B-tree), it then does not read the page from the file again. The default
      is 500 (8 MiB with the default :vfield:`page_size <ConnectionOptions.page_size>`). 0 does not keep any. vsql
      keeps the pages for the next statement, unless another connection changed
      the file in between.

      A file from before v1.11 can have pages of 4 KiB. Then 500 pages are only
      2 MiB, and a :vfield:`cache_size <ConnectionOptions.cache_size>` of 2000 keeps 8 MiB.

   .. vfield:: ConnectionOptions.lock_timeout time.Duration

      :vfield:`lock_timeout <ConnectionOptions.lock_timeout>` is how long a SERIALIZABLE transaction (and a statement that
      changes the database outside of a transaction) waits for another
      connection's SERIALIZABLE transaction to finish, before it fails with a
      40001 serialization failure. The default is 5 seconds.

   .. vfield:: ConnectionOptions.isolation_level IsolationLevel = .serializable

      :vfield:`isolation_level <ConnectionOptions.isolation_level>` is the isolation level of an SQL-transaction that does
      not have one from START TRANSACTION or SET TRANSACTION, and of a
      statement outside of a transaction. The default is SERIALIZABLE, like the
      standard. A READ COMMITTED or REPEATABLE READ transaction lets other
      connections commit while it runs (see ``isolation.v``). But it fails with
      40001 if it commits while another connection has a SERIALIZABLE
      transaction. The connection uses only the options that it opens with, not
      the ones given to add_catalog.

   .. vfield:: ConnectionOptions.full_fsync bool

      :vfield:`full_fsync <ConnectionOptions.full_fsync>` only makes a difference on macOS, where it is off by default.

      vsql syncs a file (with fsync) when a statement commits. But on macOS,
      that only gives the changes to the drive. The drive can keep them in its
      cache for some time, and can write them in a different order. If the
      power fails (or the operating system stops), the database can lose
      committed statements, and the file can become corrupt. It is always safe
      to stop the process.

      :vfield:`full_fsync <ConnectionOptions.full_fsync>` uses F_FULLFSYNC instead, which also waits for the drive to
      write its cache. It is much slower (7 to 15 times slower for "vsql bench"
      on a Mac). On Linux and Windows, a sync of a file already writes the
      cache of the drive, so :vfield:`full_fsync <ConnectionOptions.full_fsync>` has no effect there.

   .. vfield:: ConnectionOptions.files []FileAlias

      files are the only files and directories that the file functions (such
      as READ_FILE and WRITE_FILE) can use, and the absolute path of each in
      SQL (see :vtype:`FileAlias`). There are none by default, so the file functions
      cannot use any file. The "vsql" command sets them with -fs-read-only,
      -fs-write-only and -fs-read-write (see :vfunc:`parse_file_alias`).

   .. vfield:: ConnectionOptions.disabled_optimizations string

      :vfield:`disabled_optimizations <ConnectionOptions.disabled_optimizations>` are the query optimizations that are off when
      the connection opens, such as 'Q301-01, Q401'. It is the same as SET
      OPTIMIZATIONS DISABLE with that value. Use it to stop vsql from using an
      optimization that has a bug until a new version fixes it. See the "Query
      Optimizations" page of the docs. It is empty by default, so all of them
      are on.

DirectOptions
~~~~~~~~~~~~~

.. vtype:: pub struct DirectOptions

   .. code-block:: v

      @[params]
      pub struct DirectOptions {
      pub:
      	autocommit bool
      }

   :vtype:`DirectOptions` are the options for :vfunc:`Connection.direct`.

   .. vfield:: DirectOptions.autocommit bool

      autocommit runs a statement that is not inside a START TRANSACTION in a
      transaction of its own, which is committed when the statement finishes,
      like query. The standard does not have autocommit, which is the same as
      false.

DistinctType
~~~~~~~~~~~~

.. vtype:: pub struct DistinctType

   .. code-block:: v

      pub struct DistinctType {
      pub:
      	name Identifier
      	typ Type
      	// ... private fields
      }

   A :vtype:`DistinctType` is a distinct type, which is a user-defined type that is always
   instantiable and final.

   ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, General Rules, 1.a to 1.e

   .. vfield:: DistinctType.name Identifier

      name is the name of the type, with the schema.

   .. vfield:: DistinctType.typ Type

      typ is the source type, which is a predefined type.

   .. vfunc:: pub fn (t DistinctType) str() string

      str returns the CREATE TYPE definition (with the semicolon at the end)
      like::

        CREATE TYPE "PUBLIC"."EUROS" AS NUMERIC(10, 2);

Domain
~~~~~~

.. vtype:: pub struct Domain

   .. code-block:: v

      pub struct Domain {
      pub:
      	name Identifier
      	typ Type
      	default_value ?&DefaultOption
      	default_text  string
      	not_null ?NotNullConstraint
      	check_constraints []CheckConstraintDefinition
      	// ... private fields
      }

   A DOMAIN definition, which is the domain descriptor.

   .. vfield:: Domain.name Identifier

      name is the name of the domain, with the schema.

   .. vfield:: Domain.typ Type

      typ is the data type of the domain.

   .. vfield:: Domain.default_value ?&DefaultOption

      :vfield:`default_value <Domain.default_value>` is the DEFAULT of the domain, if there is one. :vfield:`default_text <Domain.default_text>`
      is its text, the same as for a :vtype:`Column`.

   .. vfield:: Domain.default_text string

   .. vfield:: Domain.not_null ?NotNullConstraint

      :vfield:`not_null <Domain.not_null>` is the NOT NULL of the domain, if there is one.

   .. vfield:: Domain.check_constraints []CheckConstraintDefinition

      :vfield:`check_constraints <Domain.check_constraints>` are the CHECK constraints of the domain, in the order
      of the definition. The value of the domain is a column with the name
      VALUE (see value_table).

   .. vfunc:: pub fn (d Domain) str() string

      str returns the CREATE DOMAIN definition (with the semicolon at the end)
      like::

        CREATE DOMAIN "PUBLIC"."AGE" AS INTEGER DEFAULT 1 CHECK ("VALUE" > 0);

DumpCompat
~~~~~~~~~~

.. vtype:: pub enum DumpCompat

   .. code-block:: v

      pub enum DumpCompat {
      	vsql
      	sqlite3
      	mysql
      	postgresql
      }

   :vtype:`DumpCompat` is the database that a dump is written for.

DumpOptions
~~~~~~~~~~~

.. vtype:: pub struct DumpOptions

   .. code-block:: v

      @[params]
      pub struct DumpOptions {
      pub:
      	create_public_schema bool
      	include []string
      	exclude []string
      	transaction bool
      	compat DumpCompat
      	data_only bool
      	schema_only bool
      	no_schema bool
      }

   :vtype:`DumpOptions` are the options for :vfunc:`Connection.dump`.

   .. vfield:: DumpOptions.create_public_schema bool

      :vfield:`create_public_schema <DumpOptions.create_public_schema>` includes CREATE SCHEMA "PUBLIC". dump does
      not include it by default, because every catalog already has it.

   .. vfield:: DumpOptions.include []string

      include only includes the objects (sequences, tables, foreign keys,
      functions and views) that match one of these "schema.name" patterns. Each part can have
      the wildcards of ``string.match_glob``, and case is ignored. Without any
      it is the same as ``*.*``.

   .. vfield:: DumpOptions.exclude []string

      exclude leaves out the objects that match one of these "schema.name"
      patterns, even if they were in include. A foreign key is not left out
      because the table it references is, so the output might not load.

   .. vfield:: DumpOptions.transaction bool

      transaction puts START TRANSACTION and COMMIT around the output, so that
      loading it either works or does not change anything.

   .. vfield:: DumpOptions.compat DumpCompat

      compat changes the output so that another database (not vsql) can load
      it. See :vtype:`DumpCompat`.

   .. vfield:: DumpOptions.data_only bool

      :vfield:`data_only <DumpOptions.data_only>` leaves out the definitions, so the output is only the rows and
      the positions of the sequences. Do not use it with :vfield:`schema_only <DumpOptions.schema_only>`.

   .. vfield:: DumpOptions.schema_only bool

      :vfield:`schema_only <DumpOptions.schema_only>` leaves out the rows and the positions of the sequences, so
      the output is only the definitions. Do not use it with :vfield:`data_only <DumpOptions.data_only>`.

   .. vfield:: DumpOptions.no_schema bool

      :vfield:`no_schema <DumpOptions.no_schema>` leaves the schema out of every name, and does not write CREATE
      SCHEMA, so the output goes into the current schema of whatever loads it.
      Tables with the same name in different schemas will have the same name in
      the output. Do not use it with :vfield:`create_public_schema <DumpOptions.create_public_schema>`.

ExtensionInfo
~~~~~~~~~~~~~

.. vtype:: pub struct ExtensionInfo

   .. code-block:: v

      pub struct ExtensionInfo {
      pub:
      	name string
      	version string = '0.0.0'
      	description string
      pub mut:
      	is_enabled bool
      pub:
      	is_enabled_on_connection bool
      	enable fn (mut conn Connection, name string) ! = unsafe { nil }
      	is_dynamic bool
      }

   :vtype:`ExtensionInfo` is the information of an extension of a connection.

   .. vfield:: ExtensionInfo.name string

      name is the name of the extension.

   .. vfield:: ExtensionInfo.version string = '0.0.0'

      version is the version of the extension, which is a semantic version
      (such as "1.2.3"). It is "0.0.0" if the extension does not give one.

   .. vfield:: ExtensionInfo.description string

      description says what the extension does. It can be empty.

   .. vfield:: ExtensionInfo.is_enabled bool

      :vfield:`is_enabled <ExtensionInfo.is_enabled>` is true if the extension is enabled on the connection now, so
      the connection has its functions and virtual tables.

   .. vfield:: ExtensionInfo.is_enabled_on_connection bool

      :vfield:`is_enabled_on_connection <ExtensionInfo.is_enabled_on_connection>` is true if the extension is enabled on each
      connection when it starts.

   .. vfield:: ExtensionInfo.enable fn (mut conn Connection, name string) ! = unsafe { nil }

      enable registers the functions and virtual tables of the extension on
      the connection. enable_extension and SET EXTENSIONS call it with the name
      of the extension. It is nil if there is nothing to run.

   .. vfield:: ExtensionInfo.is_dynamic bool

      :vfield:`is_dynamic <ExtensionInfo.is_dynamic>` is true if the program loaded the code of the extension
      while it ran, such as from a shared library. It is false if the
      extension is part of the program.

ExternalFunction
~~~~~~~~~~~~~~~~

.. vtype:: pub struct ExternalFunction

   .. code-block:: v

      pub struct ExternalFunction {
      pub:
      	name string
      	parameter_names []string
      	parameter_types []Type
      	parameter_locators []bool
      	return_type Type
      	returns_locator bool
      	called_on_null_input bool
      	external_name string
      	security string
      }

   An :vtype:`ExternalFunction` is a function that :vfunc:`Connection.create_function` registers
   from a CREATE FUNCTION.

   .. vfield:: ExternalFunction.name string

      name is the name of the function, such as NO_PENNIES.

   .. vfield:: ExternalFunction.parameter_names []string

      :vfield:`parameter_names <ExternalFunction.parameter_names>` are the names of the parameters, in the same order as
      :vfield:`parameter_types <ExternalFunction.parameter_types>`. A parameter without a name has an empty name.

   .. vfield:: ExternalFunction.parameter_types []Type

      :vfield:`parameter_types <ExternalFunction.parameter_types>` are the types of the parameters.

   .. vfield:: ExternalFunction.parameter_locators []bool

      :vfield:`parameter_locators <ExternalFunction.parameter_locators>` are true for each parameter that is AS LOCATOR, in
      the same order as :vfield:`parameter_types <ExternalFunction.parameter_types>`. The function gets an INTEGER locator
      for such a parameter, not the value (see :vfunc:`Connection.create_function`).

   .. vfield:: ExternalFunction.return_type Type

      :vfield:`return_type <ExternalFunction.return_type>` is the type of the result.

   .. vfield:: ExternalFunction.returns_locator bool

      :vfield:`returns_locator <ExternalFunction.returns_locator>` is true for RETURNS ... AS LOCATOR. The function then
      returns an INTEGER locator, not the value.

   .. vfield:: ExternalFunction.called_on_null_input bool

      :vfield:`called_on_null_input <ExternalFunction.called_on_null_input>` is false for RETURNS NULL ON NULL INPUT, when vsql
      does not call the function if any argument is NULL (the result is NULL).

   .. vfield:: ExternalFunction.external_name string

      :vfield:`external_name <ExternalFunction.external_name>` is the name of the external routine, which is the name of
      the function unless it has EXTERNAL NAME.

   .. vfield:: ExternalFunction.security string

      security is the external security characteristic: DEFINER, INVOKER or
      IMPLEMENTATION DEFINED (the default). vsql does not have users yet, so
      the function runs the same for each security.

      ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, General Rules, 6.b

FileAccess
~~~~~~~~~~

.. vtype:: pub enum FileAccess

   .. code-block:: v

      pub enum FileAccess {
      	// read_only lets the functions read it, but not change it.
      	read_only
      	// write_only lets the functions change it, but not read it. FILE_EXISTS
      	// and DIR_EXISTS can still find it.
      	write_only
      	// read_write lets the functions read and change it.
      	read_write
      }

   :vtype:`FileAccess` is what the file functions can do with a file or directory (and
   the files and directories in it).

FileAlias
~~~~~~~~~

.. vtype:: pub struct FileAlias

   .. code-block:: v

      pub struct FileAlias {
      pub:
      	path string
      	name string
      	access FileAccess
      }

   :vtype:`FileAlias` is a file or directory that the file functions (such as
   READ_FILE) can use.

   .. vfield:: FileAlias.path string

      path is where the file or directory is on the file system. A relative
      path is from the current directory when the connection opens.

   .. vfield:: FileAlias.name string

      name is the absolute path that SQL uses for it, such as "/data". Each
      name must be different, and cannot be inside another name (such as
      "/data" and "/data/a.csv").

   .. vfield:: FileAlias.access FileAccess

      access is what the file functions can do with it.

FunctionContext
~~~~~~~~~~~~~~~

.. vtype:: pub struct FunctionContext

   .. code-block:: v

      pub struct FunctionContext {
      	// ... private fields
      }

   vsql gives a :vtype:`FunctionContext` to every function (also one registered with
   :vfunc:`Connection.create_function`) when it calls the function. The :vtype:`FunctionContext`
   has what the function can know other than its arguments: the current
   statement, its session and transaction, and the database itself.

   .. vfunc:: pub fn (ctx FunctionContext) current_timestamp() !Value

      :vfunc:`current_timestamp <FunctionContext.current_timestamp>` is the same value as CURRENT_TIMESTAMP: the time that the
      statement started, as a TIMESTAMP(6) WITH TIME ZONE in the session's time
      zone. Every call in the same statement returns the same time.

   .. vfunc:: pub fn (ctx FunctionContext) clock_timestamp() !Value

      :vfunc:`clock_timestamp <FunctionContext.clock_timestamp>` is the time now, read from the wall clock each time it is
      called, as a TIMESTAMP(6) WITH TIME ZONE in the session's time zone. Unlike
      :vfunc:`current_timestamp <FunctionContext.current_timestamp>`, two calls in the same statement can return different
      times. NOW() returns this.

   .. vfunc:: pub fn (ctx FunctionContext) statement_timestamp() (time.Time, i16)

      :vfunc:`statement_timestamp <FunctionContext.statement_timestamp>` is the time that the statement started (in UTC), and the
      time zone of the session (in minutes from UTC).

   .. vfunc:: pub fn (ctx FunctionContext) current_catalog() string

      :vfunc:`current_catalog <FunctionContext.current_catalog>` is the same as CURRENT_CATALOG.

   .. vfunc:: pub fn (ctx FunctionContext) current_schema() string

      :vfunc:`current_schema <FunctionContext.current_schema>` is the same as CURRENT_SCHEMA.

   .. vfunc:: pub fn (ctx FunctionContext) version() string

      version is the version of vsql, the same as :vfunc:`build_version`\ ().

   .. vfunc:: pub fn (ctx FunctionContext) in_transaction() bool

      :vfunc:`in_transaction <FunctionContext.in_transaction>` is true if the statement is in a transaction that START
      TRANSACTION started, and false if the statement is its own transaction.

FunctionDoc
~~~~~~~~~~~

.. vtype:: pub struct FunctionDoc

   .. code-block:: v

      pub struct FunctionDoc {
      pub:
      	name string
      	category string
      	short_description string
      	long_description string
      }

   :vtype:`FunctionDoc` is the description of a built-in function.

   .. vfield:: FunctionDoc.name string

      name is the name of the function, such as CEIL.

   .. vfield:: FunctionDoc.category string

      category is the group of functions that it is in, such as Rounding. Each
      category has a page of the docs, docs/functions-<category>.rst.

   .. vfield:: FunctionDoc.short_description string

      :vfield:`short_description <FunctionDoc.short_description>` is a few words about what the function does, for the
      index of the functions in the docs (docs/functions-index.rst).

   .. vfield:: FunctionDoc.long_description string

      :vfield:`long_description <FunctionDoc.long_description>` is what the function does, in reStructuredText. It is
      after the types of the function in the page of its category.

Identifier
~~~~~~~~~~

.. vtype:: pub struct Identifier

   .. code-block:: v

      pub struct Identifier {
      pub:
      	catalog_name string
      	schema_name string
      	entity_name string
      	sub_entity_name string
      	custom_id string
      	custom_typ Type
      }

   :vtype:`Identifier` is the name of an object in a schema (such as a table), or of a
   part of an object (such as a column of a table). vsql makes an :vtype:`Identifier`
   with the correct ``new_*_identifier()`` function, and
   ``Connection.resolve_schema_identifier()`` gives its fully qualified
   (canonical) form.

   .. vfield:: Identifier.catalog_name string

      :vfield:`catalog_name <Identifier.catalog_name>` is optional. If it is not given, vsql uses the
      CURRENT_CATALOG.

   .. vfield:: Identifier.schema_name string

      :vfield:`schema_name <Identifier.schema_name>` is optional. If it is not given, vsql uses the
      CURRENT_SCHEMA.

   .. vfield:: Identifier.entity_name string

      :vfield:`entity_name <Identifier.entity_name>` is the name of something inside of a schema, such as a table
      or sequence. It is case sensitive.

   .. vfield:: Identifier.sub_entity_name string

      :vfield:`sub_entity_name <Identifier.sub_entity_name>` is the name of a part of the entity, such as a column.
      It is case sensitive.

   .. vfield:: Identifier.custom_id string

      :vfield:`custom_id <Identifier.custom_id>` changes how vsql shows and stores the identifier. Only internal
      identifiers use it.

   .. vfield:: Identifier.custom_typ Type

      :vfield:`custom_typ <Identifier.custom_typ>` is the type of an internal identifier (see :vfield:`custom_id <Identifier.custom_id>`), such as
      the result of an aggregate function.

   .. vfunc:: pub fn (e Identifier) storage_sql() string

      :vfunc:`storage_sql <Identifier.storage_sql>` is the name as it is written in the definition of an object in
      the file, like "PUBLIC"."foo". The catalog name is not included (just like
      storage_id) because the catalog is the file itself.

   .. vfunc:: pub fn (e Identifier) str() string

      str returns the identifier as it is written in SQL. Each part (catalog,
      schema, name and column) that is set is delimited if it needs to be, such as
      ``PUBLIC."foo"``.

ImplementationInfo
~~~~~~~~~~~~~~~~~~

.. vtype:: pub struct ImplementationInfo

   .. code-block:: v

      pub struct ImplementationInfo {
      pub:
      	id int
      	name string
      	integer_value ?int
      	character_value ?string
      	comments string
      }

   :vtype:`ImplementationInfo` is an SQL-implementation information item, which is a row
   of INFORMATION_SCHEMA.SQL_IMPLEMENTATION_INFO.

   .. vfield:: ImplementationInfo.id int

      id is the IMPLEMENTATION_INFO_ID, which is also the code of the
      information type for SQLGetInfo. The column is a character string.

   .. vfield:: ImplementationInfo.name string

      name is the IMPLEMENTATION_INFO_NAME, such as "DBMS NAME".

   .. vfield:: ImplementationInfo.integer_value ?int

      :vfield:`integer_value <ImplementationInfo.integer_value>` is the INTEGER_VALUE, or none if the value is a character
      string.

   .. vfield:: ImplementationInfo.character_value ?string

      :vfield:`character_value <ImplementationInfo.character_value>` is the CHARACTER_VALUE, or none if the value is an
      integer.

   .. vfield:: ImplementationInfo.comments string

      comments is the COMMENTS, which explains the value.

Index
~~~~~

.. vtype:: pub struct Index

   .. code-block:: v

      pub struct Index {
      pub:
      	name Identifier
      	table_name Identifier
      	columns []IndexColumn
      	unique bool
      	// ... private fields
      }

   An :vtype:`Index` is a copy of the values of some columns of a table, with the row ID
   of each row. The copy is in the order of those values. It is stored as an
   index object (the definition) and an index entry object for each row. See
   "File Format" in the docs.

   .. vfield:: Index.name Identifier

      name includes the catalog and schema, which are always the same as the
      table.

   .. vfield:: Index.table_name Identifier

      :vfield:`table_name <Index.table_name>` is the table that the index is on.

   .. vfield:: Index.columns []IndexColumn

      columns are the columns of the table in the index, in order.

   .. vfield:: Index.unique bool

      unique is true for a UNIQUE index, where no two rows can have the same
      values (unless any of them are NULL).

   .. vfunc:: pub fn (i Index) str() string

      str returns the CREATE INDEX statement, with the semicolon at the end. It is
      the same as the definition that is stored in the file.

IndexColumn
~~~~~~~~~~~

.. vtype:: pub struct IndexColumn

   .. code-block:: v

      pub struct IndexColumn {
      pub:
      	name string
      	desc bool
      }

   An :vtype:`IndexColumn` is a column of an :vtype:`Index`.

   .. vfield:: IndexColumn.name string

      name is the name of the column in the table.

   .. vfield:: IndexColumn.desc bool

      desc is true when the values are in descending order (DESC).

   .. vfunc:: pub fn (c IndexColumn) str() string

      str returns the column as it is written in CREATE INDEX: its name
      (delimited), and DESC if it is in descending order.

IsolationLevel
~~~~~~~~~~~~~~

.. vtype:: pub enum IsolationLevel

   .. code-block:: v

      pub enum IsolationLevel {
      	read_uncommitted
      	read_committed
      	repeatable_read
      	serializable
      }

   :vtype:`IsolationLevel` is the <level of isolation>. An SQL-implementation may use a
   stricter level than the one that is asked for, so READ UNCOMMITTED runs as
   READ COMMITTED. REPEATABLE READ uses snapshot isolation (see
   ``Storage.take_snapshot``). See ``isolation.v``.

   ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 6

Lob
~~~

.. vtype:: pub struct Lob

   .. code-block:: v

      pub struct Lob {
      	// ... private fields
      }

   :vtype:`Lob` reads a value of a CHARACTER LARGE OBJECT or BINARY LARGE OBJECT (or any
   other string), but not all of it at once. See :vfunc:`Row.get_lob`. You can read a
   value that is stored outside of its row until another transaction that
   changes the row commits, or the connection closes.

   .. vfunc:: pub fn (l Lob) len() i64

      len is the length of the value in octets.

   .. vfunc:: pub fn (l Lob) read_at(offset i64, mut buf []u8) !int

      :vfunc:`read_at <Lob.read_at>` reads the octets of the value from offset into buf, and returns how
      many it read. That is less than buf.len at the end of the value. It loads
      only the part of the value that it reads.

ParameterMode
~~~~~~~~~~~~~

.. vtype:: pub enum ParameterMode

   .. code-block:: v

      pub enum ParameterMode {
      	input
      	output
      	inout
      }

   :vtype:`ParameterMode` is the <parameter mode> of an SQL parameter: IN, OUT or INOUT.

   ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 16.e

PrecompiledProgram
~~~~~~~~~~~~~~~~~~

.. vtype:: pub struct PrecompiledProgram

   .. code-block:: v

      pub struct PrecompiledProgram {
      pub:
      	implied_module string
      	source string
      	features []string
      }

   :vtype:`PrecompiledProgram` is the C of an <embedded SQL C program>, and its implied
   module.

   .. vfield:: PrecompiledProgram.implied_module string

      :vfield:`implied_module <PrecompiledProgram.implied_module>` is the SQL-client module that the program implies: its
      SQL statements, as a module definition that :vfunc:`compile_module`\ () compiles into
      C.

   .. vfield:: PrecompiledProgram.source string

      source is the C of the program, with each embedded SQL statement replaced by
      a call to the implied module.

   .. vfield:: PrecompiledProgram.features []string

      features are the Feature IDs outside of Core SQL that the program uses
      (see the SQL Flagging docs), sorted and without duplicates. The implied
      module does not need the language of a module (B112).

PreparedStmt
~~~~~~~~~~~~

.. vtype:: pub struct PreparedStmt

   .. code-block:: v

      pub struct PreparedStmt {
      	// ... private fields
      }

   A prepared statement is compiled and validated, but not executed. You can
   then execute it with a value for each dynamic parameter ("?") in the
   statement, named by its position: "?1", "?2" and so on. Each execution needs
   all of them.

   A prepared statement is not deallocated when an SQL-transaction ends, so you
   can still execute it after a COMMIT or ROLLBACK.

   .. vfunc:: pub fn (mut p PreparedStmt) query(params map[string]Value) !Result

      query executes the prepared statement, with a value in params for each
      dynamic parameter (see :vfunc:`dynamic_parameter_count <PreparedStmt.dynamic_parameter_count>`).

   .. vfunc:: pub fn (p PreparedStmt) dynamic_parameter_count() int

      :vfunc:`dynamic_parameter_count <PreparedStmt.dynamic_parameter_count>` is the number of dynamic parameters ("?") in the
      statement. Their values are the params "?1", "?2" and so on.

   .. vfunc:: pub fn (p PreparedStmt) dynamic_parameter_type(position int) ?Type

      :vfunc:`dynamic_parameter_type <PreparedStmt.dynamic_parameter_type>` is the data type of the dynamic parameter at a
      position (the first is 1). The place where the statement uses it sets its
      type, such as the type of the column in "x = ?". vsql casts the value that it
      is given to that type. It is none if the type is not known until it has a
      value, which is the type of that value.

   .. vfunc:: pub fn (p PreparedStmt) command_function() (string, int)

      :vfunc:`command_function <PreparedStmt.command_function>` returns the identifier and code of the statement, from
      Table 39, "SQL-statement codes" in ISO/IEC 9075-2 (the COMMAND_FUNCTION and
      DYNAMIC_FUNCTION of a diagnostics area). A query is a
      <dynamic select statement> ("SELECT CURSOR"). EXPLAIN, DECLARE CURSOR,
      CREATE INDEX, DROP INDEX, VACUUM, SHOW CREATE, SHOW STORAGE, SET COSTS,
      SET OPTIMIZATIONS, SET EXTENSIONS and COMMENT are not standard statements, so
      their codes are negative.

   .. vfunc:: pub fn (p PreparedStmt) positioned_cursor() string

      :vfunc:`positioned_cursor <PreparedStmt.positioned_cursor>` returns the name of the cursor that a positioned DELETE or
      UPDATE references (as the name of the cursor, not as it was written), or an
      empty string for any other statement.

   .. vfunc:: pub fn (p PreparedStmt) rollback_savepoint() string

      :vfunc:`rollback_savepoint <PreparedStmt.rollback_savepoint>` returns the name of the savepoint of a ROLLBACK TO
      SAVEPOINT, or an empty string for any other statement (and for a ROLLBACK
      without TO SAVEPOINT).

   .. vfunc:: pub fn (mut p PreparedStmt) columns(params map[string]Value) ![]Column

      columns returns the columns of the result of a query (it does not execute
      it), or none for a statement that does not return rows. For a CALL, they are
      the OUT and INOUT parameters of the procedure. Like query, params
      must have a value for each parameter, which gives it a data type.

   .. vfunc:: pub fn (mut p PreparedStmt) resolve_names() !

      :vfunc:`resolve_names <PreparedStmt.resolve_names>` raises an error for a table or column that does not exist, but
      that a query, DECLARE CURSOR, INSERT, UPDATE or DELETE uses. Such a statement
      does not conform to the Syntax Rules. :vfunc:`resolve_names <PreparedStmt.resolve_names>` does not execute the
      statement, and it keeps nothing that it finds. Each execution resolves the
      names again, so the statement is still valid if a table is dropped and
      created again (or it raises the same error, if the table is gone).

      Each dynamic parameter is a NULL here, of its type if vsql knows it (see
      ``describe_parameters``), or otherwise CHARACTER VARYING. Any other error
      (such as for a type) can depend on the values of the dynamic parameters, so
      it is left for when the statement executes. vsql checks a schema statement
      (such as CREATE TABLE or DROP TABLE) only when it executes. A positioned
      UPDATE or DELETE also uses a cursor, which may not be open yet.

      prepare does this, but not parse.

      ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 6.c

   .. vfunc:: pub fn (p PreparedStmt) features() []string

      features returns the Feature IDs outside of Core SQL that the statement uses
      (see the SQL Compliance docs), sorted and without duplicates. A statement
      that only uses Core SQL returns an empty array.

      The rules that depend on what a name refers to use the catalog as it is when
      this is called. It does not execute the statement.

      IDs that start with "V" are features that only vsql has, such as "V001-01"
      for EXPLAIN.

   .. vfunc:: pub fn (mut p PreparedStmt) open_cursor(name string, hold bool, params map[string]Value) !Result

      :vfunc:`open_cursor <PreparedStmt.open_cursor>` executes a query, like query, and opens a cursor with the name
      on its result. It is the same as a DECLARE CURSOR and OPEN (the cursor is
      holdable if hold is true). So a positioned DELETE or UPDATE (WHERE CURRENT OF
      name) can change the row that the cursor is on (see
      :vfunc:`Connection.position_cursor`). Use :vfunc:`Connection.remove_cursor` to remove the
      cursor when it is closed. This is the cursor of a dynamic select statement in
      the SQL/CLI (libvsql).

      The cursor closes when the transaction ends (a holdable cursor stays open
      after a commit), so open it in a transaction. The statement must
      be a query, which can end with an <updatability clause> (FOR READ ONLY, or
      FOR UPDATE with an optional list of the columns that a positioned UPDATE can
      set). Without one, the cursor is updatable if the query is simply updatable
      and has no ORDER BY.

      ISO/IEC 9075-2:2023, 14.3, <cursor specification>, Syntax Rules, 4 and 6

   .. vfunc:: pub fn (p PreparedStmt) call_parameters() ![]CallParameter

      :vfunc:`call_parameters <PreparedStmt.call_parameters>` returns the SQL parameter for each dynamic parameter of a
      CALL, in order. For all other statements, it is empty.

      If the mode of a :vtype:`CallParameter` is not input, the :vtype:`Result` of the CALL has a
      column with its value. The columns are in the same order.

   .. vfunc:: pub fn (p PreparedStmt) is_transaction_initiating() bool

      :vfunc:`is_transaction_initiating <PreparedStmt.is_transaction_initiating>` is true for a statement that starts an
      SQL-transaction when there is no SQL-transaction:

      - START TRANSACTION starts a transaction itself.
      - These statements do not start a transaction: the SQL-session statements,
        the connection statements, SET CONSTRAINTS, SET TRANSACTION, RELEASE
        SAVEPOINT and ROLLBACK TO SAVEPOINT.
      - A query is a <direct select statement: multiple rows>, which starts a
        transaction.

      ISO/IEC 9075-2:2023, 4.41.4, SQL-statements and transaction states

      ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 2.a and 2.b

Result
~~~~~~

.. vtype:: pub struct Result

   .. code-block:: v

      pub struct Result {
      pub:
      	columns []Column
      	elapsed_parse time.Duration
      	elapsed_exec time.Duration
      	elapsed_lock time.Duration
      	elapsed_io    time.Duration
      	elapsed_sleep time.Duration
      	msg string
      	// ... private fields
      }

   A :vtype:`Result` contains zero or more rows returned from a query.

   See :vfunc:`next <Result.next>`\ () for an example of how to iterate over the rows of a :vtype:`Result`.

   .. vfield:: Result.columns []Column

      columns are the columns of each row (even if there are no rows).

   .. vfield:: Result.elapsed_parse time.Duration

      :vfield:`elapsed_parse <Result.elapsed_parse>` is how long it took to parse (and compile) the statement
      before it was run.

   .. vfield:: Result.elapsed_exec time.Duration

      :vfield:`elapsed_exec <Result.elapsed_exec>` is how long it took to execute the statement.

   .. vfield:: Result.elapsed_lock time.Duration

      :vfield:`elapsed_lock <Result.elapsed_lock>` is how long the statement waited for locks, such as for
      the transaction of a different connection to end. It is part of the
      time of the statement, but not always part of :vfield:`elapsed_exec <Result.elapsed_exec>`. It is 0 for
      a statement that a different statement runs.

   .. vfield:: Result.elapsed_io time.Duration

      :vfield:`elapsed_io <Result.elapsed_io>` is how long the statement waited for the database files.
      That is the reads of pages that were not in memory, and the writes and
      syncs of its commit. :vfield:`elapsed_sleep <Result.elapsed_sleep>` is how long SLEEP waited. Like
      :vfield:`elapsed_lock <Result.elapsed_lock>`, they are part of the time of the statement. They are 0
      for a statement that a different statement runs.

   .. vfield:: Result.elapsed_sleep time.Duration

   .. vfield:: Result.msg string

      msg is the status of a statement that does not return rows, such as
      "CREATE TABLE 1" or "INSERT 3". It is empty for a query, and a statement
      with a msg has no columns or rows. The exception is a CALL of a procedure
      with OUT or INOUT parameters. It has one row with their values.

   .. vfunc:: pub fn (mut r Result) next() ?Row

      next gives the iteration for V. Use it like::

        for row in result { }

Row
~~~

.. vtype:: struct Row

   A :vtype:`Row` is a row of a :vtype:`Result`, with a value for each column, see :vfunc:`Result.next`.

   .. vfunc:: pub fn (r Row) get_null(name string) !bool

      :vfunc:`get_null <Row.get_null>` returns true if the column name is NULL. It returns an error if the
      column does not exist.

   .. vfunc:: pub fn (r Row) get_f64(name string) !f64

      :vfunc:`get_f64 <Row.get_f64>` only works for columns that are numerical (DOUBLE PRECISION, FLOAT,
      REAL and other numeric types). If the value is NULL, it returns 0. See
      :vfunc:`get_null <Row.get_null>`\ ().

   .. vfunc:: pub fn (r Row) get_int(name string) !int

      :vfunc:`get_int <Row.get_int>` only works for columns that are integers (SMALLINT, INTEGER or
      BIGINT). If the value is NULL, it returns 0. See :vfunc:`get_null <Row.get_null>`\ ().

   .. vfunc:: pub fn (r Row) get_string(name string) !string

      :vfunc:`get_string <Row.get_string>` is the most flexible getter. It tries to coerce the value (also
      values that are not strings, such as numbers, booleans and NULL) into a
      string.

      It returns an error if the column does not exist, or if it is a large value
      (see :vfunc:`get_lob <Row.get_lob>`) that vsql cannot read anymore.

   .. vfunc:: pub fn (r Row) get_lob(name string) !Lob

      :vfunc:`get_lob <Row.get_lob>` returns a reader for a character string or binary string value, which
      only reads the part of the value that you ask for. It is for a CHARACTER
      LARGE OBJECT or BINARY LARGE OBJECT, which vsql does not read with the row
      when it is long (only when it is used). But you can read any string this way.
      A JSON is not a string (use :vfunc:`get_string <Row.get_string>` for its JSON text).

   .. vfunc:: pub fn (r Row) get_bool(name string) !Boolean

      :vfunc:`get_bool <Row.get_bool>` only works on a BOOLEAN value. A NULL value is UNKNOWN.

      It returns an error if the type is not a BOOLEAN, or the column name does not
      exist.

   .. vfunc:: pub fn (r Row) get_column(column Column) !Value

      :vfunc:`get_column <Row.get_column>` returns the value of a column in a :vtype:`Result`. Unlike get, this works
      when the result has more than one column with the same name.

   .. vfunc:: pub fn (r Row) get(name string) !Value

      get returns the value of a column. It is an error if the column does not
      exist. The error suggests a column with the same name in a different case.

SQLType
~~~~~~~

.. vtype:: pub enum SQLType

   .. code-block:: v

      pub enum SQLType {
      	is_bigint                      // BIGINT
      	is_boolean                     // BOOLEAN
      	is_character                   // CHARACTER(n), CHAR(n), CHARACTER and CHAR
      	is_double_precision            // DOUBLE PRECISION, FLOAT and FLOAT(n)
      	is_integer                     // INTEGER and INT
      	is_real                        // REAL
      	is_smallint                    // SMALLINT
      	is_varchar                     // CHARACTER VARYING, CHAR VARYING and VARCHAR
      	is_date                        // DATE
      	is_time_without_time_zone      // TIME, TIME WITHOUT TIME ZONE
      	is_time_with_time_zone         // TIME WITH TIME ZONE
      	is_timestamp_without_time_zone // TIMESTAMP, TIMESTAMP WITHOUT TIME ZONE
      	is_timestamp_with_time_zone    // TIMESTAMP WITH TIME ZONE
      	is_decimal                     // DECIMAL
      	is_numeric                     // NUMERIC
      	is_clob                        // CHARACTER LARGE OBJECT, CHAR LARGE OBJECT and CLOB
      	is_binary                      // BINARY(n) and BINARY
      	is_varbinary                   // BINARY VARYING(n) and VARBINARY(n)
      	is_blob                        // BINARY LARGE OBJECT and BLOB
      	is_decfloat                    // DECFLOAT(p) and DECFLOAT
      	is_interval_year_month         // INTERVAL YEAR, MONTH or YEAR TO MONTH
      	is_interval_day_time           // INTERVAL DAY, HOUR, MINUTE, SECOND or a range of them
      	is_json                        // JSON
      }

   :vtype:`SQLType` is the fundamental SQL type, without its size or precision.

Schema
~~~~~~

.. vtype:: pub struct Schema

   .. code-block:: v

      pub struct Schema {
      pub:
      	name string
      	is_virtual bool
      	// ... private fields
      }

   A :vtype:`Schema` is a schema of a catalog, see :vfunc:`CatalogConnection.schemas`.

   .. vfield:: Schema.name string

      name is the name of the schema, which is case-sensitive.

   .. vfield:: Schema.is_virtual bool

      :vfield:`is_virtual <Schema.is_virtual>` is true for a virtual schema, such as INFORMATION_SCHEMA, which
      only has virtual tables. It is not stored in the file.

Sequence
~~~~~~~~

.. vtype:: pub struct Sequence

   .. code-block:: v

      pub struct Sequence {
      pub mut:
      	name Identifier
      	typ Type
      	start_value i64
      	current_value i64
      	increment_by i64
      	cycle bool
      	has_min_value bool
      	min_value i64
      	has_max_value bool
      	max_value i64
      	// ... private fields
      }

   A SEQUENCE definition, which is the sequence generator descriptor. The current
   base value is :vfield:`current_value <Sequence.current_value>` plus :vfield:`increment_by <Sequence.increment_by>` when the sequence is unused,
   otherwise the next value after :vfield:`current_value <Sequence.current_value>`.

   ISO/IEC 9075-2:2023, 9.36, Creation of a sequence generator, General Rules, 2

   .. vfield:: Sequence.name Identifier

      name contains the other parts such as the schema.

   .. vfield:: Sequence.typ Type

      typ is the data type of the values, which is an exact numeric type with a
      scale of 0 (zero). It is BIGINT unless the sequence was created with
      "AS <data type>". Values are always kept as an i64, so a NUMERIC or
      DECIMAL with a larger precision is still limited to the range of a BIGINT.

   .. vfield:: Sequence.start_value i64

      :vfield:`start_value <Sequence.start_value>` is the START WITH value. If START WITH is not given, it is
      the minimum value (or the maximum value for a descending sequence), which
      is 1 (or -1) without a MINVALUE (or MAXVALUE). "ALTER SEQUENCE ...
      RESTART" uses it.

   .. vfield:: Sequence.current_value i64

      :vfield:`current_value <Sequence.current_value>` is the current value, before "NEXT VALUE FOR" increments
      it.

   .. vfield:: Sequence.increment_by i64

      :vfield:`increment_by <Sequence.increment_by>` is added for each next value and defaults to 1.

   .. vfield:: Sequence.cycle bool

      cycle lets the sequence repeat after it reaches MAXVALUE. It is off by
      default.

   .. vfield:: Sequence.has_min_value bool

      :vfield:`has_min_value <Sequence.has_min_value>` is true when a MINVALUE is set. Otherwise, the minimum
      value is implicit, see ``min``.

   .. vfield:: Sequence.min_value i64

      :vfield:`min_value <Sequence.min_value>` is the smallest permitted value of the sequence (inclusive).
      The MINVALUE is optional.

   .. vfield:: Sequence.has_max_value bool

      :vfield:`has_max_value <Sequence.has_max_value>` is true when a MAXVALUE is set. Otherwise, the maximum
      value is implicit, see ``max``.

   .. vfield:: Sequence.max_value i64

      :vfield:`max_value <Sequence.max_value>` is the largest permitted value of the sequence (inclusive). The
      MAXVALUE is optional.

   .. vfunc:: pub fn (s Sequence) str() string

      str returns the CREATE SEQUENCE definition (with the semicolon at the end)
      like::

        CREATE SEQUENCE "PUBLIC"."foo" START WITH 12 MINVALUE 10;

   .. vfunc:: pub fn (s Sequence) next_value() ?i64

      :vfunc:`next_value <Sequence.next_value>` returns the value that "NEXT VALUE FOR" will return next, or none
      if the sequence went past its limit. Then "NEXT VALUE FOR" either starts
      again (CYCLE) or raises an error.

      ISO/IEC 9075-2:2023, 9.35, Generation of the next value of a sequence generator, General Rules, 3

Server
~~~~~~

.. vtype:: pub struct Server

   .. code-block:: v

      @[heap]
      pub struct Server {
      	// ... private fields
      }

   :vtype:`Server` accepts connections from PostgreSQL clients, see :vfunc:`new_server`.

   .. vfunc:: pub fn (mut s Server) start() !

      start listens for clients and serves them until :vfunc:`stop <Server.stop>`\ () is called.

   .. vfunc:: pub fn (mut s Server) listen() !

      listen starts to listen on the port, but the server does not accept clients
      until you call :vfunc:`serve <Server.serve>`\ ().

   .. vfunc:: pub fn (s &Server) address() !string

      address is the address and port that the server listens on, such as
      "127.0.0.1:3210" or "[::]:3210".

   .. vfunc:: pub fn (s &Server) port() !int

      port is the port that the server listens on, which is only known after
      :vfunc:`listen <Server.listen>`\ () when :vfield:`ServerOptions.port` is 0.

   .. vfunc:: pub fn (mut s Server) serve() !

      serve accepts clients until :vfunc:`stop <Server.stop>`\ () is called. Each client is handled in its
      own thread.

   .. vfunc:: pub fn (mut s Server) stop() !

      stop stops accepting new clients. Clients that are already connected are not
      disconnected.

ServerOptions
~~~~~~~~~~~~~

.. vtype:: pub struct ServerOptions

   .. code-block:: v

      pub struct ServerOptions {
      pub:
      	db_file string
      	host string
      	port int
      	verbose bool
      	connect ConnectFn = unsafe { nil }
      	ignore_pg_set bool
      	rewrite_pg_syntax bool
      	lower_case_names bool
      }

   :vtype:`ServerOptions` are the options for :vfunc:`new_server`.

   .. vfield:: ServerOptions.db_file string

      :vfield:`db_file <ServerOptions.db_file>` is opened for every client, unless connect is set.

   .. vfield:: ServerOptions.host string

      host is the address to listen on. If it is empty, the server uses
      ``127.0.0.1``, which only accepts clients on the same machine. Use
      ``0.0.0.0`` (every IPv4 interface) or ``::`` (every interface) to accept
      clients from other machines. An IPv6 address does not need brackets.

   .. vfield:: ServerOptions.port int

      port to listen on. If it is 0, the server uses any free port, see
      :vfunc:`Server.port`\ ().

   .. vfield:: ServerOptions.verbose bool

      verbose prints every message in and out of the server.

   .. vfield:: ServerOptions.connect ConnectFn = unsafe { nil }

      connect opens the database for each client, instead of :vfield:`db_file <ServerOptions.db_file>`. Use it to
      configure the connection (such as with :vfunc:`Connection.create_function`), or to
      choose the database from the name that the client connected with. The
      server closes the connection when the client disconnects.

   .. vfield:: ServerOptions.ignore_pg_set bool

      :vfield:`ignore_pg_set <ServerOptions.ignore_pg_set>` replies "SET" to a PostgreSQL SET of a run-time parameter,
      such as "SET LOCAL search_path TO public", but does not run it. These are
      not valid SQL, but many PostgreSQL clients send them. A SET of
      anything in the SQL standard (such as SET SCHEMA) still runs.

   .. vfield:: ServerOptions.rewrite_pg_syntax bool

      :vfield:`rewrite_pg_syntax <ServerOptions.rewrite_pg_syntax>` changes the PostgreSQL syntax that clients use to read the
      system catalog (such as ``pg_class``) into SQL before it runs.

   .. vfield:: ServerOptions.lower_case_names bool

      :vfield:`lower_case_names <ServerOptions.lower_case_names>` sends the name of a column in lower case if it has no
      lower case letters (such as a name that was not quoted), like PostgreSQL
      does. Clients find the columns of their catalog queries by these names.

SizingItem
~~~~~~~~~~

.. vtype:: pub struct SizingItem

   .. code-block:: v

      pub struct SizingItem {
      pub:
      	id int
      	name string
      	supported_value ?int
      	comments string
      }

   :vtype:`SizingItem` is a sizing item, which is a row of INFORMATION_SCHEMA.SQL_SIZING.

   .. vfield:: SizingItem.id int

      id is the SIZING_ID, which is also the code of the information type for
      SQLGetInfo.

   .. vfield:: SizingItem.name string

      name is the SIZING_NAME, such as "MAXIMUM COLUMN NAME LENGTH".

   .. vfield:: SizingItem.supported_value ?int

      :vfield:`supported_value <SizingItem.supported_value>` is the SUPPORTED_VALUE: the maximum, 0 (zero) if there
      is no maximum, or none if it does not apply.

   .. vfield:: SizingItem.comments string

      comments is the COMMENTS, which explains the value.

StatementRange
~~~~~~~~~~~~~~

.. vtype:: pub struct StatementRange

   .. code-block:: v

      pub struct StatementRange {
      pub:
      	start int
      	end int
      	first int
      }

   :vtype:`StatementRange` is where a statement is in a script.

   .. vfield:: StatementRange.start int

      start is the position after the semicolon before the statement.

   .. vfield:: StatementRange.end int

      end is the position of the semicolon of the statement.

   .. vfield:: StatementRange.first int

      first is the position of the first thing that is not white space or a
      comment.

Table
~~~~~

.. vtype:: pub struct Table

   .. code-block:: v

      pub struct Table {
      pub mut:
      	name Identifier
      	columns Columns
      	primary_key []string
      	is_virtual bool
      	// ... private fields
      }

   A :vtype:`Table` is the definition of a table, see :vfunc:`CatalogConnection.schema_tables`.

   .. vfield:: Table.name Identifier

      name is the name of the table, with the schema.

   .. vfield:: Table.columns Columns

      columns are the columns of the table, in order.

   .. vfield:: Table.primary_key []string

      :vfield:`primary_key <Table.primary_key>` are the names of the columns of the PRIMARY KEY, in order, or
      empty if the table does not have one.

   .. vfield:: Table.is_virtual bool

      :vfield:`is_virtual <Table.is_virtual>` is true for a virtual table (such as the views of the
      INFORMATION_SCHEMA), which is not stored in the file.

   .. vfunc:: pub fn (t Table) column_names() []string

      :vfunc:`column_names <Table.column_names>` returns the names of the columns, in order.

   .. vfunc:: pub fn (t Table) column(name string) !Column

      column finds a column by name, or returns an error 42703.

   .. vfunc:: pub fn (t Table) str() string

      str returns the CREATE TABLE statement, with the semicolon at the end. It is
      the same as the definition that is stored in the file.

Time
~~~~

.. vtype:: pub struct Time

   .. code-block:: v

      pub struct Time {
      pub mut:
      	typ Type
      	time_zone i16
      	t time.Time
      }

   :vtype:`Time` is the internal representation of time. It gives other conversions,
   such as to/from storage and to/from V's native ``time.Time``.

   .. vfield:: Time.typ Type

      typ is the type, where ``typ.size`` is the precision (0 to 6).

   .. vfield:: Time.time_zone i16

      :vfield:`time_zone <Time.time_zone>` is the offset from UTC in minutes (positive or negative).

   .. vfield:: Time.t time.Time

      t is the date and time as a V ``time.Time``.

Timer
~~~~~

.. vtype:: pub struct Timer

   .. code-block:: v

      pub struct Timer {
      	// ... private fields
      }

   :vtype:`Timer` uses the monotonic clock, which is much cheaper to read than the time
   of day (``time.now()`` and the difference of two ``time.Time`` both look up
   the local time zone).

   .. vfunc:: pub fn (t Timer) elapsed() time.Duration

      elapsed is the time since the timer started.

Type
~~~~

.. vtype:: pub struct Type

   .. code-block:: v

      pub struct Type {
      pub mut:
      	typ SQLType
      	size int
      	scale i16
      	not_null bool
      	octets bool
      	collation Collation
      	character_set string
      	distinct u32
      }

   :vtype:`Type` is a fully-qualified SQL type, such as the type of a column or a value.

   .. vfield:: Type.typ SQLType

      typ is the base SQL type.

   .. vfield:: Type.size int

      size is the size of the type, such as the length of a string or the
      precision of a number.

   .. vfield:: Type.scale i16

      scale is the scale of a numeric type.

   .. vfield:: Type.not_null bool

      :vfield:`not_null <Type.not_null>` is true for a NOT NULL type.

   .. vfield:: Type.octets bool

      octets is true when the size of a character string type is in octets
      (such as CHARACTER VARYING(10 OCTETS)) rather than characters.

   .. vfield:: Type.collation Collation

      collation is the collation of a character string type, and its collation
      derivation (see Collation). It is 0 for the default collation of the
      character set.

   .. vfield:: Type.character_set string

      :vfield:`character_set <Type.character_set>` is the name of the character set of a character string
      type (see CharacterSetName.type_name). It is a name in the
      INFORMATION_SCHEMA (see character_set_names), or the name and schema of
      a character set that CREATE CHARACTER SET created. It is empty if the
      type has no CHARACTER SET, which is UTF8.

   .. vfield:: Type.distinct u32

      distinct is the number of the distinct type (S011), or 0 for a predefined
      type (see DistinctNames). For a distinct type, the other fields are its
      source type, which is how vsql stores the value.

   .. vfunc:: pub fn (t Type) str() string

      str is the SQL representation, such as ``TIME(3) WITHOUT TIME ZONE``.

   .. vfunc:: pub fn (t Type) collation_name() (string, string)

      :vfunc:`collation_name <Type.collation_name>` is the schema and the name of the collation of a character
      string type, such as INFORMATION_SCHEMA and UCS_BASIC. A type without a
      collation has the default collation of its character set, which is
      UCS_BASIC.

   .. vfunc:: pub fn (t Type) uses_int() bool

      :vfunc:`uses_int <Type.uses_int>` is true if the value is stored as an int, see :vfunc:`Value.int_value`\ ().

   .. vfunc:: pub fn (t Type) uses_f64() bool

      :vfunc:`uses_f64 <Type.uses_f64>` is true if the value is stored as an f64, see :vfunc:`Value.f64_value`\ ().

   .. vfunc:: pub fn (t Type) uses_string() bool

      :vfunc:`uses_string <Type.uses_string>` is true if the value is stored as a string, see
      :vfunc:`Value.string_value`\ (). A JSON is stored as its encoding (see jsonb.v).

Value
~~~~~

.. vtype:: pub struct Value

   .. code-block:: v

      pub struct Value {
      pub:
      	typ Type
      	is_null bool
      	v InternalValue
      	// ... private fields
      }

   A :vtype:`Value` is a single SQL value (which may be NULL), with its :vtype:`Type` in ``typ``.

   .. vfield:: Value.typ Type

      typ is the type of the value.

   .. vfield:: Value.is_null bool

      :vfield:`is_null <Value.is_null>` is true for NULL, for every type (also BOOLEAN, where NULL is
      UNKNOWN).

   .. vfield:: Value.v InternalValue

      v is the value. Use one of the methods to read it, such as :vfunc:`int_value <Value.int_value>`\ () or
      :vfunc:`string_value <Value.string_value>`\ ().

   .. vfunc:: pub fn (v Value) literal() string

      literal returns the value as an SQL literal that gives the same value in a
      statement, such as ``'it''s'`` or ``DATE '2022-06-30'``.

   .. vfunc:: pub fn (v Value) str() string

      str is the string representation of the value. Each type has its own
      format. The null value is NULL (or UNKNOWN for a BOOLEAN),
      which is how "vsql cli" shows it.

   .. vfunc:: pub fn (v Value) bool_value() Boolean

      :vfunc:`bool_value <Value.bool_value>` is the value of a BOOLEAN. It is not defined for UNKNOWN (a NULL),
      so check :vfield:`is_null <Value.is_null>` first, or use is_true or is_false.

   .. vfunc:: pub fn (v Value) int_value() i64

      :vfunc:`int_value <Value.int_value>` is the value of a type that is stored as an integer (see
      :vfunc:`Type.uses_int`), such as an INTEGER.

   .. vfunc:: pub fn (v Value) f64_value() f64

      :vfunc:`f64_value <Value.f64_value>` is the value of a type that is stored as an f64 (see
      :vfunc:`Type.uses_f64`), such as a DOUBLE PRECISION.

   .. vfunc:: pub fn (v Value) string_value() string

      :vfunc:`string_value <Value.string_value>` is the value of a character string or binary string. vsql reads
      a large value (see ``LargeValue``) the first time. The value is empty if vsql
      cannot read it, such as when another transaction changed the row and
      committed before the read. :vfunc:`Row.get_string` and :vfunc:`Row.get_lob` return that error
      instead.

   .. vfunc:: pub fn (v Value) time_value() Time

      :vfunc:`time_value <Value.time_value>` is the value of a DATE, TIME or TIMESTAMP, or the zero :vtype:`Time` for
      NULL.

   .. vfunc:: pub fn (v Value) numeric_value() Numeric

      :vfunc:`numeric_value <Value.numeric_value>` is the value of a NUMERIC or DECIMAL, or zero for NULL.

VirtualTable
~~~~~~~~~~~~

.. vtype:: pub struct VirtualTable

   .. code-block:: v

      pub struct VirtualTable {
      	// ... private fields
      }

   A :vtype:`VirtualTable` is the argument of the function that gives the rows of a
   virtual table (see :vfunc:`Connection.create_virtual_table`). It adds the rows with
   :vfunc:`next_values <VirtualTable.next_values>`, and ends the table with :vfunc:`done <VirtualTable.done>`\ ().

   .. vfunc:: pub fn (mut v VirtualTable) next_values(values []Value)

      :vfunc:`next_values <VirtualTable.next_values>` adds a row, with a value for each column, in order. vsql casts
      each value to the type of its column, like an INSERT (see
      VirtualTableOperation). If the number of values is not the number of
      columns, the table ends, and the statement that reads it fails.

   .. vfunc:: pub fn (mut v VirtualTable) done()

      done ends the table, so vsql does not call the function again until the
      table is read again. The rows that it added are still used.

   .. vfunc:: pub fn (v VirtualTable) table() Table

      table is the definition of the virtual table (from its CREATE TABLE), with
      each column fully qualified.

VirtualTableProviderFn
~~~~~~~~~~~~~~~~~~~~~~

.. vtype:: pub type VirtualTableProviderFn = fn (mut t VirtualTable) !

   A :vtype:`VirtualTableProviderFn` is the function that gives the rows of a virtual
   table (see :vfunc:`Connection.create_virtual_table`). Each time that a statement reads
   the table, vsql calls the function until the function calls :vfunc:`VirtualTable.done`.

SQLSTATE Errors
---------------

An error from vsql is one of these types. To examine the type, use ``is``,
such as ``err is vsql.SQLState42P01``. All of the types embed
:vtype:`SQLState`. :doc:`sqlstate` gives the meaning of each SQLSTATE.

.. vtype:: pub struct SQLState

   .. code-block:: v

      pub struct SQLState {
      	// ... private fields
      }

   :vtype:`SQLState` is a compatible V error. It contains a human-readable message and
   the SQLSTATE code.

.. vtype:: pub struct SQLState01001

   .. code-block:: v

      pub struct SQLState01001 {
      	// ... private fields
      }

   :vtype:`SQLState01001` is SQLSTATE 01001, cursor operation conflict (a warning). A
   statement changes a row that another statement also changed while a cursor
   is open. cursor_name is the cursor that caused it.

   ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 4.e

   See :ref:`01001 <sqlstate:\`\`01001\`\` cursor operation conflict>` for its causes.

.. vtype:: pub struct SQLState01003

   .. code-block:: v

      pub struct SQLState01003 {
      	// ... private fields
      }

   :vtype:`SQLState01003` is SQLSTATE 01003, null value eliminated in set function
   (a warning).

   See :ref:`01003 <sqlstate:\`\`01003\`\` null value eliminated in set function>` for its causes.

.. vtype:: pub struct SQLState01004

   .. code-block:: v

      pub struct SQLState01004 {
      	// ... private fields
      }

   :vtype:`SQLState01004` is SQLSTATE 01004, string data, right truncation (a warning).
   For example, a CAST removed characters that were not spaces.

   See :ref:`01004 <sqlstate:\`\`01004\`\` string data, right truncation>` for its causes.

.. vtype:: pub struct SQLState01012

   .. code-block:: v

      pub struct SQLState01012 {
      	// ... private fields
      }

   :vtype:`SQLState01012` is SQLSTATE 01012, invalid number of conditions (a warning).

   See :ref:`01012 <sqlstate:\`\`01012\`\` invalid number of conditions>` for its causes.

.. vtype:: pub struct SQLState02000

   .. code-block:: v

      pub struct SQLState02000 {
      	// ... private fields
      }

   :vtype:`SQLState02000` is SQLSTATE 02000, no data (a completion condition, not an
   error). For example, an UPDATE or DELETE did not identify a row, or a FETCH
   moved after the last row.

   See :ref:`02000 <sqlstate:\`\`02000\`\` no data>` for its causes.

.. vtype:: pub struct SQLState07006

   .. code-block:: v

      pub struct SQLState07006 {
      	// ... private fields
      }

   :vtype:`SQLState07006` is SQLSTATE 07006, restricted data type attribute violation.
   vsql cannot cast the value of a dynamic parameter to the data type of the
   dynamic parameter.

   ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 6.c.ii.2.A

   See :ref:`07006 <sqlstate:\`\`07006\`\` restricted data type attribute violation>` for its causes.

.. vtype:: pub struct SQLState08001

   .. code-block:: v

      pub struct SQLState08001 {
      	// ... private fields
      }

   :vtype:`SQLState08001` is SQLSTATE 08001, sql-client unable to establish
   sql-connection.

   See :ref:`08001 <sqlstate:\`\`08001\`\` sql-client unable to establish sql-connection>` for its causes.

.. vtype:: pub struct SQLState08002

   .. code-block:: v

      pub struct SQLState08002 {
      	// ... private fields
      }

   :vtype:`SQLState08002` is SQLSTATE 08002, connection name in use.

   See :ref:`08002 <sqlstate:\`\`08002\`\` connection name in use>` for its causes.

.. vtype:: pub struct SQLState08003

   .. code-block:: v

      pub struct SQLState08003 {
      	// ... private fields
      }

   :vtype:`SQLState08003` is SQLSTATE 08003, connection does not exist.

   See :ref:`08003 <sqlstate:\`\`08003\`\` connection does not exist>` for its causes.

.. vtype:: pub struct SQLState0A000

   .. code-block:: v

      pub struct SQLState0A000 {
      	// ... private fields
      }

   :vtype:`SQLState0A000` is SQLSTATE 0A000, feature not supported, such as a file that
   needs a different version of vsql to be opened.

   See :ref:`0A000 <sqlstate:\`\`0A000\`\` feature not supported>` for its causes.

.. vtype:: pub struct SQLState0B000

   .. code-block:: v

      pub struct SQLState0B000 {
      	// ... private fields
      }

   :vtype:`SQLState0B000` is SQLSTATE 0B000, invalid transaction initiation.

   See :ref:`0B000 <sqlstate:\`\`0B000\`\` invalid transaction initiation>` for its causes.

.. vtype:: pub struct SQLState0F001

   .. code-block:: v

      pub struct SQLState0F001 {
      	// ... private fields
      }

   :vtype:`SQLState0F001` is SQLSTATE 0F001, invalid LOB locator. Either vsql cannot
   read a large value, or a locator is not valid. A large value is not
   available after a different transaction changed its row and committed. Then
   vsql removed the version of the row that had the value.

   See :ref:`0F001 <sqlstate:\`\`0F001\`\` invalid LOB locator>` for its causes.

.. vtype:: pub struct SQLState21000

   .. code-block:: v

      pub struct SQLState21000 {
      	// ... private fields
      }

   :vtype:`SQLState21000` is SQLSTATE 21000, cardinality violation. For example, a scalar
   subquery returned more than one row.

   See :ref:`21000 <sqlstate:\`\`21000\`\` cardinality violation>` for its causes.

.. vtype:: pub struct SQLState22001

   .. code-block:: v

      pub struct SQLState22001 {
      	// ... private fields
      }

   :vtype:`SQLState22001` is SQLSTATE 22001, string data right truncation - the character
   value is too long for the destination.

   See :ref:`22001 <sqlstate:\`\`22001\`\` string data right truncation>` for its causes.

.. vtype:: pub struct SQLState22003

   .. code-block:: v

      pub struct SQLState22003 {
      	// ... private fields
      }

   :vtype:`SQLState22003` is SQLSTATE 22003, numeric value out of range.

   See :ref:`22003 <sqlstate:\`\`22003\`\` numeric value out of range>` for its causes.

.. vtype:: pub struct SQLState22004

   .. code-block:: v

      pub struct SQLState22004 {
      	// ... private fields
      }

   :vtype:`SQLState22004` is SQLSTATE 22004: a value that must not be NULL is NULL.

   See :ref:`22004 <sqlstate:\`\`22004\`\` null value not allowed>` for its causes.

.. vtype:: pub struct SQLState22006

   .. code-block:: v

      pub struct SQLState22006 {
      	// ... private fields
      }

   :vtype:`SQLState22006` is SQLSTATE 22006, invalid interval format. A character string
   cast to an interval is not an interval literal, or an <unquoted interval
   string> of its type.

   See :ref:`22006 <sqlstate:\`\`22006\`\` invalid interval format>` for its causes.

.. vtype:: pub struct SQLState22007

   .. code-block:: v

      pub struct SQLState22007 {
      	// ... private fields
      }

   :vtype:`SQLState22007` is SQLSTATE 22007, invalid datetime format.

   See :ref:`22007 <sqlstate:\`\`22007\`\` invalid datetime format>` for its causes.

.. vtype:: pub struct SQLState22008

   .. code-block:: v

      pub struct SQLState22008 {
      	// ... private fields
      }

   :vtype:`SQLState22008` is SQLSTATE 22008, datetime field overflow. Datetime arithmetic
   gives a date that does not exist (such as 2021-02-31), or a year that is not
   between 1 and 9999.

   See :ref:`22008 <sqlstate:\`\`22008\`\` datetime field overflow>` for its causes.

.. vtype:: pub struct SQLState22009

   .. code-block:: v

      pub struct SQLState22009 {
      	// ... private fields
      }

   :vtype:`SQLState22009` is SQLSTATE 22009, invalid time zone displacement value: a time
   zone is out of range (see min_time_zone_displacement).

   See :ref:`22009 <sqlstate:\`\`22009\`\` invalid time zone displacement value>` for its causes.

.. vtype:: pub struct SQLState2200B

   .. code-block:: v

      pub struct SQLState2200B {
      	// ... private fields
      }

   :vtype:`SQLState2200B` is SQLSTATE 2200B, escape character conflict: the ESCAPE of a
   SIMILAR TO is ":" and the pattern has a character class, such as "[:ALPHA:]".

   See :ref:`2200B <sqlstate:\`\`2200B\`\` escape character conflict>` for its causes.

.. vtype:: pub struct SQLState2200C

   .. code-block:: v

      pub struct SQLState2200C {
      	// ... private fields
      }

   :vtype:`SQLState2200C` is SQLSTATE 2200C, invalid use of escape character. The ESCAPE
   of a SIMILAR TO is a special character, and the pattern uses it other than to
   escape a character.

   See :ref:`2200C <sqlstate:\`\`2200C\`\` invalid use of escape character>` for its causes.

.. vtype:: pub struct SQLState2200D

   .. code-block:: v

      pub struct SQLState2200D {
      	// ... private fields
      }

   :vtype:`SQLState2200D` is SQLSTATE 2200D, invalid escape octet: the ESCAPE of a LIKE
   of binary strings is not one octet.

   See :ref:`2200D <sqlstate:\`\`2200D\`\` invalid escape octet>` for its causes.

.. vtype:: pub struct SQLState2200H

   .. code-block:: v

      pub struct SQLState2200H {
      	// ... private fields
      }

   :vtype:`SQLState2200H` is SQLSTATE 2200H, sequence generator limit exceeded.

   See :ref:`2200H <sqlstate:\`\`2200H\`\` sequence generator limit exceeded>` for its causes.

.. vtype:: pub struct SQLState2200P

   .. code-block:: v

      pub struct SQLState2200P {
      	// ... private fields
      }

   :vtype:`SQLState2200P` is SQLSTATE 2200P, interval value out of range: the SUM or AVG
   of intervals does not fit in an interval.

   See :ref:`2200P <sqlstate:\`\`2200P\`\` interval value out of range>` for its causes.

.. vtype:: pub struct SQLState22011

   .. code-block:: v

      pub struct SQLState22011 {
      	// ... private fields
      }

   :vtype:`SQLState22011` is SQLSTATE 22011, substring error.

   See :ref:`22011 <sqlstate:\`\`22011\`\` substring error>` for its causes.

.. vtype:: pub struct SQLState22012

   .. code-block:: v

      pub struct SQLState22012 {
      	// ... private fields
      }

   :vtype:`SQLState22012` is SQLSTATE 22012, divide by zero.

   See :ref:`22012 <sqlstate:\`\`22012\`\` division by zero>` for its causes.

.. vtype:: pub struct SQLState22015

   .. code-block:: v

      pub struct SQLState22015 {
      	// ... private fields
      }

   :vtype:`SQLState22015` is SQLSTATE 22015, interval field overflow: an interval has
   more digits in its leading field than the leading field precision of its
   type.

   See :ref:`22015 <sqlstate:\`\`22015\`\` interval field overflow>` for its causes.

.. vtype:: pub struct SQLState22018

   .. code-block:: v

      pub struct SQLState22018 {
      	// ... private fields
      }

   :vtype:`SQLState22018` is SQLSTATE 22018, invalid character value for cast.

   See :ref:`22018 <sqlstate:\`\`22018\`\` invalid character value for cast>` for its causes.

.. vtype:: pub struct SQLState22019

   .. code-block:: v

      pub struct SQLState22019 {
      	// ... private fields
      }

   :vtype:`SQLState22019` is SQLSTATE 22019, invalid escape character: the ESCAPE of a
   LIKE is not exactly one character.

   See :ref:`22019 <sqlstate:\`\`22019\`\` invalid escape character>` for its causes.

.. vtype:: pub struct SQLState2201B

   .. code-block:: v

      pub struct SQLState2201B {
      	// ... private fields
      }

   :vtype:`SQLState2201B` is SQLSTATE 2201B, invalid regular expression.

   See :ref:`2201B <sqlstate:\`\`2201B\`\` invalid regular expression>` for its causes.

.. vtype:: pub struct SQLState2201E

   .. code-block:: v

      pub struct SQLState2201E {
      	// ... private fields
      }

   :vtype:`SQLState2201E` is SQLSTATE 2201E, invalid argument for natural logarithm.

   See :ref:`2201E <sqlstate:\`\`2201E\`\` invalid argument for natural logarithm>` for its causes.

.. vtype:: pub struct SQLState2201F

   .. code-block:: v

      pub struct SQLState2201F {
      	// ... private fields
      }

   :vtype:`SQLState2201F` is SQLSTATE 2201F, invalid argument for power function.

   See :ref:`2201F <sqlstate:\`\`2201F\`\` invalid argument for power function>` for its causes.

.. vtype:: pub struct SQLState2201G

   .. code-block:: v

      pub struct SQLState2201G {
      	// ... private fields
      }

   :vtype:`SQLState2201G` is SQLSTATE 2201G, invalid argument for width bucket function.

   See :ref:`2201G <sqlstate:\`\`2201G\`\` invalid argument for width bucket function>` for its causes.

.. vtype:: pub struct SQLState2201S

   .. code-block:: v

      pub struct SQLState2201S {
      	// ... private fields
      }

   :vtype:`SQLState2201S` is SQLSTATE 2201S, invalid XQuery regular expression: the
   pattern of a regex function (such as OCCURRENCES_REGEX) is not an XQuery
   regular expression.

   See :ref:`2201S <sqlstate:\`\`2201S\`\` invalid XQuery regular expression>` for its causes.

.. vtype:: pub struct SQLState2201T

   .. code-block:: v

      pub struct SQLState2201T {
      	// ... private fields
      }

   :vtype:`SQLState2201T` is SQLSTATE 2201T, invalid XQuery option flag. The FLAG of a
   regex function (such as OCCURRENCES_REGEX) has a character that is not one
   of "s", "m", "i", "x" and "q".

   See :ref:`2201T <sqlstate:\`\`2201T\`\` invalid XQuery option flag>` for its causes.

.. vtype:: pub struct SQLState2201U

   .. code-block:: v

      pub struct SQLState2201U {
      	// ... private fields
      }

   :vtype:`SQLState2201U` is SQLSTATE 2201U. TRANSLATE_REGEX found an empty match to
   replace, or its pattern matches an empty string.

   See :ref:`2201U <sqlstate:\`\`2201U\`\` attempt to replace a zero-length string>` for its causes.

.. vtype:: pub struct SQLState2201V

   .. code-block:: v

      pub struct SQLState2201V {
      	// ... private fields
      }

   :vtype:`SQLState2201V` is SQLSTATE 2201V, invalid XQuery replacement string. The
   replacement of TRANSLATE_REGEX has a "\" that is not before "\" or "$", or
   a "$" that is not before a digit.

   See :ref:`2201V <sqlstate:\`\`2201V\`\` invalid XQuery replacement string>` for its causes.

.. vtype:: pub struct SQLState2201W

   .. code-block:: v

      pub struct SQLState2201W {
      	// ... private fields
      }

   :vtype:`SQLState2201W` is SQLSTATE 2201W, invalid row count in fetch first clause.

   See :ref:`2201W <sqlstate:\`\`2201W\`\` invalid row count in fetch first clause>` for its causes.

.. vtype:: pub struct SQLState2201X

   .. code-block:: v

      pub struct SQLState2201X {
      	// ... private fields
      }

   :vtype:`SQLState2201X` is SQLSTATE 2201X, invalid row count in result offset clause.

   See :ref:`2201X <sqlstate:\`\`2201X\`\` invalid row count in result offset clause>` for its causes.

.. vtype:: pub struct SQLState22021

   .. code-block:: v

      pub struct SQLState22021 {
      	// ... private fields
      }

   :vtype:`SQLState22021` is SQLSTATE 22021, character not in repertoire: READ_FILE read
   a file that is not UTF-8.

   See :ref:`22021 <sqlstate:\`\`22021\`\` character not in repertoire>` for its causes.

.. vtype:: pub struct SQLState22023

   .. code-block:: v

      pub struct SQLState22023 {
      	// ... private fields
      }

   :vtype:`SQLState22023` is SQLSTATE 22023, invalid parameter value. An argument of a
   function is not one that it accepts, such as CHR of a number that is not a
   Unicode code point.

   See :ref:`22023 <sqlstate:\`\`22023\`\` invalid parameter value>` for its causes.

.. vtype:: pub struct SQLState22025

   .. code-block:: v

      pub struct SQLState22025 {
      	// ... private fields
      }

   :vtype:`SQLState22025` is SQLSTATE 22025, invalid escape sequence: in a LIKE pattern,
   the character after the escape character is not "%", "_" or the escape
   character.

   See :ref:`22025 <sqlstate:\`\`22025\`\` invalid escape sequence>` for its causes.

.. vtype:: pub struct SQLState22027

   .. code-block:: v

      pub struct SQLState22027 {
      	// ... private fields
      }

   :vtype:`SQLState22027` is SQLSTATE 22027, trim error.

   See :ref:`22027 <sqlstate:\`\`22027\`\` trim error>` for its causes.

.. vtype:: pub struct SQLState22029

   .. code-block:: v

      pub struct SQLState22029 {
      	// ... private fields
      }

   :vtype:`SQLState22029` is SQLSTATE 22029, non-character in character string.

   See :ref:`22029 <sqlstate:\`\`22029\`\` non-character in character string>` for its causes.

.. vtype:: pub struct SQLState2202V

   .. code-block:: v

      pub struct SQLState2202V {
      	// ... private fields
      }

   :vtype:`SQLState2202V` is SQLSTATE 2202V, non-boolean SQL/JSON item.

   See :ref:`2202V <sqlstate:\`\`2202V\`\` non-boolean SQL/JSON item>` for its causes.

.. vtype:: pub struct SQLState2202W

   .. code-block:: v

      pub struct SQLState2202W {
      	// ... private fields
      }

   :vtype:`SQLState2202W` is SQLSTATE 2202W, non-date SQL/JSON item.

   See :ref:`2202W <sqlstate:\`\`2202W\`\` non-date SQL/JSON item>` for its causes.

.. vtype:: pub struct SQLState2202X

   .. code-block:: v

      pub struct SQLState2202X {
      	// ... private fields
      }

   :vtype:`SQLState2202X` is SQLSTATE 2202X, non-string SQL/JSON item.

   See :ref:`2202X <sqlstate:\`\`2202X\`\` non-string SQL/JSON item>` for its causes.

.. vtype:: pub struct SQLState2202Y

   .. code-block:: v

      pub struct SQLState2202Y {
      	// ... private fields
      }

   :vtype:`SQLState2202Y` is SQLSTATE 2202Y, non-time SQL/JSON item.

   See :ref:`2202Y <sqlstate:\`\`2202Y\`\` non-time SQL/JSON item>` for its causes.

.. vtype:: pub struct SQLState2202Z

   .. code-block:: v

      pub struct SQLState2202Z {
      	// ... private fields
      }

   :vtype:`SQLState2202Z` is SQLSTATE 2202Z, non-timestamp SQL/JSON item.

   See :ref:`2202Z <sqlstate:\`\`2202Z\`\` non-timestamp SQL/JSON item>` for its causes.

.. vtype:: pub struct SQLState22030

   .. code-block:: v

      pub struct SQLState22030 {
      	// ... private fields
      }

   :vtype:`SQLState22030` is SQLSTATE 22030, duplicate JSON object key value. It is the
   error of a JSON_OBJECT or JSON_OBJECTAGG that has WITH UNIQUE KEYS.

   See :ref:`22030 <sqlstate:\`\`22030\`\` duplicate JSON object key value>` for its causes.

.. vtype:: pub struct SQLState22031

   .. code-block:: v

      pub struct SQLState22031 {
      	// ... private fields
      }

   :vtype:`SQLState22031` is SQLSTATE 22031, invalid argument for SQL/JSON datetime function.

   See :ref:`22031 <sqlstate:\`\`22031\`\` invalid argument for SQL/JSON datetime function>` for its causes.

.. vtype:: pub struct SQLState22032

   .. code-block:: v

      pub struct SQLState22032 {
      	// ... private fields
      }

   :vtype:`SQLState22032` is SQLSTATE 22032, invalid JSON text.

   See :ref:`22032 <sqlstate:\`\`22032\`\` invalid JSON text>` for its causes.

.. vtype:: pub struct SQLState22033

   .. code-block:: v

      pub struct SQLState22033 {
      	// ... private fields
      }

   :vtype:`SQLState22033` is SQLSTATE 22033, invalid SQL/JSON subscript.

   See :ref:`22033 <sqlstate:\`\`22033\`\` invalid SQL/JSON subscript>` for its causes.

.. vtype:: pub struct SQLState22034

   .. code-block:: v

      pub struct SQLState22034 {
      	// ... private fields
      }

   :vtype:`SQLState22034` is SQLSTATE 22034, more than one SQL/JSON item.

   See :ref:`22034 <sqlstate:\`\`22034\`\` more than one SQL/JSON item>` for its causes.

.. vtype:: pub struct SQLState22035

   .. code-block:: v

      pub struct SQLState22035 {
      	// ... private fields
      }

   :vtype:`SQLState22035` is SQLSTATE 22035, no SQL/JSON item.

   See :ref:`22035 <sqlstate:\`\`22035\`\` no SQL/JSON item>` for its causes.

.. vtype:: pub struct SQLState22036

   .. code-block:: v

      pub struct SQLState22036 {
      	// ... private fields
      }

   :vtype:`SQLState22036` is SQLSTATE 22036, non-numeric SQL/JSON item.

   See :ref:`22036 <sqlstate:\`\`22036\`\` non-numeric SQL/JSON item>` for its causes.

.. vtype:: pub struct SQLState22037

   .. code-block:: v

      pub struct SQLState22037 {
      	// ... private fields
      }

   :vtype:`SQLState22037` is SQLSTATE 22037, non-unique keys in a JSON object. It is the
   error of JSON text with WITH UNIQUE KEYS.

   See :ref:`22037 <sqlstate:\`\`22037\`\` non-unique keys in a JSON object>` for its causes.

.. vtype:: pub struct SQLState22038

   .. code-block:: v

      pub struct SQLState22038 {
      	// ... private fields
      }

   :vtype:`SQLState22038` is SQLSTATE 22038, singleton SQL/JSON item required.

   See :ref:`22038 <sqlstate:\`\`22038\`\` singleton SQL/JSON item required>` for its causes.

.. vtype:: pub struct SQLState22039

   .. code-block:: v

      pub struct SQLState22039 {
      	// ... private fields
      }

   :vtype:`SQLState22039` is SQLSTATE 22039, SQL/JSON array not found.

   See :ref:`22039 <sqlstate:\`\`22039\`\` SQL/JSON array not found>` for its causes.

.. vtype:: pub struct SQLState2203A

   .. code-block:: v

      pub struct SQLState2203A {
      	// ... private fields
      }

   :vtype:`SQLState2203A` is SQLSTATE 2203A, SQL/JSON member not found.

   See :ref:`2203A <sqlstate:\`\`2203A\`\` SQL/JSON member not found>` for its causes.

.. vtype:: pub struct SQLState2203B

   .. code-block:: v

      pub struct SQLState2203B {
      	// ... private fields
      }

   :vtype:`SQLState2203B` is SQLSTATE 2203B, SQL/JSON number not found.

   See :ref:`2203B <sqlstate:\`\`2203B\`\` SQL/JSON number not found>` for its causes.

.. vtype:: pub struct SQLState2203C

   .. code-block:: v

      pub struct SQLState2203C {
      	// ... private fields
      }

   :vtype:`SQLState2203C` is SQLSTATE 2203C, SQL/JSON object not found.

   See :ref:`2203C <sqlstate:\`\`2203C\`\` SQL/JSON object not found>` for its causes.

.. vtype:: pub struct SQLState2203F

   .. code-block:: v

      pub struct SQLState2203F {
      	// ... private fields
      }

   :vtype:`SQLState2203F` is SQLSTATE 2203F, SQL/JSON scalar required.

   See :ref:`2203F <sqlstate:\`\`2203F\`\` SQL/JSON scalar required>` for its causes.

.. vtype:: pub struct SQLState2203G

   .. code-block:: v

      pub struct SQLState2203G {
      	// ... private fields
      }

   :vtype:`SQLState2203G` is SQLSTATE 2203G, SQL/JSON item cannot be cast to target type.

   See :ref:`2203G <sqlstate:\`\`2203G\`\` SQL/JSON item cannot be cast to target type>` for its causes.

.. vtype:: pub struct SQLState23001

   .. code-block:: v

      pub struct SQLState23001 {
      	// ... private fields
      }

   :vtype:`SQLState23001` is SQLSTATE 23001, restrict violation.

   See :ref:`23001 <sqlstate:\`\`23001\`\` restrict violation>` for its causes.

.. vtype:: pub struct SQLState23502

   .. code-block:: v

      pub struct SQLState23502 {
      	// ... private fields
      }

   :vtype:`SQLState23502` is SQLSTATE 23502, violates non-null constraint.

   See :ref:`23502 <sqlstate:\`\`23502\`\` violates not-null constraint>` for its causes.

.. vtype:: pub struct SQLState23503

   .. code-block:: v

      pub struct SQLState23503 {
      	// ... private fields
      }

   :vtype:`SQLState23503` is SQLSTATE 23503, violates foreign key constraint.

   See :ref:`23503 <sqlstate:\`\`23503\`\` violates foreign key constraint>` for its causes.

.. vtype:: pub struct SQLState23505

   .. code-block:: v

      pub struct SQLState23505 {
      	// ... private fields
      }

   :vtype:`SQLState23505` is SQLSTATE 23505, violates unique constraint.

   See :ref:`23505 <sqlstate:\`\`23505\`\` violates unique constraint>` for its causes.

.. vtype:: pub struct SQLState23514

   .. code-block:: v

      pub struct SQLState23514 {
      	// ... private fields
      }

   :vtype:`SQLState23514` is SQLSTATE 23514, violates check constraint.

   See :ref:`23514 <sqlstate:\`\`23514\`\` violates check constraint>` for its causes.

.. vtype:: pub struct SQLState24000

   .. code-block:: v

      pub struct SQLState24000 {
      	// ... private fields
      }

   :vtype:`SQLState24000` is SQLSTATE 24000, invalid cursor state: a cursor is not in the
   right state for a statement. An example is a FETCH of a cursor that is not
   open. cursor_name is that cursor.

   See :ref:`24000 <sqlstate:\`\`24000\`\` invalid cursor state>` for its causes.

.. vtype:: pub struct SQLState25001

   .. code-block:: v

      pub struct SQLState25001 {
      	// ... private fields
      }

   :vtype:`SQLState25001` is SQLSTATE 25001, invalid transaction state: active sql
   transaction.

   See :ref:`25001 <sqlstate:\`\`25001\`\` invalid transaction state: active sql transaction>` for its causes.

.. vtype:: pub struct SQLState25002

   .. code-block:: v

      pub struct SQLState25002 {
      	// ... private fields
      }

   :vtype:`SQLState25002` is SQLSTATE 25002, invalid transaction state: branch
   transaction already active.

   See :ref:`25002 <sqlstate:\`\`25002\`\` invalid transaction state: branch transaction already active>` for its causes.

.. vtype:: pub struct SQLState25003

   .. code-block:: v

      pub struct SQLState25003 {
      	// ... private fields
      }

   :vtype:`SQLState25003` is SQLSTATE 25003, invalid transaction state: inappropriate
   access mode for branch transaction.

   See :ref:`25003 <sqlstate:\`\`25003\`\` invalid transaction state: inappropriate access mode for branch transaction>` for its causes.

.. vtype:: pub struct SQLState25004

   .. code-block:: v

      pub struct SQLState25004 {
      	// ... private fields
      }

   :vtype:`SQLState25004` is SQLSTATE 25004, invalid transaction state: inappropriate
   isolation level for branch transaction.

   See :ref:`25004 <sqlstate:\`\`25004\`\` invalid transaction state: inappropriate isolation level for branch transaction>` for its causes.

.. vtype:: pub struct SQLState25005

   .. code-block:: v

      pub struct SQLState25005 {
      	// ... private fields
      }

   :vtype:`SQLState25005` is SQLSTATE 25005, invalid transaction state: no active sql
   transaction for branch transaction.

   See :ref:`25005 <sqlstate:\`\`25005\`\` invalid transaction state: no active sql transaction for branch transaction>` for its causes.

.. vtype:: pub struct SQLState25006

   .. code-block:: v

      pub struct SQLState25006 {
      	// ... private fields
      }

   :vtype:`SQLState25006` is SQLSTATE 25006, read-only sql transaction.

   See :ref:`25006 <sqlstate:\`\`25006\`\` read-only sql transaction>` for its causes.

.. vtype:: pub struct SQLState25008

   .. code-block:: v

      pub struct SQLState25008 {
      	// ... private fields
      }

   :vtype:`SQLState25008` is SQLSTATE 25008, held cursor requires same isolation level.

   See :ref:`25008 <sqlstate:\`\`25008\`\` held cursor requires same isolation level>` for its causes.

.. vtype:: pub struct SQLState27000

   .. code-block:: v

      pub struct SQLState27000 {
      	// ... private fields
      }

   :vtype:`SQLState27000` is SQLSTATE 27000, triggered data change violation. A
   referential action deletes a row that the same statement changed. Or, it
   changes a column that the statement changed, to a different value.

   See :ref:`27000 <sqlstate:\`\`27000\`\` triggered data change violation>` for its causes.

.. vtype:: pub struct SQLState28000

   .. code-block:: v

      pub struct SQLState28000 {
      	// ... private fields
      }

   :vtype:`SQLState28000` is SQLSTATE 28000, invalid authorization specification.

   See :ref:`28000 <sqlstate:\`\`28000\`\` invalid authorization specification>` for its causes.

.. vtype:: pub struct SQLState2BP01

   .. code-block:: v

      pub struct SQLState2BP01 {
      pub:
      	object_name string
      	// ... private fields
      }

   :vtype:`SQLState2BP01` is SQLSTATE 2BP01, dependent objects still exist.

   See :ref:`2BP01 <sqlstate:\`\`2BP01\`\` dependent objects still exist>` for its causes.

   .. vfield:: SQLState2BP01.object_name string

.. vtype:: pub struct SQLState2C000

   .. code-block:: v

      pub struct SQLState2C000 {
      	// ... private fields
      }

   :vtype:`SQLState2C000` is SQLSTATE 2C000, invalid character set name: a SET NAMES or a
   <character set specification> (such as in a data type) is not a character set
   that vsql supports.

   See :ref:`2C000 <sqlstate:\`\`2C000\`\` invalid character set name>` for its causes.

.. vtype:: pub struct SQLState2E000

   .. code-block:: v

      pub struct SQLState2E000 {
      	// ... private fields
      }

   :vtype:`SQLState2E000` is SQLSTATE 2E000, invalid connection name.

   See :ref:`2E000 <sqlstate:\`\`2E000\`\` invalid connection name>` for its causes.

.. vtype:: pub struct SQLState2H000

   .. code-block:: v

      pub struct SQLState2H000 {
      	// ... private fields
      }

   :vtype:`SQLState2H000` is SQLSTATE 2H000, invalid collation name: the value of a SET
   COLLATION is not the name of a collation.

   See :ref:`2H000 <sqlstate:\`\`2H000\`\` invalid collation name>` for its causes.

.. vtype:: pub struct SQLState34000

   .. code-block:: v

      pub struct SQLState34000 {
      	// ... private fields
      }

   :vtype:`SQLState34000` is SQLSTATE 34000, invalid cursor name: there is no cursor with
   the name, or a statement cannot use it (such as a positioned DELETE of a
   cursor that is not updatable).

   See :ref:`34000 <sqlstate:\`\`34000\`\` invalid cursor name>` for its causes.

.. vtype:: pub struct SQLState35000

   .. code-block:: v

      pub struct SQLState35000 {
      	// ... private fields
      }

   :vtype:`SQLState35000` is SQLSTATE 35000, invalid condition number.

   See :ref:`35000 <sqlstate:\`\`35000\`\` invalid condition number>` for its causes.

.. vtype:: pub struct SQLState3B001

   .. code-block:: v

      pub struct SQLState3B001 {
      	// ... private fields
      }

   :vtype:`SQLState3B001` is SQLSTATE 3B001, savepoint exception: invalid specification.

   See :ref:`3B001 <sqlstate:\`\`3B001\`\` savepoint exception: invalid specification>` for its causes.

.. vtype:: pub struct SQLState3D000

   .. code-block:: v

      pub struct SQLState3D000 {
      pub:
      	catalog_name string
      	// ... private fields
      }

   :vtype:`SQLState3D000` is SQLSTATE 3D000, catalog name is invalid.

   See :ref:`3D000 <sqlstate:\`\`3D000\`\` invalid catalog name>` for its causes.

   .. vfield:: SQLState3D000.catalog_name string

.. vtype:: pub struct SQLState3F000

   .. code-block:: v

      pub struct SQLState3F000 {
      pub:
      	schema_name string
      	// ... private fields
      }

   :vtype:`SQLState3F000` is SQLSTATE 3F000, schema name is invalid.

   See :ref:`3F000 <sqlstate:\`\`3F000\`\` invalid schema name>` for its causes.

   .. vfield:: SQLState3F000.schema_name string

.. vtype:: pub struct SQLState40001

   .. code-block:: v

      pub struct SQLState40001 {
      	// ... private fields
      }

   :vtype:`SQLState40001` is SQLSTATE 40001, serialization failure.

   See :ref:`40001 <sqlstate:\`\`40001\`\` serialization failure>` for its causes.

.. vtype:: pub struct SQLState40002

   .. code-block:: v

      pub struct SQLState40002 {
      	// ... private fields
      }

   :vtype:`SQLState40002` is SQLSTATE 40002, transaction rollback: integrity constraint
   violation.

   See :ref:`40002 <sqlstate:\`\`40002\`\` integrity constraint violation>` for its causes.

.. vtype:: pub struct SQLState40V01

   .. code-block:: v

      pub struct SQLState40V01 {
      	// ... private fields
      }

   :vtype:`SQLState40V01` is SQLSTATE 40V01, transaction rollback: an error other than a
   constraint that is not satisfied prevented a COMMIT. The subclass is
   implementation-defined, and the standard does not reserve a subclass that
   starts with V.

   See :ref:`40V01 <sqlstate:\`\`40V01\`\` transaction rollback>` for its causes.

.. vtype:: pub struct SQLState42501

   .. code-block:: v

      pub struct SQLState42501 {
      	// ... private fields
      }

   :vtype:`SQLState42501` is SQLSTATE 42501, insufficient privilege, such as a change to
   the INFORMATION_SCHEMA.

   See :ref:`42501 <sqlstate:\`\`42501\`\` insufficient privilege>` for its causes.

.. vtype:: pub struct SQLState42601

   .. code-block:: v

      pub struct SQLState42601 {
      	// ... private fields
      }

   :vtype:`SQLState42601` is SQLSTATE 42601, syntax error. table is the table that caused
   it (see :vfunc:`condition_table`).

   See :ref:`42601 <sqlstate:\`\`42601\`\` syntax error>` for its causes.

.. vtype:: pub struct SQLState42602

   .. code-block:: v

      pub struct SQLState42602 {
      	// ... private fields
      }

   :vtype:`SQLState42602` is SQLSTATE 42602, invalid name, such as an identifier given to
   the API that vsql cannot parse.

   See :ref:`42602 <sqlstate:\`\`42602\`\` invalid name>` for its causes.

.. vtype:: pub struct SQLState42702

   .. code-block:: v

      pub struct SQLState42702 {
      pub:
      	column_name string
      	// ... private fields
      }

   :vtype:`SQLState42702` is SQLSTATE 42702, ambiguous column.

   See :ref:`42702 <sqlstate:\`\`42702\`\` ambiguous column>` for its causes.

   .. vfield:: SQLState42702.column_name string

.. vtype:: pub struct SQLState42703

   .. code-block:: v

      pub struct SQLState42703 {
      pub:
      	column_name string
      	// ... private fields
      }

   :vtype:`SQLState42703` is SQLSTATE 42703, column does not exist. table is the table
   (if it is a table in a schema) that does not have the column, with the column
   as its sub_entity_name (see :vfunc:`condition_table`).

   See :ref:`42703 <sqlstate:\`\`42703\`\` column does not exist>` for its causes.

   .. vfield:: SQLState42703.column_name string

.. vtype:: pub struct SQLState42704

   .. code-block:: v

      pub struct SQLState42704 {
      pub:
      	entity_type string
      	entity_name string
      	// ... private fields
      }

   :vtype:`SQLState42704` is SQLSTATE 42704, no such object, such as a constraint.

   See :ref:`42704 <sqlstate:\`\`42704\`\` object does not exist>` for its causes.

   .. vfield:: SQLState42704.entity_type string

      :vfield:`entity_type <SQLState42704.entity_type>` is 'constraint' or 'index'.

   .. vfield:: SQLState42704.entity_name string

      :vfield:`entity_name <SQLState42704.entity_name>` is the name of the object.

.. vtype:: pub struct SQLState42710

   .. code-block:: v

      pub struct SQLState42710 {
      pub:
      	entity_type string
      	entity_name string
      	// ... private fields
      }

   :vtype:`SQLState42710` is SQLSTATE 42710, duplicate object, such as a constraint.

   See :ref:`42710 <sqlstate:\`\`42710\`\` object already exists>` for its causes.

   .. vfield:: SQLState42710.entity_type string

      :vfield:`entity_type <SQLState42710.entity_type>` is 'constraint'

   .. vfield:: SQLState42710.entity_name string

      :vfield:`entity_name <SQLState42710.entity_name>` is the name of the object

.. vtype:: pub struct SQLState42723

   .. code-block:: v

      pub struct SQLState42723 {
      	// ... private fields
      }

   :vtype:`SQLState42723` is SQLSTATE 42723, a function with the same name and argument
   types already exists.

   See :ref:`42723 <sqlstate:\`\`42723\`\` function already exists>` for its causes.

.. vtype:: pub struct SQLState42803

   .. code-block:: v

      pub struct SQLState42803 {
      pub:
      	column_name string
      	// ... private fields
      }

   :vtype:`SQLState42803` is SQLSTATE 42803, grouping error.

   See :ref:`42803 <sqlstate:\`\`42803\`\` grouping error>` for its causes.

   .. vfield:: SQLState42803.column_name string

.. vtype:: pub struct SQLState42804

   .. code-block:: v

      pub struct SQLState42804 {
      	// ... private fields
      }

   :vtype:`SQLState42804` is SQLSTATE 42804, data type mismatch.

   See :ref:`42804 <sqlstate:\`\`42804\`\` data type mismatch>` for its causes.

.. vtype:: pub struct SQLState42830

   .. code-block:: v

      pub struct SQLState42830 {
      	// ... private fields
      }

   :vtype:`SQLState42830` is SQLSTATE 42830, invalid foreign key.

   See :ref:`42830 <sqlstate:\`\`42830\`\` invalid foreign key>` for its causes.

.. vtype:: pub struct SQLState42846

   .. code-block:: v

      pub struct SQLState42846 {
      	// ... private fields
      }

   :vtype:`SQLState42846` is SQLSTATE 42846, cannot coerce.

   See :ref:`42846 <sqlstate:\`\`42846\`\` cannot coerce>` for its causes.

.. vtype:: pub struct SQLState42883

   .. code-block:: v

      pub struct SQLState42883 {
      	// ... private fields
      }

   :vtype:`SQLState42883` is SQLSTATE 42883, no such function or operator (since
   operators are functions).

   See :ref:`42883 <sqlstate:\`\`42883\`\` function does not exist>` for its causes.

.. vtype:: pub struct SQLState428C9

   .. code-block:: v

      pub struct SQLState428C9 {
      pub:
      	column_name string
      	// ... private fields
      }

   :vtype:`SQLState428C9` is SQLSTATE 428C9, generated always. An INSERT or UPDATE can
   set a generated column, or an identity column that is GENERATED ALWAYS, only
   to DEFAULT.

   See :ref:`428C9 <sqlstate:\`\`428C9\`\` generated always>` for its causes.

   .. vfield:: SQLState428C9.column_name string

.. vtype:: pub struct SQLState42P01

   .. code-block:: v

      pub struct SQLState42P01 {
      pub:
      	entity_type string
      	entity_name string
      	// ... private fields
      }

   :vtype:`SQLState42P01` is SQLSTATE 42P01, no such table.

   See :ref:`42P01 <sqlstate:\`\`42P01\`\` table does not exist>` for its causes.

   .. vfield:: SQLState42P01.entity_type string

      :vfield:`entity_type <SQLState42P01.entity_type>` is 'table' or 'sequence'

   .. vfield:: SQLState42P01.entity_name string

      :vfield:`entity_name <SQLState42P01.entity_name>` is the name of the table or sequence.

.. vtype:: pub struct SQLState42P02

   .. code-block:: v

      pub struct SQLState42P02 {
      pub:
      	parameter_name string
      	// ... private fields
      }

   :vtype:`SQLState42P02` is SQLSTATE 42P02, undefined parameter.

   See :ref:`42P02 <sqlstate:\`\`42P02\`\` parameter does not exist>` for its causes.

   .. vfield:: SQLState42P02.parameter_name string

.. vtype:: pub struct SQLState42P03

   .. code-block:: v

      pub struct SQLState42P03 {
      pub:
      	cursor_name string
      	// ... private fields
      }

   :vtype:`SQLState42P03` is SQLSTATE 42P03, duplicate cursor: a cursor with the name
   already exists.

   See :ref:`42P03 <sqlstate:\`\`42P03\`\` duplicate cursor>` for its causes.

   .. vfield:: SQLState42P03.cursor_name string

.. vtype:: pub struct SQLState42P04

   .. code-block:: v

      pub struct SQLState42P04 {
      pub:
      	catalog_name string
      	// ... private fields
      }

   :vtype:`SQLState42P04` is SQLSTATE 42P04, duplicate catalog.

   See :ref:`42P04 <sqlstate:\`\`42P04\`\` catalog already exists>` for its causes.

   .. vfield:: SQLState42P04.catalog_name string

.. vtype:: pub struct SQLState42P06

   .. code-block:: v

      pub struct SQLState42P06 {
      pub:
      	schema_name string
      	// ... private fields
      }

   :vtype:`SQLState42P06` is SQLSTATE 42P06, duplicate schema.

   See :ref:`42P06 <sqlstate:\`\`42P06\`\` schema already exists>` for its causes.

   .. vfield:: SQLState42P06.schema_name string

.. vtype:: pub struct SQLState42P07

   .. code-block:: v

      pub struct SQLState42P07 {
      pub:
      	entity_type string
      	entity_name string
      	// ... private fields
      }

   :vtype:`SQLState42P07` is SQLSTATE 42P07, duplicate table or sequence.

   See :ref:`42P07 <sqlstate:\`\`42P07\`\` table or sequence already exists>` for its causes.

   .. vfield:: SQLState42P07.entity_type string

      :vfield:`entity_type <SQLState42P07.entity_type>` is 'table' or 'sequence'

   .. vfield:: SQLState42P07.entity_name string

      :vfield:`entity_name <SQLState42P07.entity_name>` is the name of the table or sequence.

.. vtype:: pub struct SQLState42P10

   .. code-block:: v

      pub struct SQLState42P10 {
      pub:
      	column_name string
      	// ... private fields
      }

   :vtype:`SQLState42P10` is SQLSTATE 42P10, invalid column reference.

   See :ref:`42P10 <sqlstate:\`\`42P10\`\` invalid column reference>` for its causes.

   .. vfield:: SQLState42P10.column_name string

.. vtype:: pub struct SQLState44000

   .. code-block:: v

      pub struct SQLState44000 {
      pub:
      	table Identifier
      	// ... private fields
      }

   :vtype:`SQLState44000` is SQLSTATE 44000, with check option violation. A view has
   CHECK OPTION, and it does not show a row that a statement inserted or changed
   through it. table is the view.

   See :ref:`44000 <sqlstate:\`\`44000\`\` with check option violation>` for its causes.

   .. vfield:: SQLState44000.table Identifier

.. vtype:: pub struct SQLState45000

   .. code-block:: v

      pub struct SQLState45000 {
      	// ... private fields
      }

   :vtype:`SQLState45000` is SQLSTATE 45000, unhandled user-defined exception. ERROR
   (V414-01) raises it.

   See :ref:`45000 <sqlstate:\`\`45000\`\` unhandled user-defined exception>` for its causes.

.. vtype:: pub struct SQLState54000

   .. code-block:: v

      pub struct SQLState54000 {
      	// ... private fields
      }

   :vtype:`SQLState54000` is SQLSTATE 54000, program limit exceeded, such as a key that
   does not fit in a page.

   See :ref:`54000 <sqlstate:\`\`54000\`\` program limit exceeded>` for its causes.

.. vtype:: pub struct SQLState55000

   .. code-block:: v

      pub struct SQLState55000 {
      	// ... private fields
      }

   :vtype:`SQLState55000` is SQLSTATE 55000, object not in prerequisite state: CURRVAL or
   LASTVAL was called before this session took a value from the sequence.

   See :ref:`55000 <sqlstate:\`\`55000\`\` object not in prerequisite state>` for its causes.

.. vtype:: pub struct SQLState55P03

   .. code-block:: v

      pub struct SQLState55P03 {
      	// ... private fields
      }

   :vtype:`SQLState55P03` is SQLSTATE 55P03, lock not available: CREATE INDEX waited too
   long for other transactions to finish.

   See :ref:`55P03 <sqlstate:\`\`55P03\`\` lock not available>` for its causes.

.. vtype:: pub struct SQLState57014

   .. code-block:: v

      pub struct SQLState57014 {
      	// ... private fields
      }

   :vtype:`SQLState57014` is SQLSTATE 57014, query canceled: :vfunc:`Connection.cancel` stopped
   the statement.

   See :ref:`57014 <sqlstate:\`\`57014\`\` query canceled>` for its causes.

.. vtype:: pub struct SQLState58030

   .. code-block:: v

      pub struct SQLState58030 {
      	// ... private fields
      }

   :vtype:`SQLState58030` is SQLSTATE 58030, io error: vsql could not read, write or lock
   a file.

   See :ref:`58030 <sqlstate:\`\`58030\`\` io error>` for its causes.

.. vtype:: pub struct SQLState58P01

   .. code-block:: v

      pub struct SQLState58P01 {
      	// ... private fields
      }

   :vtype:`SQLState58P01` is SQLSTATE 58P01, undefined file: a file function (such as
   READ_FILE) used a path that does not exist, or that the connection cannot
   use (see :vfield:`ConnectionOptions.files`).

   See :ref:`58P01 <sqlstate:\`\`58P01\`\` undefined file>` for its causes.

.. vtype:: pub struct SQLStateXX000

   .. code-block:: v

      pub struct SQLStateXX000 {
      	// ... private fields
      }

   :vtype:`SQLStateXX000` is SQLSTATE XX000, internal error: something that cannot
   happen, unless there is a bug in vsql.

   See :ref:`XX000 <sqlstate:\`\`XX000\`\` internal error>` for its causes.

.. vtype:: pub struct SQLStateXX001

   .. code-block:: v

      pub struct SQLStateXX001 {
      	// ... private fields
      }

   :vtype:`SQLStateXX001` is SQLSTATE XX001, data corrupted: a file is not a vsql
   database, or its contents are not valid.

   See :ref:`XX001 <sqlstate:\`\`XX001\`\` data corrupted>` for its causes.

