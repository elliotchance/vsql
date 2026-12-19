Contributing
============

This page is aimed at developers of vsql. Bug reports and ideas are welcome as
`GitHub issues <https://github.com/elliotchance/vsql/issues>`_.

.. contents::

Building from Source
--------------------

vsql is built and tested with the latest V, so update V first with ``v up``.
Then:

.. code-block:: sh

  make bin/vsql       # macOS and linux
  make bin/vsql.exe   # windows

V only generates the C, which is put in ``amalgamation/`` (``make
amalgamation``), and the binary is built from that with the C compiler, with
``-O2``, which takes about a minute (see `Building Faster`_).

Before sending a pull request, run ``make fmt`` and make sure ``make test``
passes (see :doc:`testing`). CI fails if ``make fmt`` would change anything,
which ``make fmt-verify`` checks.

If you change a C file, also run ``make c-fmt``. It needs clang-format, and CI
uses version 21.1.8 (``pip install clang-format==21.1.8``). Another version can
format a file differently. ``make c-fmt-verify`` checks the C files.

Comments
^^^^^^^^

The comments of the code are in Simplified Technical English (ASD-STE100), so
that they are clear to people (and to LLMs) that do not have English as their
first language. `vernacular <https://github.com/elliotchance/vernacular>`_
checks them, and ``vernacular.dict`` has the technical nouns of vsql that it
must accept. Run the check with:

.. code-block:: sh

  make check-vernacular VERNACULAR=path/to/vernacular

vernacular reports two types of problem:

- A **warning** is a guess, such as a word that can be a noun or a verb. Read
  it, and change the comment if the warning is correct. Warnings do not fail
  the check.
- An **error** fails the check (in CI too), unless ``vernacular.baseline`` has
  it. The baseline has only the errors that are false positives (bugs of
  vernacular). If you find a new false positive, add the line that the check
  shows (without the line and column) to the baseline, with a comment that
  says why it is wrong.

``libvsql/utest.h`` is not checked, because it is a copy of
`utest.h <https://github.com/sheredom/utest.h>`_.

The pages of the documentation are also checked, but only the pages that have
``.. vernacular: checked`` as their first line (see `Writing Documentation`_).

Building Faster
^^^^^^^^^^^^^^^

The binaries (such as ``bin/vsql``) are built the same way as the ones that are
released: their C (the amalgamation) is generated with ``-prod`` and compiled
with ``-O2`` from ``CFLAGS``. The V tests in
``vsql/`` (the SQL, unit and B-tree tests) are built with the same C compiler
and ``CFLAGS``, but not ``-prod``, since it removes every ``assert``
(``TEST_OPTIMIZE`` in the Makefile). Building vsql with ``-O2`` takes one to a
few minutes, so ``make test`` builds it as few times as it can (see
:doc:`testing`). The other tests (the ORM tests and the examples) only run for
about a second, so they're built with V's default C compiler (tcc), which takes
seconds.

``TEST_OPTIMIZE=`` builds the V tests with tcc as well. Which is quicker
overall depends on the machine. In CI, the SQL tests ran 2.4 to 3.6 times
quicker with ``-O2``, but building them took 2 to 8 minutes rather than 12 to 33
seconds:

- Linux (x86-64 and ARM64): tcc is quicker (6 rather than 8 minutes on x86-64,
  and 4 rather than 11 on ARM64).
- macOS x86-64: ``-O2`` is quicker (7 rather than 12 minutes).
- macOS ARM64: they're about the same (6 minutes), so CI uses ``-O1``.
- Windows: the SQL tests take about as long either way, so tcc (or clang
  without optimizing on ARM64) is quicker.

While working on a change, run only the tests for it (such as ``TEST=std_11_5_
make sql-test``, see :doc:`testing`), and leave the rest to CI. ``COVERAGE=0``
skips the coverage. ``CFLAGS=-O0`` builds in a fraction of the time, but what's
built runs several times slower, so it's only quicker for something that runs
briefly, such as trying out ``bin/vsql`` or a few unit tests:

