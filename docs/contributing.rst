.. vernacular: checked

Contributing
============

This page is for the developers of vsql. Send bug reports and ideas as
`GitHub issues <https://github.com/elliotchance/vsql/issues>`_.

Before you change vsql, read
`AGENTS.md <https://github.com/elliotchance/vsql/blob/main/AGENTS.md>`_. It has a
checklist for each type of change (such as a function, a statement or an
optimization), and the problems that reviews find most often. It is for people
and for coding agents, which read it automatically.

.. contents::

Building from Source
--------------------

vsql is built and tested with the latest V, so update V first with ``v up``.
Then:

.. code-block:: sh

  make bin/vsql       # macOS and linux
  make bin/vsql.exe   # windows

V only generates the C, which goes into ``amalgamation/`` (``make
amalgamation``). Then the C compiler builds the binary from it with ``-O2``.
This takes approximately one minute (see `Building Faster`_).

Before you send a pull request, run ``make fmt``, and make sure that
``make test`` passes (see :doc:`testing`). CI fails if ``make fmt`` changes a
file. ``make fmt-verify`` does this check.

If you change a C file, also run ``make c-fmt``. It needs clang-format, and CI
uses version 21.1.8 (``pip install clang-format==21.1.8``). Another version can
format a file differently. ``make c-fmt-verify`` checks the C files.

Comments
^^^^^^^^

The comments of the code are in Simplified Technical English (ASD-STE100). This
makes them clear to people (and to LLMs) that do not have English as their
first language. `vernacular <https://github.com/elliotchance/vernacular>`_
checks them. ``vernacular.dict`` has the technical nouns of vsql that
vernacular must accept. To run the check, use:

.. code-block:: sh

  make check-vernacular VERNACULAR=path/to/vernacular

vernacular reports two types of problem:

- A **warning** is a guess, such as a word that can be a noun or a verb. Read
  it, and change the comment if the warning is correct. Warnings do not fail
  the check.
- An **error** fails the check (in CI too), unless ``vernacular.baseline`` has
  it. The baseline has only the errors that are false positives (bugs of
  vernacular). If you find a new false positive, add the line that the check
  shows (without the line and column) to the baseline. Add a comment that
  says why it is wrong.

``libvsql/utest.h`` is not checked, because it is a copy of
`utest.h <https://github.com/sheredom/utest.h>`_.

The pages of the documentation are also checked, but only the pages that have
``.. vernacular: checked`` as their first line (see `Writing Documentation`_).

Building Faster
^^^^^^^^^^^^^^^

The binaries (such as ``bin/vsql``) are built the same way as the released
binaries. V generates their C (the amalgamation) with ``-prod``, and the C
compiler compiles it with ``-O2`` from ``CFLAGS``.

The V tests in ``vsql/`` (the SQL, unit and B-tree tests) use the same C
compiler and ``CFLAGS`` (``TEST_OPTIMIZE`` in the Makefile). But they do not
use ``-prod``, because it removes every ``assert``. A build of vsql with
``-O2`` takes one to a few minutes. Thus, ``make test`` builds it as few times
as possible (see :doc:`testing`). The other tests (the ORM tests and the
examples) run for approximately one second. Thus, they use the default C
compiler of V (tcc), which builds them in seconds.

``TEST_OPTIMIZE=`` builds the V tests with tcc too. The quicker option
changes with the machine. In CI, the SQL tests ran 2.4 to 3.6 times quicker
with ``-O2``. But their build took 2 to 8 minutes, not 12 to 33 seconds:

.. list-table::
  :header-rows: 1

  * - Runner
    - Quicker option
    - Time of the SQL tests

  * - Linux x86-64
    - tcc
    - 6 minutes with tcc, 8 with ``-O2``

  * - Linux ARM64
    - tcc
    - 4 minutes with tcc, 11 with ``-O2``

  * - macOS x86-64
    - ``-O2``
    - 7 minutes with ``-O2``, 12 with tcc

  * - macOS ARM64
    - Approximately the same (CI uses ``-O1``)
    - 6 minutes

  * - Windows
    - tcc (or clang with no optimization on ARM64)
    - Approximately the same

When you work on a change, run only the tests for it (such as ``TEST=std_11_5_
make sql-test``, see :doc:`testing`). Let CI run the other tests.
``COVERAGE=0`` does not measure the coverage.

``CFLAGS=-O0`` builds in a fraction of the time, but the result runs many times
slower. Thus, it is only quicker for a short run, such as a test of
``bin/vsql`` or of some unit tests:

.. code-block:: sh

  make bin/vsql CFLAGS=-O0
  v -d vsqltest -cc cc -cflags -O0 test vsql/row_test.v

