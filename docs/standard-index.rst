.. vernacular: checked

Standard Index
==============

.. contents::

The standard index (in ``docs/standard/``) has a row for every Subclause and
every numbered rule (Syntax Rules, Access Rules, General Rules, Conformance
Rules and, for Part 11, the numbered items of the Description) of the parts of
the SQL standard that vsql implements. Each row shows if vsql implements the
rule, where, and how the tests examine it.

:doc:`sql-compliance` shows which features vsql supports. The index has more
detail. Use it to find each rule that vsql does not do yet, or that needs
more examination.

The standard is copyrighted, so the index only has the numbers and titles of
the Subclauses, never the text of the rules. Notes are in our own words.

Editions
--------

vsql is pinned to one edition of each part of the SQL standard. The index, all
citations in the code and the behavior of vsql follow the pinned edition. This
is also true when a newer edition (or a different draft) of the part is
available:

.. list-table::
   :header-rows: 1

   * - Part
     - Pinned edition
     - Document
     - Folder in ``standard_docs/``

   * - 1 (Framework)
     - ISO/IEC 9075-1:2023
     - SQL:2023
     - ``ISO_IEC 9075-1 2023 Framework``

   * - 2 (Foundation)
     - ISO/IEC 9075-2:2023
     - SQL:2023
     - ``ISO_IEC 9075-2 2023 Foundation``

   * - 3 (Call-Level Interface)
     - ISO/IEC 9075-3:2003
     - SQL:2003 working draft (2003-09)
     - ``ISO_IEC 9075-3 2003 WD Call-Level Interface (CLI)``

   * - 11 (Information and Definition Schemas)
     - ISO/IEC 9075-11:2006
     - SQL:2008 committee draft (2006-02)
     - ``ISO_IEC 9075-11 2006 CD Information and Definition Schemas (Schemata)``

``docs/standard/editions.txt`` has the editions. For each edition, it has the
folder and the SHA-256 of the PDF that the index comes from. The PDF in the
folder can have any file name, but it must have that SHA-256. Some drafts do
not have a year of their own (the Part 11 draft is
"ISO/IEC CD 9075-11:200x(E)"). A citation of such a draft uses the year of the
date on the draft.

All other documents in ``standard_docs/`` are only for reference, such as
ISO/IEC 9075-2:2016, the other SQL:2003 drafts and SQL/MM (ISO/IEC 13249). They
can explain the background of a rule. But the code never cites them, and vsql
does not follow them where they are different from the pinned edition. A change
to a different edition of a part is a change of its own:

#. Put the PDF in its own folder in ``standard_docs/``. Update the part in
   ``editions.txt`` (its citation, SHA-256 and folder) and in the table above.
#. Run ``scripts/standard-index.py generate``. It keeps the status, code, tests
   and note of each row that still exists. It shows the reviewed rows that do
   not exist in the new edition (because it gave them new numbers). Move these
   rows manually.
#. Run ``make check-standard-index``. It fails for each citation of the old
   edition. Compare each of these citations with the new edition.

Files
-----

There is a directory for each part (such as ``docs/standard/part2/``) with a
file for each clause (``08.txt`` for 8), which has the rows of every Subclause
within it (such as 8.8 and 8.8.1). Each Subclause starts with a heading line
(such as ``# 8.8, <null predicate>``).

Each row is one line. Spaces divide the columns:

.. code-block:: text

  8.8/GR/2.a               implemented  vsql/std_2_8_8_null_predicate.v tests/std_2_8_8_null.sql NULL is NULL

.. list-table::
  :header-rows: 1

  * - Column
    - Content

  * - ID
    - The Subclause. For a rule, the section and the rule follow it (see
      below).

  * - Status
    - One of the `Statuses`_.

  * - Code
    - The files that implement the rule, or ``-``. Commas (with no spaces)
      divide the files. Each file must cite the rule (or a rule that contains
      it, or a rule in it).

  * - Tests
    - The test files of the rule, or ``-``. Commas divide the files.

  * - Note
    - The remaining text of the line, in our own words. It is optional, but
      some statuses need it.

The section of a rule is ``SR`` (Syntax Rules), ``AR`` (Access Rules), ``GR``
(General Rules), ``CR`` (Conformance Rules) or ``DE`` (Description). A dot
divides each level of the rule. Thus, ``8.8/GR/2.b.i`` is General Rule 2) b) i)
of 8.8.