.. code-block:: sh

  make bin/vsql CFLAGS=-O0
  v -d vsqltest -cc cc -cflags -O0 test vsql/row_test.v

For the SQL tests, ``-O2`` is quicker, even for a few of them. On an Apple
Silicon Mac, ``TEST=std_11_5_ make sql-test COVERAGE=0`` (1,040 statements)
took 59 seconds with ``-O2`` (45 to build, 14 to run the tests), and 94 seconds
with ``-O0`` (14 to build, 80 to run the tests).

make doesn't build ``bin/vsql`` again when only ``CFLAGS`` changes, so remove
it first to switch between them.

Debugging
---------

Termination signals often don't give much context, you can get more information
by using the ``lldb`` debugger:

.. code-block:: sh

   v examples/memory.v && lldb -o run examples/memory

Documentation
-------------

Documentation is built and published automatically at
`vsql.readthedocs.io <https://vsql.readthedocs.io/en/latest/>`_.

You can generate the documentation locally with:

.. code-block:: sh

   make docs

If you receive an error, you might be missing some dependencies. Install them
in a virtual environment, since some systems have a Pygments that's too old for
Sphinx:

.. code-block:: sh

   python3 -m venv .venv
   . .venv/bin/activate
   pip install -r docs/requirements.txt

Warnings are errors, so fix any that ``make docs`` prints.

``make docs`` will only regenerate the parts that it thinks have changed. To
rebuild the entire docs you can use:

.. code-block:: sh

   make clean-docs docs

``make docs`` also generates ``docs/v-api.rst`` from the doc
comments of the V client library, and ``docs/libvsql.h.rst`` from the comments
of ``libvsql/libvsql.h``. CI runs ``make clean-docs docs`` and fails if they
changed, so commit them with your change.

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

The parser is a hand-written recursive-descent parser (``vsql/parser.v``).
Each production of the SQL standard (ISO/IEC 9075-2:2023, see
:doc:`sql-standard`) that vsql has is a method of ``Parser``, named after the
production, in the file of the production (such as ``Parser.commit_statement``
in ``vsql/std_2_17_7_commit_statement.v``), and its comment cites the section
it comes from. The lexer makes the tokens (``vsql/lexer.v``), and the tokens and
key words are in ``vsql/tokens.v``. Expressions are parsed with precedence
climbing: each level of operators (``OR``, ``AND``, ``NOT``, the predicates,
``+`` and ``-``, ``*`` and ``/``, ``||``) is a method that reads the level
below it, and the operators are left associative.

A method returns ``unhandled()`` (a ``ParseUnhandled``) if the tokens aren't
what it parses. That's a syntax error, unless the caller tries something else.

Lookahead Decisions
^^^^^^^^^^^^^^^^^^^

The parser decides what to parse from the next token, and sometimes the tokens
after it. These are the decisions that need more than the next token, or that
choose between two productions that start the same way. Each one has a test in
``tests/impl_parser_decisions.sql``.

- **The statement** is decided by its first token, and the second one for
  ``CREATE``, ``DROP``, ``ALTER`` and ``SET``.
- **A value on its own**, such as a column or a literal, is a
  ``boolean_value_expression``, since its type isn't known. An expression is a
  ``common_value_expression`` only if it has an operator or a function that
  decides its type, or it's in parentheses (``Parser.common_or_boolean_from``).
- **A predicate** is decided by the token after its first operand: a comparison
  operator, ``IS``, ``BETWEEN``, ``IN``, ``LIKE``, ``ILIKE``, ``SIMILAR``,
  ``MATCH``, ``OVERLAPS``, or ``NOT`` followed by ``BETWEEN``, ``IN``, ``LIKE``,
  ``ILIKE`` or ``SIMILAR`` (``Parser.at_predicate``).