For the SQL tests, ``-O2`` is quicker, also for a small number of tests. On an
Apple Silicon Mac, ``TEST=std_11_5_ make sql-test COVERAGE=0`` (1,040
statements) took these times:

.. list-table::
  :header-rows: 1

  * - ``CFLAGS``
    - Build
    - Tests
    - Total

  * - ``-O2``
    - 45 seconds
    - 14 seconds
    - 59 seconds

  * - ``-O0``
    - 14 seconds
    - 80 seconds
    - 94 seconds

When only ``CFLAGS`` changes, make does not build ``bin/vsql`` again. Thus, to
change between them, remove ``bin/vsql`` first.

Debugging
---------

Termination signals frequently do not give much context. The ``lldb`` debugger
can give you more information:

.. code-block:: sh

   v examples/memory.v && lldb -o run examples/memory

Documentation
-------------

The documentation is built and published automatically at
`vsql.readthedocs.io <https://vsql.readthedocs.io/en/latest/>`_.

To build the documentation on your computer, use:

.. code-block:: sh

   make docs

If you get an error, some dependencies can be missing. Install them in a
virtual environment, because the Pygments of some systems is too old for
Sphinx:

.. code-block:: sh

   python3 -m venv .venv
   . .venv/bin/activate
   pip install -r docs/requirements.txt

Warnings are errors, so fix all warnings that ``make docs`` shows.

``make docs`` builds only the parts that it thinks changed. To build all of the
documentation again, use:

.. code-block:: sh

   make clean-docs docs

``make docs`` also generates some pages (``make snippets``):

- ``docs/v-api.rst``, from the doc comments of the V client library.
- ``docs/libvsql.h.rst``, from the comments of ``libvsql/libvsql.h``.
- ``docs/keywords.rst``, from the key words of the parser.
- ``docs/functions-index.rst`` and the function descriptions in
  ``docs/functions-*.rst``, from ``vsql/v601_function_docs.v``.

CI runs ``make clean-docs docs``, and it fails if a generated page changes.
Thus, commit them with your change.

Writing Documentation
^^^^^^^^^^^^^^^^^^^^^

The documentation is in Simplified Technical English, the same as the comments
of the code (see `Comments`_). The pages change to it one section at a time.
When a page is examined, it gets ``.. vernacular: checked`` as its first line,
and then ``make check-vernacular`` checks it. To examine a page:

#. Make sure that it is correct. Compare each statement with the code, and run
   each example with a ``vsql`` that you built from ``main``. If the page is
   wrong, correct it. If the code is wrong, open an issue for the bug.
#. Make the structure clear. Use a table where it is better than a list (see
   below). Do not write the same thing on two pages: write it on one page, and
   put a link to it on the other.
#. Correct the problems that vernacular finds, and add the marker.

Use a table when the items of a list each have the same set of properties, such
as:

- the options of a command (name, value, default)
- the flags of a function (flag, what it does)
- the errors that a statement can cause (SQLSTATE, cause)
- a comparison of functions or of syntaxes (what each one does, and how)

Use a list for the steps of a procedure, or for items that do not have the same
properties. Keep the cells of a table short, because vernacular checks each
cell as text.

A page that ``make docs`` generates (such as ``docs/v-api.rst``) is changed
where it is generated from, not in the page.

Parser
------

The parser is a hand-written recursive-descent parser (``vsql/parser.v``). Each production of the SQL standard (ISO/IEC 9075-2:2023,
see :doc:`sql-standard`) that vsql has is a method of ``Parser``. The method
has the name of the production, and it is in the file of the production (such
as ``Parser.commit_statement`` in ``vsql/std_2_17_7_commit_statement.v``). Its
comment cites the section of the production.

The lexer makes the tokens (``vsql/lexer.v``). The tokens and key words are in
``vsql/tokens.v``. The parser uses precedence climbing for expressions. Each
level of operators (``OR``, ``AND``, ``NOT``, the predicates, ``+`` and ``-``,
``*`` and ``/``, ``||``) is a method that reads the level below it. The
operators are left associative.

If the tokens are not what a method parses, the method returns ``unhandled()``
(a ``ParseUnhandled``). This is a syntax error, unless the caller tries a
different production.

Lookahead Decisions
^^^^^^^^^^^^^^^^^^^

The parser uses the next token, and sometimes the tokens after it, to decide
what to parse. The list below has the decisions that need more than the next
token. It also has the decisions between two productions that start the same
way. Each decision has a test in ``tests/impl_parser_decisions.sql``.

- **The statement**: its first token decides it. For ``CREATE``, ``DROP``,
  ``ALTER`` and ``SET``, the second token decides it too.
- **A value without an operator**, such as a column or a literal, is a
  ``boolean_value_expression``, because its type is not known. An expression
  is a ``common_value_expression`` only if an operator or a function gives its
  type, or if it is in parentheses (``Parser.common_or_boolean_from``).