Statuses
--------

.. list-table::
   :header-rows: 1

   * - Status
     - Meaning

   * - ``todo``
     - Not reviewed yet. Every row starts as ``todo``.

   * - ``implemented``
     - Implemented and tested. Needs code and tests.

   * - ``untested``
     - Implemented, but no test examines it. Needs code. It counts as
       implemented, but the report shows it.

   * - ``partial``
     - Implemented, but not fully. Needs code and tests. The note says what is
       missing.

   * - ``missing``
     - Applies to vsql, but vsql does not implement it. The note needs an issue
       (``#123``).

   * - ``deviates``
     - Implemented differently on purpose. The note needs an issue (``#123``)
       that explains why.

   * - ``n/a``
     - Does not apply, because it needs something that vsql does not support.
       The note says what (if possible, a Feature ID, such as ``S023``).

   * - ``definition``
     - Only defines terms that other rules use, so there is nothing to
       implement on its own.

   * - ``container``
     - Only groups the rules within it (such as "Case:"). The generator marks
       the ones that are only "Case:" or "Otherwise:".

   * - ``impl-defined``
     - Implementation-defined. The note says what vsql does.

   * - ``untestable``
     - A test cannot see it (such as which of many equal values a function
       returns). The note says why.

   * - ``unclear``
     - Needs someone to interpret it. The note says what is not clear.

Citations
---------

A citation of the standard in the code looks like:

.. code-block:: text

  ISO/IEC 9075-2:2023, 8.8, <null predicate>, General Rules, 2.a

The title (``<null predicate>``) and the rules are optional. The title must be
the title of the Subclause, or one of the ``<...>`` names in it (such as
``<token>`` for 5.2, ``<token> and <separator>``). Several rules are written as
``2, 4 and 5`` or ``2-4``. Rules are always plural ("Syntax Rules, 2"), and a
dot divides each level (``2.b.i``, not ``2b.i``).

A citation can continue on more lines of a comment. Describe the rule in your
own words near it. Do not copy the text of the standard.

Checking
--------

.. code-block:: sh

  make check-standard-index

checks (without the PDFs) that:

- Every citation in the code is for the edition in ``editions.txt``, and its
  Subclause, title and rules are in the index.
- Every row has a known status, and the code, tests and note that its status
  needs. Each code file must cite the rule.

Then it shows how many rows of all parts are ``implemented``, ``deviates``
or ``impl-defined``, such as::

  Standard index: 8009 of 18806 rules (implemented, deviates or impl-defined)

CI runs it, and shows that count in the "Stats for nerds" status of each
commit.

Reviewing a Subclause
---------------------

The PDFs are in ``standard_docs/``, which is not in git. With them (and
``pypdf``), this command shows the rows of a Subclause. Each row has the text of
the rule and the code that cites it:

.. code-block:: sh

  scripts/standard-index.py show 2 8.8

To review a Subclause:

#. Set the status of each row (and its code, tests and note).
#. Add a citation to the code that implements each rule.
#. Run ``make check-standard-index``.

You can change the rows manually, or with ``set`` (which does not need the
PDFs). An ID that ends with ``*`` sets the row and all rules in it:

.. code-block:: sh

  scripts/standard-index.py set 2 8.8/GR/2.a implemented \
    vsql/std_2_8_8_null_predicate.v tests/std_2_8_8_null.sql
  scripts/standard-index.py set 2 '8.2/GR/1.b.ii*' n/a - - 'arrays (S091)'

Reports
-------

``scripts/standard-index.py report`` (or ``report 2`` for each clause of Part 2)
shows how much of the index is reviewed and implemented. It also shows the rows
that need attention (see :doc:`sql-compliance`). It does not need the PDFs.

Each row is one line, thus it is easy to find the remaining work, for example:

.. code-block:: sh

  # Clauses that haven't been fully reviewed yet.
  grep -l ' todo ' docs/standard/part2/*.txt

  # Rules that need someone to interpret them.
  grep -r ' unclear ' docs/standard

  # The issues for missing rules.
  grep -rh ' missing ' docs/standard | grep -o '#[0-9]*' | sort -u