- **A left parenthesis** where a value is expected is a subquery if a query
  starts after it (after any number of parentheses), otherwise it's a value in
  parentheses, or a row if there's a comma. ``((SELECT 1))`` is a subquery of
  the query ``(SELECT 1)``, but ``((SELECT 1) + 1)`` isn't a subquery, so the
  subquery is tried first, and if it fails, the parser goes back and reads a
  value instead (``Parser.parenthesized``). This and the derived table below are
  the only places where the parser goes back.
- **A query in parentheses** is the whole query, unless it's followed by a set
  operator, ``ORDER BY``, ``OFFSET``, ``FETCH`` or ``LIMIT``, which makes it the
  first ``query_primary`` (``Parser.query_expression_without_with``).
- **A table in parentheses** in ``FROM`` is a derived table if a query starts
  after it, unless it's followed by something other than a right parenthesis,
  such as ``((SELECT 1) AS t JOIN u ON TRUE)``, so the derived table is tried
  first (``Parser.table_factor_or_parenthesized_joined_table``).
- **A JOIN** with ``ON`` or ``USING`` has a whole table reference on its right,
  so ``a JOIN b JOIN c ON x ON y`` is ``a JOIN (b JOIN c ON x) ON y``. The right
  of a ``CROSS JOIN`` or ``NATURAL JOIN`` is only a table.
- **A name followed by a left parenthesis** is a function, and an identifier
  chain followed by ``(`` is a routine invocation, which is an aggregate
  function if it's followed by ``FILTER`` or ``WITHIN GROUP``. ``IF (`` is always
  the ``IF`` function, and ``NEXT VALUE`` is always a ``<next value
  expression>``, even though ``IF`` and ``NEXT`` are non-reserved words.
- **NULL** is a value only before ``::`` (a cast), otherwise it's a ``<null
  specification>``, which is only allowed in some places (such as ``CAST``).
- **ALL, SOME or ANY** after a comparison operator is a quantified comparison
  if a subquery follows it. ``SOME`` and ``ANY`` are also aggregate functions,
  so ``x = ANY ((SELECT 1) + 1)`` is a comparison with ``ANY``.
- **IN** is followed by a subquery if a query starts after the left
  parenthesis, otherwise it's a list of values.
- **LIMIT** ``n, m`` is an offset and a count, and ``LIMIT n`` is a count.
- **TIME and TIMESTAMP** followed by ``WITH`` or ``WITHOUT`` have a time zone.
- **A FETCH orientation** (``NEXT``, ``PRIOR``, ``FIRST`` or ``LAST``) is followed
  by ``FROM``, otherwise it's the name of the cursor.
- **IF NOT** and **IF EXISTS** after ``CREATE`` or ``DROP`` are only that when
  they're followed by ``NOT`` or ``EXISTS``, since ``IF`` can be a name.
- **A column definition** is a generation clause if ``GENERATED ALWAYS AS``
  is followed by a left parenthesis, otherwise it's an identity column. ``NOT
  DEFERRABLE`` is a constraint characteristic, and ``NOT NULL`` is a constraint.
- **CREATE TABLE** followed by names in parentheses and ``AS`` has a query,
  otherwise the parentheses have the table elements.
- **INSERT** followed by a left parenthesis has a column list, unless a query
  starts after it. ``VALUES`` followed by a set operator or a clause is the start
  of a query, rather than the rows of the ``INSERT``.
- **WHERE CURRENT OF** makes an ``UPDATE`` or ``DELETE`` positioned.
- **A parameter of CREATE FUNCTION** has a name if it's followed by more than a
  comma or a right parenthesis.

Syntax Errors
^^^^^^^^^^^^^

A syntax error is at the furthest token that the parser looked at, since every
way of parsing the statement failed there or before it (``Parser.look``). It
lists the tokens that were expected there only if the parser tried each one of
them with ``accept`` or ``expect``, and there are at most four. Otherwise
(such as when it looked at the token with ``peek`` to decide what to do), the
list could be missing some of them, so it isn't shown. ``vsql/syntax_error.v``
adds where the error is and a hint for some common mistakes.

Testing
-------

Most tests are SQL files in ``tests/``. See :doc:`testing`.