- **A predicate**: the token after its first operand decides it. This token is
  a comparison operator, ``IS``, ``BETWEEN``, ``IN``, ``LIKE``, ``ILIKE``,
  ``SIMILAR``, ``MATCH`` or ``OVERLAPS``. It can also be ``NOT``, followed by
  ``BETWEEN``, ``IN``, ``LIKE``, ``ILIKE`` or ``SIMILAR``
  (``Parser.at_predicate``).
- **A left parenthesis** where a value is necessary is a subquery if a query
  starts after it (after zero or more parentheses). If not, it is a value in
  parentheses, or a row if it has a comma. ``((SELECT 1))`` is a subquery of
  the query ``(SELECT 1)``, but ``((SELECT 1) + 1)`` is not a subquery. Thus,
  the parser tries the subquery first. If that fails, the parser goes back and
  reads a value (``Parser.parenthesized``). The parser goes back only here and
  for the derived table below.
- **A query in parentheses** is the full query, unless a set operator,
  ``ORDER BY``, ``OFFSET``, ``FETCH`` or ``LIMIT`` follows it. Then it is the
  first ``query_primary`` (``Parser.query_expression_without_with``).
- **A table in parentheses** in ``FROM`` is a derived table if a query starts
  after the parenthesis. But if a token other than a right parenthesis follows
  the query, it is not a derived table, such as
  ``((SELECT 1) AS t JOIN u ON TRUE)``. Thus, the parser tries the derived
  table first (``Parser.table_factor_or_parenthesized_joined_table``).
- **A JOIN** with ``ON`` or ``USING`` has a full table reference on its right.
  Thus, ``a JOIN b JOIN c ON x ON y`` is ``a JOIN (b JOIN c ON x) ON y``. The
  right side of a ``CROSS JOIN`` or ``NATURAL JOIN`` is only a table.
- **A name followed by a left parenthesis** is a function. An identifier chain
  followed by ``(`` is a routine invocation. If ``FILTER`` or ``WITHIN GROUP``
  follows it, it is an aggregate function. ``IF (`` is always the ``IF``
  function, and ``NEXT VALUE`` is always a ``<next value expression>``. This is
  true although ``IF`` and ``NEXT`` are non-reserved words.
- **NULL** is a value only before ``::`` (a cast). If not, it is a ``<null
  specification>``, which is permitted only in some locations (such as
  ``CAST``).
- **ALL, SOME or ANY** after a comparison operator is a quantified comparison
  if a subquery follows it. ``SOME`` and ``ANY`` are also aggregate functions.
  Thus, ``x = ANY ((SELECT 1) + 1)`` is a comparison with ``ANY``.
- **IN** is followed by a subquery if a query starts after the left
  parenthesis. If not, a list of values follows it.
- **LIMIT** ``n, m`` is an offset and a count, and ``LIMIT n`` is a count.
- **TIME and TIMESTAMP** followed by ``WITH`` or ``WITHOUT`` have a time zone.
- **A FETCH orientation** (``NEXT``, ``PRIOR``, ``FIRST`` or ``LAST``) is
  followed by ``FROM``. If not, it is the name of the cursor.
- **IF NOT** and **IF EXISTS** after ``CREATE`` or ``DROP`` have that meaning
  only when ``NOT`` or ``EXISTS`` follows ``IF``, because ``IF`` can be a name.
- **A column definition** is a generation clause if a left parenthesis follows
  ``GENERATED ALWAYS AS``. If not, it is an identity column. ``NOT
  DEFERRABLE`` is a constraint characteristic, and ``NOT NULL`` is a
  constraint.
- **CREATE TABLE** followed by names in parentheses and ``AS`` has a query. If
  not, the parentheses have the table elements.
- **INSERT** followed by a left parenthesis has a column list, unless a query
  starts after the parenthesis. ``VALUES`` followed by a set operator or a
  clause is the start of a query, not the rows of the ``INSERT``.
- **WHERE CURRENT OF** makes an ``UPDATE`` or ``DELETE`` positioned.
- **A parameter of CREATE FUNCTION** has a name if more than a comma or a right
  parenthesis follows it.

Syntax Errors
^^^^^^^^^^^^^

A syntax error is at the furthest token that the parser examined
(``Parser.look``). All of the possible parses failed at that token or before
it. The error shows the tokens that were necessary at that location. But
it shows them only if there are four or fewer, and the parser tried each of
them with ``accept`` or ``expect``. If the parser used ``peek`` (for example, to
decide what to do), the list can be incomplete, so the error does not show it.

``vsql/syntax_error.v`` adds the location of the error, and a hint for some
frequent mistakes.

Testing
-------

Most tests are SQL files in ``tests/``. See :doc:`testing`.
