.. vernacular: checked

Embedded SQL: C/C++
===================

A C program can call the routines of libvsql (see :doc:`language-c`). It can
also have its SQL in the C program (ISO/IEC 9075-2, Clause 21, Feature B012
"Embedded C"). Each ``EXEC SQL ... ;`` is an SQL statement. ``vsql
precompile`` puts each statement in a procedure of a module (see
:doc:`sql-client-modules`), and changes the statement into a call of that
procedure. The result is C. This is ``libvsql/embed/example.sqc``:

.. literalinclude:: ../libvsql/embed/example.sqc
   :language: text

To precompile, compile and run it, use:

.. code-block:: sh

   vsql precompile example.sqc
   cc example.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o example
   ./example

``vsql precompile example.sqc`` makes ``example.c`` in the same folder. This
file is the program, after the procedures of the module (as ``static``
functions). The C compiler shows the line numbers of ``example.sqc``. With
``-module``, it also makes ``example.mod``. This is the module (the "implied"
module) that has the statements. From the root of the repository, ``make
embed-example`` precompiles, compiles and runs the example.

Host Variables
--------------

Host variables are C variables that you define between ``EXEC SQL BEGIN
DECLARE SECTION;`` and ``EXEC SQL END DECLARE SECTION;``. A statement uses a
host variable as ``:name``. Define each host variable before the statements
that use it, and give each one a different name. Each definition has one of
these types, and each variable can have an initial value:

.. list-table::
  :header-rows: 1

  * - C data type
    - SQL data type

  * - ``char name[L + 1]``
    - ``CHARACTER(L)``

  * - ``VARCHAR name[L + 1]``
    - ``CHARACTER VARYING(L)``

  * - ``NCHAR name[L + 1]``
    - ``NATIONAL CHARACTER(L)``

  * - ``NCHAR VARYING name[L + 1]``
    - ``NATIONAL CHARACTER VARYING(L)``

  * - ``short name``
    - ``SMALLINT``

  * - ``long name``
    - ``INTEGER``

  * - ``long long name``
    - ``BIGINT``

  * - ``float name``
    - ``REAL``

  * - ``double name``
    - ``DOUBLE PRECISION``

  * - ``SQL TYPE IS BINARY(L)``
    - ``BINARY(L)``

  * - ``SQL TYPE IS VARBINARY(L)``
    - ``BINARY VARYING(L)``

  * - ``SQL TYPE IS CLOB(L)``
    - ``CHARACTER LARGE OBJECT(L)``

  * - ``SQL TYPE IS NCLOB(L)``
    - ``NATIONAL CHARACTER LARGE OBJECT(L)``

  * - ``SQL TYPE IS BLOB(L)``
    - ``BINARY LARGE OBJECT(L)``

The precompiler changes ``SQL TYPE IS BINARY(L) name`` into ``unsigned char
name[L]``. It changes ``SQL TYPE IS VARBINARY(L) name`` into the struct of a
``BINARY VARYING(L)`` (see :ref:`sql-client-modules:Modules`). Thus, its length
is ``name.name_length`` and its octets are ``name.name_data``. In the same
way, it changes ``SQL TYPE IS CLOB(L) name`` into the struct of a ``CHARACTER
LARGE OBJECT(L)``, and ``SQL TYPE IS BLOB(L) name`` into the struct of a
``BINARY LARGE OBJECT(L)``. The data of a CLOB has ``L * 4`` octets, and its
length is in characters. ``SQL TYPE IS NCLOB(L) name`` is the same as ``SQL
TYPE IS CLOB(L) name``.

The precompiler changes ``VARCHAR``, ``NCHAR`` and ``NCHAR VARYING`` into
``char``. It also multiplies the length of each character array by 4. Thus, the
array can hold L characters of up to 4 bytes each (see
:ref:`sql-client-modules:Modules`). One of the host variables must be ``char
SQLSTATE[6]``, and you must define it before the first statement. Each
statement sets it to the SQLSTATE of that statement.

A character definition can have a ``CHARACTER SET`` clause after its type
(Feature F461 "Named character sets"). Examples are ``NCHAR CHARACTER SET UTF8
name[L + 1]`` and ``SQL TYPE IS CLOB(L) CHARACTER SET UTF8 name``. The name is
``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` or ``SQL_IDENTIFIER`` (see
:ref:`sql-client-modules:Modules`). The clause does not change the C or the
implied module. A different name causes ``2C000`` (invalid character set
name).

``EXEC SQL CHARACTER SET <character set>;`` sets the character set of the
implied module (its ``NAMES ARE``, see :ref:`sql-client-modules:Modules`). In
a declare section, write ``CHARACTER SET <character set>;``. This declaration
is not in the C.

Statements
----------

A statement can be all that a procedure of a module can be. To declare a
cursor, use ``EXEC SQL DECLARE <cursor name> CURSOR FOR ...;`` before the
statements that use it. Each time that the program opens the cursor, the
query uses the values of its host variables at that time. A program can have
many ``OPEN`` statements for a cursor.

WHENEVER
--------

``WHENEVER`` (ISO/IEC 9075-2, 21.2) goes to a C label when a later statement
has a condition. "Later" is later in the text of the program:

.. code-block:: text

   EXEC SQL WHENEVER <condition> { CONTINUE | GOTO <label> | GO TO <label> };

   <condition> ::=
       SQLEXCEPTION
     | SQLWARNING
     | NOT FOUND
     | SQLSTATE ( <class> [ , <subclass> ] )
     | CONSTRAINT [ [ <catalog> . ] <schema> . ] <constraint_name>

These are the conditions:

.. list-table::
  :header-rows: 1

  * - Condition
    - The SQLSTATEs that it includes

  * - ``SQLEXCEPTION``
    - An exception: each SQLSTATE that does not start with ``00``, ``01`` or
      ``02``

  * - ``SQLWARNING``
    - A warning (``01``)

  * - ``NOT FOUND``
    - No data (``02``)

  * - ``SQLSTATE (22)``
    - Each SQLSTATE in the class ``22``

  * - ``SQLSTATE (22, 012)``
    - Only ``22012``

  * - ``CONSTRAINT c``
    - A violation of the constraint ``c``. If ``c`` has no schema, the schema
      is ``PUBLIC``.

``CONTINUE`` stops the jump to the label.

If more than one condition applies, the program goes to the label of the first
of these:

#. A violated constraint
#. The SQLSTATE
#. The class of the SQLSTATE
#. ``SQLEXCEPTION``, ``SQLWARNING`` or ``NOT FOUND``

A ``WHENEVER`` replaces the earlier ones that it includes. For example,
``WHENEVER SQLEXCEPTION CONTINUE`` also stops each ``SQLSTATE`` or
``CONSTRAINT`` for an exception. ``WHENEVER SQLSTATE (23) CONTINUE`` stops
each ``CONSTRAINT``.

Limits
------

The precompiler is simple. Thus, it has these limits:

- ``EXEC SQL`` must be on one line, with spaces between the two words. The
  precompiler does not find it in a C comment or string.
- The statement ends at the first semicolon that is not in an SQL string,
  delimited identifier or comment.
- A declare section can contain only host variable definitions, with one type
  in each (such as ``long a, b = 2;``). It cannot contain ``#define`` or other
  C.
- The precompiler does not read the files of ``#include``. Thus, the host
  variables and the statements must be in the same file.
