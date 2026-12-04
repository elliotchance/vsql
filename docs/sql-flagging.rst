SQL Flagging
============

An SQL Flagger (ISO/IEC 9075-1, 9.6) finds the SQL that isn't portable, so that
it can be changed before moving to another database. vsql flags the language
that's outside of Core SQL, and also says which optional feature of ISO/IEC
9075-2:2023 each one needs ("SQL Feature Flagging"). The flagger itself isn't a
feature in SQL:2023, which dropped Features F812 ("Basic flagging") and F813
("Extended flagging").

``features()`` on a prepared statement returns the Feature IDs (see
:doc:`sql-compliance`) that the statement uses, sorted and without duplicates.
A statement that only uses Core SQL returns an empty array:

.. code-block:: v

   mut stmt := db.prepare('SELECT * FROM (VALUES 1) AS t (x) FETCH FIRST 1 ROW ONLY')!
   println(stmt.features()) // ['F591', 'F641', 'F661', 'F857']

   stmt = db.prepare('SELECT name FROM people WHERE age > 20')!
   println(stmt.features()) // []

The statement isn't executed. Most of the features are found from the Conformance
Rules of ISO/IEC 9075-2 that can be checked from the syntax alone (the "Syntax
Only" extent of checking), and the rules that depend on the data type of an
expression aren't checked.

The rules that depend on what a name refers to are found with the tables in the
catalog when ``features()`` is called (the "Catalog Lookup" extent of checking),
such as the same table in the subquery of a ``DELETE`` (F781), a ``FOREIGN
KEY`` whose columns have different data types than the columns it references
(T201), or a view of the ``INFORMATION_SCHEMA`` (or one of its columns) that
needs a feature, such as ``KEY_COLUMN_USAGE`` (F341) or ``COLUMNS.IS_UPDATABLE``
(T111). These names are only resolved in a query, a cursor, a ``DELETE``, an
``INSERT`` from a query, an ``UPDATE``, a ``CREATE TABLE`` or an ``ALTER
TABLE``. Nothing is flagged for a
name that can't be resolved yet, such as for a table that doesn't exist, or
anything after a dynamic parameter (which doesn't have a value yet).

SQL-client Modules, Embedded SQL and Direct SQL
-----------------------------------------------

The language that can't be prepared has the same flagging, and is only compiled
or parsed:

.. code-block:: v

   m := vsql.compile_module(source, 'name')!
   println(m.features) // ['B031', 'B112']

   p := vsql.precompile_c(source, 'program.sqc')!
   println(p.features) // ['B012']

   println(vsql.direct_features('SELECT CURRENT_SCHEMA FROM t;')!) // ['B021', 'F763']

``features`` of a ``CompiledModule`` and of a
``PrecompiledProgram`` are found from everything in the source, which includes
the features of each statement, cursor and host parameter data type.

``direct_features`` is for a statement of ``Connection.direct`` and
``Agent.direct``, which has the same errors if it isn't one statement that ends
with a semicolon, or if it has a parameter. Unlike those, it doesn't execute the
statement, so it doesn't need a connection.

The SQL given to ``PREPARE`` or ``EXECUTE IMMEDIATE`` isn't flagged, since it's
usually not known until the module is executed.

vsql Extensions
---------------

The language that only vsql has is flagged with a Feature ID whose letter is
``V``, which the standard reserves for implementation-defined features. Each
Feature ID is ``VXXX-YY``: ``VXXX`` is what's extended and ``YY`` is each extension
of it. The first digit of ``VXXX`` is the kind of thing that's extended:

- ``V0XX``: A statement that isn't in the standard, such as ``EXPLAIN``.
- ``V1XX``: A statement of the standard, other than a query, such as
  ``DROP TABLE``. An alias of a statement is an extension of that statement.
- ``V2XX``: A query, by its clause, such as ``ORDER BY``.
- ``V3XX``: An operator or predicate.
- ``V4XX``: A function, by its category in :doc:`functions`.
- ``V5XX``: PostgreSQL compatibility, which only the clients of the server have
  (see :doc:`server`), by what it is, such as a function or a table of the
  system catalog.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V001``
     - ``EXPLAIN``.

   * - ``V001-01``
     - ``EXPLAIN`` before a query, such as ``SELECT`` or ``VALUES`` (see
       :doc:`explain`).

   * - ``V001-02``
     - ``EXPLAIN`` before a searched ``DELETE`` (see :doc:`explain`).

   * - ``V001-03``
     - ``EXPLAIN`` before a searched ``UPDATE`` (see :doc:`explain`).

   * - ``V002``
     - ``CREATE INDEX``.

   * - ``V002-01``
     - ``CREATE INDEX`` (see :doc:`create-index`).

   * - ``V002-02``
     - ``CREATE UNIQUE INDEX`` (see :doc:`create-index`).

   * - ``V002-03``
     - ``CREATE INDEX IF NOT EXISTS`` (see :doc:`create-index`).

   * - ``V003``
     - ``DROP INDEX``.

   * - ``V003-01``
     - ``DROP INDEX`` (see :doc:`drop-index`).

   * - ``V003-02``
     - ``DROP INDEX IF EXISTS`` (see :doc:`drop-index`).

   * - ``V004``
     - ``VACUUM``.

   * - ``V004-01``
     - ``VACUUM`` (see :doc:`vacuum`).

   * - ``V004-02``
     - ``VSQL.LAST_VACUUM`` (see :doc:`vacuum`).

   * - ``V004-03``
     - ``VSQL.LAST_VACUUM_ANALYZE`` (see :doc:`vacuum`).

   * - ``V005``
     - ``CREATE VIRTUAL TABLE``.

   * - ``V005-01``
     - ``CREATE VIRTUAL TABLE`` (see :ref:`language-v:Registering a Virtual Table`).

   * - ``V006``
     - The functions of vsql.

   * - ``V006-01``
     - ``VSQL.FUNCTIONS`` (see :doc:`vsql-schema`).

   * - ``V006-02``
     - ``VSQL.FUNCTION_PARAMETERS`` (see :doc:`vsql-schema`).

   * - ``V007``
     - ``SHOW FUNCTIONS``.

   * - ``V007-01``
     - ``SHOW FUNCTIONS`` (see :ref:`show:SHOW FUNCTIONS`).

   * - ``V007-02``
     - ``SHOW FUNCTIONS`` with ``LIKE`` (see :ref:`show:SHOW FUNCTIONS`).

   * - ``V008``
     - ``SHOW SCHEMAS``.

   * - ``V008-01``
     - ``SHOW SCHEMAS`` (see :ref:`show:SHOW SCHEMAS`).

   * - ``V008-02``
     - ``SHOW SCHEMAS`` with ``LIKE`` (see :ref:`show:SHOW SCHEMAS`).

   * - ``V009``
     - ``SHOW SEQUENCES``.

   * - ``V009-01``
     - ``SHOW SEQUENCES`` (see :ref:`show:SHOW SEQUENCES`).

   * - ``V009-02``
     - ``SHOW SEQUENCES`` with ``LIKE`` (see :ref:`show:SHOW SEQUENCES`).

   * - ``V009-03``
     - ``SHOW SEQUENCES`` with ``IN`` (see :ref:`show:SHOW SEQUENCES`).

   * - ``V010``
     - ``SHOW TABLES``.

   * - ``V010-01``
     - ``SHOW TABLES`` (see :ref:`show:SHOW TABLES`).

   * - ``V010-02``
     - ``SHOW TABLES`` with ``LIKE`` (see :ref:`show:SHOW TABLES`).

   * - ``V010-03``
     - ``SHOW TABLES`` with ``IN`` (see :ref:`show:SHOW TABLES`).

   * - ``V011``
     - ``SHOW VIEWS``.

   * - ``V011-01``
     - ``SHOW VIEWS`` (see :ref:`show:SHOW VIEWS`).

   * - ``V011-02``
     - ``SHOW VIEWS`` with ``LIKE`` (see :ref:`show:SHOW VIEWS`).

   * - ``V011-03``
     - ``SHOW VIEWS`` with ``IN`` (see :ref:`show:SHOW VIEWS`).

   * - ``V012``
     - ``SHOW CREATE SEQUENCE``.

   * - ``V012-01``
     - ``SHOW CREATE SEQUENCE`` (see :ref:`show:SHOW CREATE SEQUENCE`).

   * - ``V013``
     - ``SHOW CREATE TABLE``.

   * - ``V013-01``
     - ``SHOW CREATE TABLE`` (see :ref:`show:SHOW CREATE TABLE`).

   * - ``V013-02``
     - ``SHOW CREATE TABLE`` with ``ONLY`` (see :ref:`show:ONLY and WITHOUT`).

   * - ``V013-03``
     - ``SHOW CREATE TABLE`` with ``WITHOUT`` (see
       :ref:`show:ONLY and WITHOUT`).

   * - ``V014``
     - ``SHOW CREATE VIEW``.

   * - ``V014-01``
     - ``SHOW CREATE VIEW`` (see :ref:`show:SHOW CREATE VIEW`).

   * - ``V015``
     - ``SHOW STORAGE``.

   * - ``V015-01``
     - ``SHOW STORAGE`` of ``TABLES``, also without ``FOR`` or with ``ALL``
       (see :ref:`show:SHOW STORAGE`).

   * - ``V015-02``
     - ``SHOW STORAGE`` of ``INDEXES``, also without ``FOR`` or with ``ALL``
       (see :ref:`show:SHOW STORAGE`).

   * - ``V015-03``
     - ``SHOW STORAGE`` of ``LARGE OBJECTS``, also without ``FOR`` or with
       ``ALL`` (see :ref:`show:SHOW STORAGE`).

   * - ``V015-04``
     - ``SHOW STORAGE FOR CATALOG`` (see :ref:`show:SHOW STORAGE`).

   * - ``V015-05``
     - ``SHOW STORAGE`` with ``LIKE`` (see :ref:`show:SHOW STORAGE`).

   * - ``V015-06``
     - ``SHOW STORAGE`` with ``IN`` (see :ref:`show:SHOW STORAGE`).

   * - ``V101``
     - ``CREATE SCHEMA``.

   * - ``V101-01``
     - ``CREATE SCHEMA IF NOT EXISTS`` (see :doc:`create-schema`).

   * - ``V102``
     - ``DROP SCHEMA``.

   * - ``V102-01``
     - ``DROP SCHEMA IF EXISTS`` (see :doc:`drop-schema`).

   * - ``V103``
     - ``CREATE TABLE``.

   * - ``V103-01``
     - ``CREATE TABLE IF NOT EXISTS`` (see :doc:`create-table`).

   * - ``V103-02``
     - ``CREATE TABLE AS`` with a query that isn't in parentheses (see
       :doc:`create-table`).

   * - ``V103-03``
     - ``CREATE TABLE AS`` without ``WITH DATA`` or ``WITH NO DATA`` (it's
       ``WITH DATA``).

   * - ``V104``
     - ``DROP TABLE``.

   * - ``V104-01``
     - ``DROP TABLE`` without ``CASCADE`` or ``RESTRICT`` (it's ``RESTRICT``).

   * - ``V104-02``
     - ``DROP TABLE IF EXISTS`` (see :doc:`drop-table`).

   * - ``V105``
     - ``ALTER TABLE``.

   * - ``V105-01``
     - ``DROP COLUMN`` without ``CASCADE`` or ``RESTRICT`` (it's ``RESTRICT``).

   * - ``V105-02``
     - ``DROP CONSTRAINT`` without ``CASCADE`` or ``RESTRICT`` (it's
       ``RESTRICT``).

   * - ``V106``
     - ``CREATE SEQUENCE``.

   * - ``V106-01``
     - ``CREATE SEQUENCE IF NOT EXISTS`` (see :doc:`create-sequence`).

   * - ``V107``
     - ``DROP SEQUENCE``.

   * - ``V107-01``
     - ``DROP SEQUENCE`` without ``CASCADE`` or ``RESTRICT`` (it's
       ``RESTRICT``).

   * - ``V107-02``
     - ``DROP SEQUENCE IF EXISTS`` (see :doc:`drop-sequence`).

   * - ``V108``
     - ``DECLARE CURSOR`` (see :doc:`declare-cursor`).

   * - ``V108-01``
     - ``DECLARE CURSOR`` outside of an SQL-client module.

   * - ``V109``
     - ``OPEN`` (see :doc:`open`).

   * - ``V109-01``
     - ``OPEN`` outside of an SQL-client module.

   * - ``V110``
     - ``FETCH`` (see :doc:`fetch`).

   * - ``V110-01``
     - ``FETCH`` without ``INTO`` (the row is returned).

   * - ``V111``
     - ``CLOSE`` (see :doc:`close`).

   * - ``V111-01``
     - ``CLOSE`` outside of an SQL-client module.

   * - ``V112``
     - ``DELETE`` (see :doc:`delete`).

   * - ``V112-01``
     - ``DELETE ... WHERE CURRENT OF`` outside of an SQL-client module.

   * - ``V113``
     - ``UPDATE`` (see :doc:`update`).

   * - ``V113-01``
     - ``UPDATE ... WHERE CURRENT OF`` outside of an SQL-client module.

   * - ``V114``
     - ``START TRANSACTION`` (see :doc:`start-transaction`).

   * - ``V114-01``
     - ``BEGIN`` instead of ``START TRANSACTION``.

   * - ``V115``
     - ``COMMIT`` (see :doc:`commit`).

   * - ``V115-01``
     - ``COMMIT TRANSACTION`` instead of ``COMMIT``.

   * - ``V115-02``
     - ``END`` instead of ``COMMIT``.

   * - ``V116``
     - ``ROLLBACK`` (see :doc:`rollback`).

   * - ``V116-01``
     - ``ROLLBACK TRANSACTION`` instead of ``ROLLBACK``.

   * - ``V116-02``
     - ``ABORT`` instead of ``ROLLBACK``.

   * - ``V117``
     - ``PREPARE`` (see :doc:`prepared-statements`).

   * - ``V117-01``
     - ``PREPARE`` from a literal, rather than a host parameter.

   * - ``V118``
     - ``EXECUTE IMMEDIATE``.

   * - ``V118-01``
     - ``EXECUTE IMMEDIATE`` of a literal, rather than a host parameter.

   * - ``V119``
     - ``DROP VIEW`` (see :doc:`drop-view`).

   * - ``V119-01``
     - ``DROP VIEW`` without ``CASCADE`` or ``RESTRICT`` (it's ``RESTRICT``).

   * - ``V201``
     - ``FROM``.

   * - ``V201-01``
     - ``SELECT`` without a ``FROM`` clause (see :doc:`select`).

   * - ``V201-02``
     - A derived table without a correlation name, such as
       ``SELECT * FROM (VALUES 1)``.

   * - ``V202``
     - ``ORDER BY``.

   * - ``V202-01``
     - A sort key that doesn't contain a column reference, such as
       ``ORDER BY 1``.

   * - ``V202-02``
     - A sort key that contains a subquery.

   * - ``V202-03``
     - A sort key that contains an aggregate function.

   * - ``V203``
     - ``LIMIT`` (see :doc:`select`).

   * - ``V203-01``
     - ``LIMIT`` instead of ``FETCH FIRST``.

   * - ``V203-02``
     - ``OFFSET`` without ``ROW`` or ``ROWS``.

   * - ``V203-03``
     - ``LIMIT <offset>, <count>``.

   * - ``V204``
     - Select list (see :doc:`select`).

   * - ``V204-01``
     - ``*`` with other items in the select list, such as
       ``SELECT *, price * 2 FROM t``.

   * - ``V301``
     - Comparison operators (see :doc:`operators`).

   * - ``V301-01``
     - ``!=`` as an alias for ``<>``.

   * - ``V302``
     - ``ILIKE`` (see :doc:`expressions`).

   * - ``V302-01``
     - ``ILIKE`` and ``NOT ILIKE`` (a case-insensitive ``LIKE``).

   * - ``V303``
     - ``CAST`` (see :doc:`expressions`).

   * - ``V303-01``
     - ``x::type`` instead of ``CAST(x AS type)``.

   * - ``V304``
     - Dynamic parameters (see :doc:`prepared-statements`).

   * - ``V304-01``
     - ``$1``, ``$2``, etc. (numbered parameters) instead of ``?``.

   * - ``V305``
     - Datetime subtraction (see :doc:`dates-times`).

   * - ``V305-01``
     - ``DATE - DATE`` without an interval qualifier, such as
       ``DATE '2026-11-17' - DATE '2026-01-01'``.

   * - ``V305-02``
     - ``TIME - TIME`` without an interval qualifier, such as
       ``TIME '08:00:00' - TIME '09:15:30'``.

   * - ``V305-03``
     - ``TIMESTAMP - TIMESTAMP`` without an interval qualifier, such as
       ``TIMESTAMP '2026-11-17 14:30:00' - TIMESTAMP '2026-11-16 12:00:00'``.

   * - ``V401``
     - Conditional functions (see :doc:`functions-conditional`).

   * - ``V401-01``
     - ``IF``.

   * - ``V402``
     - Date and time functions (see :doc:`functions-date-and-time`).

   * - ``V402-01``
     - ``NOW()`` instead of ``CURRENT_TIMESTAMP``.

   * - ``V402-02``
     - ``EXTRACT(DOW FROM ...)``.

   * - ``V402-03``
     - ``EXTRACT(ISODOW FROM ...)``.

   * - ``V402-04``
     - ``EXTRACT(DOY FROM ...)``.

   * - ``V402-05``
     - ``EXTRACT(WEEK FROM ...)``.

   * - ``V402-06``
     - ``EXTRACT(ISOYEAR FROM ...)``.

   * - ``V402-07``
     - ``EXTRACT(QUARTER FROM ...)``.

   * - ``V402-08``
     - ``EXTRACT(EPOCH FROM ...)``.

   * - ``V402-09``
     - ``MAKE_DATE``.

   * - ``V402-10``
     - ``MAKE_TIME``.

   * - ``V402-11``
     - ``MAKE_TIMESTAMP``.

   * - ``V402-12``
     - ``MAKE_TIMESTAMPTZ``.

   * - ``V402-13``
     - ``EXTRACT(JULIAN FROM ...)``.

   * - ``V402-14``
     - ``EXTRACT(CENTURY FROM ...)``.

   * - ``V402-15``
     - ``EXTRACT(DECADE FROM ...)``.

   * - ``V402-16``
     - ``EXTRACT(MILLENNIUM FROM ...)``.

   * - ``V402-17``
     - ``EXTRACT(MILLISECONDS FROM ...)``.

   * - ``V402-18``
     - ``EXTRACT(MICROSECONDS FROM ...)``.

   * - ``V402-19``
     - ``EXTRACT(TIMEZONE FROM ...)``.

   * - ``V402-20``
     - ``DATE_TRUNC``.

   * - ``V402-21``
     - ``MAKE_INTERVAL``.

   * - ``V402-22``
     - ``LAST_DAY``.

   * - ``V402-23``
     - ``AGE``.

   * - ``V402-24``
     - ``TO_TIMESTAMP``.

   * - ``V403``
     - Mathematical functions: the arithmetic, exponent and logarithm, rounding
       and trigonometric functions (see :doc:`functions`).

   * - ``V403-01``
     - ``MOD`` with an argument that contains a literal that has a scale or is
       approximate, such as ``MOD(5.5, 2)``. It's only flagged from the syntax,
       so a column of such a type isn't flagged.

   * - ``V403-02``
     - ``ROUND``.

   * - ``V403-03``
     - ``TRUNC``.

   * - ``V403-04``
     - ``SIGN``.

   * - ``V403-05``
     - ``PI()``.

   * - ``V403-06``
     - ``RANDOM()``.

   * - ``V403-07``
     - ``ATAN2``.

   * - ``V403-08``
     - ``DEGREES``.

   * - ``V403-09``
     - ``RADIANS``.

   * - ``V403-10``
     - ``CBRT``.

   * - ``V403-11``
     - ``FACTORIAL``.

   * - ``V403-12``
     - ``GCD``.

   * - ``V403-13``
     - ``LCM``.
   * - ``V403-14``
     - ``ERF``.

   * - ``V403-15``
     - ``ERFC``.

   * - ``V403-16``
     - ``GAMMA``.

   * - ``V403-17``
     - ``LGAMMA``.

   * - ``V403-22``
     - ``TRIM_SCALE``.

   * - ``V403-23``
     - ``MIN_SCALE``.

   * - ``V403-24``
     - ``RANDOM`` with a minimum and maximum, such as ``RANDOM(1, 6)``.

   * - ``V403-25``
     - ``RANDOM_NORMAL``.

   * - ``V403-26``
     - ``RANDOM_BINARY``.

   * - ``V403-27``
     - ``ASINH``.

   * - ``V403-28``
     - ``ACOSH``.

   * - ``V403-29``
     - ``ATANH``.

   * - ``V404``
     - String functions (see :doc:`functions-string`).

   * - ``V404-01``
     - ``TRIM`` with only ``FROM``, such as ``TRIM(FROM x)``.

   * - ``V404-02``
     - ``REPLACE``.

   * - ``V404-03``
     - ``REPEAT``.

   * - ``V404-04``
     - ``INITCAP``.

   * - ``V404-05``
     - ``CHR``.

   * - ``V404-06``
     - ``UNICODE``.

   * - ``V404-07``
     - ``SPLIT_PART``.

   * - ``V404-08``
     - ``CONCAT``.

   * - ``V404-09``
     - ``CONCAT_WS``.

   * - ``V404-10``
     - ``LENGTH``.

   * - ``V404-11``
     - ``REVERSE``.

   * - ``V404-12``
     - ``STARTS_WITH``.

   * - ``V404-13``
     - ``ENDS_WITH``.

   * - ``V404-14``
     - ``QUOTE``.

   * - ``V404-15``
     - ``QUOTE_IDENT``.

   * - ``V404-16``
     - ``LEFT``.

   * - ``V404-17``
     - ``RIGHT``.

   * - ``V404-18``
     - ``TRANSLATE`` with three arguments.

   * - ``V405``
     - Aggregate functions (see :doc:`functions-aggregate`).

   * - ``V405-01``
     - ``MODE() WITHIN GROUP``.

   * - ``V405-02``
     - ``PRODUCT``.

   * - ``V405-03``
     - ``MEDIAN``.

   * - ``V405-04``
     - ``BIT_AND``.

   * - ``V405-05``
     - ``BIT_OR``.

   * - ``V405-06``
     - ``BIT_XOR``.

   * - ``V405-07``
     - ``ARG_MIN``.

   * - ``V405-08``
     - ``ARG_MAX``.

   * - ``V406``
     - Binary string functions (see :doc:`functions-string`).

   * - ``V406-01``
     - ``BINARY_TO_HEX``.

   * - ``V406-02``
     - ``HEX_TO_BINARY``.

   * - ``V406-03``
     - ``BINARY_TO_BASE64``.

   * - ``V406-04``
     - ``BASE64_TO_BINARY``.

   * - ``V407``
     - UUID functions (see :doc:`functions-uuid`).

   * - ``V407-01``
     - ``GENERATE_UUID_V4``.

   * - ``V407-02``
     - ``GENERATE_UUID_V7``.

   * - ``V407-03``
     - ``UUID_TO_BINARY``.

   * - ``V407-04``
     - ``BINARY_TO_UUID``.

   * - ``V410``
     - Size functions (see :doc:`functions-string`).

   * - ``V410-01``
     - ``FORMAT_SIZE``.

   * - ``V410-02``
     - ``PARSE_SIZE``.

   * - ``V411``
     - Build functions (see :doc:`functions-build`).

   * - ``V411-01``
     - ``BUILD_VERSION``.

   * - ``V411-02``
     - ``BUILD_COMMIT``.

   * - ``V411-03``
     - ``BUILD_DATE``.

   * - ``V411-04``
     - ``BUILD_V_VERSION``.

   * - ``V411-05``
     - ``BUILD_V_COMMIT``.

   * - ``V411-06``
     - ``BUILD_C_COMPILER``.

   * - ``V412``
     - Series functions (see :doc:`functions-series`).

   * - ``V412-01``
     - ``GENERATE_SERIES``.

   * - ``V413``
     - Sequence functions (see :doc:`functions-sequences`).

   * - ``V413-01``
     - ``CURRVAL``.

   * - ``V413-02``
     - ``LASTVAL``.

   * - ``V414``
     - Utility functions (see :doc:`functions-utility`).

   * - ``V414-01``
     - ``ERROR``.

   * - ``V414-02``
     - ``SLEEP``.

   * - ``V415``
     - Diagnostics functions (see :doc:`functions-diagnostics`).

   * - ``V415-01``
     - ``ROW_COUNT``.

   * - ``V415-02``
     - ``TRANSACTION_ACTIVE``.

   * - ``V415-03``
     - ``RETURNED_SQLSTATE``.

   * - ``V415-04``
     - ``MESSAGE_TEXT``.

   * - ``V415-05``
     - ``DIAGNOSTICS(COMMAND_FUNCTION)``.

   * - ``V415-06``
     - ``DIAGNOSTICS(COMMAND_FUNCTION_CODE)``.

   * - ``V415-07``
     - ``DIAGNOSTICS(DYNAMIC_FUNCTION)``.

   * - ``V415-08``
     - ``DIAGNOSTICS(DYNAMIC_FUNCTION_CODE)``.

   * - ``V415-09``
     - ``DIAGNOSTICS(MORE)``.

   * - ``V415-10``
     - ``DIAGNOSTICS(NUMBER)``.

   * - ``V415-11``
     - ``DIAGNOSTICS(ROW_COUNT)``.

   * - ``V415-12``
     - ``DIAGNOSTICS(TRANSACTION_ACTIVE)``.

   * - ``V415-13``
     - ``DIAGNOSTICS(TRANSACTIONS_COMMITTED)``.

   * - ``V415-14``
     - ``DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK)``.

   * - ``V415-15``
     - ``DIAGNOSTICS(CATALOG_NAME, n)``.

   * - ``V415-16``
     - ``DIAGNOSTICS(CLASS_ORIGIN, n)``.

   * - ``V415-17``
     - ``DIAGNOSTICS(COLUMN_NAME, n)``.

   * - ``V415-18``
     - ``DIAGNOSTICS(CONDITION_NUMBER, n)``.

   * - ``V415-19``
     - ``DIAGNOSTICS(CONNECTION_NAME, n)``.

   * - ``V415-20``
     - ``DIAGNOSTICS(CONSTRAINT_CATALOG, n)``.

   * - ``V415-21``
     - ``DIAGNOSTICS(CONSTRAINT_NAME, n)``.

   * - ``V415-22``
     - ``DIAGNOSTICS(CONSTRAINT_SCHEMA, n)``.

   * - ``V415-23``
     - ``DIAGNOSTICS(CURSOR_NAME, n)``.

   * - ``V415-24``
     - ``DIAGNOSTICS(MESSAGE_LENGTH, n)``.

   * - ``V415-25``
     - ``DIAGNOSTICS(MESSAGE_OCTET_LENGTH, n)``.

   * - ``V415-26``
     - ``DIAGNOSTICS(MESSAGE_TEXT, n)``.

   * - ``V415-27``
     - ``DIAGNOSTICS(PARAMETER_MODE, n)``.

   * - ``V415-28``
     - ``DIAGNOSTICS(PARAMETER_NAME, n)``.

   * - ``V415-29``
     - ``DIAGNOSTICS(PARAMETER_ORDINAL_POSITION, n)``.

   * - ``V415-30``
     - ``DIAGNOSTICS(RETURNED_SQLSTATE, n)``.

   * - ``V415-31``
     - ``DIAGNOSTICS(ROUTINE_CATALOG, n)``.

   * - ``V415-32``
     - ``DIAGNOSTICS(ROUTINE_NAME, n)``.

   * - ``V415-33``
     - ``DIAGNOSTICS(ROUTINE_SCHEMA, n)``.

   * - ``V415-34``
     - ``DIAGNOSTICS(SCHEMA_NAME, n)``.

   * - ``V415-35``
     - ``DIAGNOSTICS(SERVER_NAME, n)``.

   * - ``V415-36``
     - ``DIAGNOSTICS(SPECIFIC_NAME, n)``.

   * - ``V415-37``
     - ``DIAGNOSTICS(SUBCLASS_ORIGIN, n)``.

   * - ``V415-38``
     - ``DIAGNOSTICS(TABLE_NAME, n)``.

   * - ``V415-39``
     - ``DIAGNOSTICS(TRIGGER_CATALOG, n)``.

   * - ``V415-40``
     - ``DIAGNOSTICS(TRIGGER_NAME, n)``.

   * - ``V415-41``
     - ``DIAGNOSTICS(TRIGGER_SCHEMA, n)``.

   * - ``V416``
     - File functions (see :doc:`functions-file`).

   * - ``V416-01``
     - ``READ_FILE``.

   * - ``V416-02``
     - ``WRITE_FILE``.

   * - ``V416-03``
     - ``APPEND_FILE``.

   * - ``V416-04``
     - ``FILE_EXISTS``.

   * - ``V416-05``
     - ``FILE_SIZE``.

   * - ``V416-06``
     - ``DELETE_FILE``.

   * - ``V416-07``
     - ``MAKE_DIR``.

   * - ``V416-08``
     - ``REMOVE_DIR``.

   * - ``V416-09``
     - ``READ_DIR``.

   * - ``V416-10``
     - ``DIR_EXISTS``.

   * - ``V501``
     - PostgreSQL functions (see :doc:`server`).

   * - ``V501-01``
     - ``version()``.

   * - ``V501-02``
     - ``current_setting()``.

   * - ``V501-03``
     - ``pg_get_userbyid()``.

   * - ``V501-04``
     - ``obj_description()``.

   * - ``V501-05``
     - ``pg_total_relation_size()``.

   * - ``V501-06``
     - ``pg_table_size()``.

   * - ``V501-07``
     - ``pg_indexes_size()``.

   * - ``V501-08``
     - ``pg_get_function_identity_arguments()``.

   * - ``V501-09``
     - ``current_database()``.

   * - ``V501-10``
     - ``pg_database_size()``.

   * - ``V501-11``
     - ``format_type()``.

   * - ``V501-12``
     - ``pg_get_expr()``.

   * - ``V501-13``
     - ``pg_tablespace_location()``.

   * - ``V501-14``
     - ``pg_encoding_to_char()``.

   * - ``V501-15``
     - ``pg_relation_size()``.

   * - ``V501-16``
     - ``pg_stat_get_numscans()``.

   * - ``V501-17``
     - ``pg_get_indexdef()``.

   * - ``V501-18``
     - ``pg_get_constraintdef()``.

   * - ``V501-19``
     - ``pg_get_ruledef()``.

   * - ``V501-20``
     - ``shobj_description()``.

   * - ``V502``
     - PostgreSQL system catalog tables (see :doc:`server`).

   * - ``V502-01``
     - ``pg_database``.

   * - ``V502-02``
     - ``pg_namespace``.

   * - ``V502-03``
     - ``pg_class``.

   * - ``V502-04``
     - ``pg_statio_user_tables``.

   * - ``V502-05``
     - ``pg_type``.

   * - ``V502-06``
     - ``pg_enum``.

   * - ``V502-07``
     - ``pg_proc``.

   * - ``V502-08``
     - ``pg_attribute``.

   * - ``V502-09``
     - ``pg_attrdef``.

   * - ``V502-10``
     - ``pg_roles``.

   * - ``V502-11``
     - ``pg_tablespace``.

   * - ``V502-12``
     - ``pg_settings``.

   * - ``V502-13``
     - ``pg_description``.

   * - ``V502-14``
     - ``pg_shdescription``.

   * - ``V502-15``
     - ``pg_depend``.

   * - ``V502-16``
     - ``pg_conversion``.

   * - ``V502-17``
     - ``pg_collation``.

   * - ``V502-18``
     - ``pg_am``.

   * - ``V502-19``
     - ``pg_language``.

   * - ``V502-20``
     - ``pg_inherits``.

   * - ``V502-21``
     - ``pg_constraint``.

   * - ``V502-22``
     - ``pg_index``.

   * - ``V502-23``
     - ``pg_trigger``.

   * - ``V502-24``
     - ``pg_rewrite``.

   * - ``V502-25``
     - ``pg_aggregate``.

   * - ``V502-26``
     - ``pg_default_acl``.

   * - ``V502-27``
     - ``pg_extension``.

   * - ``V502-28``
     - ``pg_available_extensions``.

   * - ``V502-29``
     - ``pg_event_trigger``.

   * - ``V502-30``
     - ``pg_foreign_data_wrapper``.

   * - ``V502-31``
     - ``pg_foreign_server``.
