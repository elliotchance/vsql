.. vernacular: checked

SQL Standard
============

`ISO/IEC 9075 <https://www.iso.org/standard/76583.html>`_ is the formal name of
the *SQL standard*. A new
`version is published <https://en.wikipedia.org/wiki/SQL#Standardization_history>`_
every few years.

Each version has many parts.
`Part 2: Foundation (SQL/Foundation) <https://www.iso.org/standard/76584.html>`_
is the largest part (it has the most pages). It has the syntax and the
behavior of the core SQL language. It is also the most important part for this
project.

vsql follows **SQL:2023** (ISO/IEC 9075-2:2023), and these parts:

- `Part 3: Call-Level Interface (SQL/CLI) <https://www.iso.org/standard/63557.html>`_,
  for the :doc:`C library <language-c>`.
- `Part 11: Information and Definition Schemas (SQL/Schemata) <https://www.iso.org/standard/63565.html>`_,
  for the ``INFORMATION_SCHEMA``.

vsql follows only one edition of each part, also when a newer edition is
available (see :ref:`standard-index:Editions`).

The name of a source file has the part and section of the standard that it
implements (such as ``std_2_14_14_update_statement_searched.v`` for Part 2,
section 14.14). :doc:`sql-compliance` shows which features vsql supports, and
:doc:`standard-index` has the status of each rule.

Most of the features that people use frequently were in the standard by 2003.
Thus, older versions (such as 1999) are still useful, because they have most of
the core features.

**The SQL Standard is not free (and is very expensive).** This is also true for
all previous versions. This is a problem for an open-source project. We cannot
include a copy of the standard. Thus, the list below gives the locations where
some versions are available:

* `SQL:2016 Foundation Grammar (BNF) <https://jakewheat.github.io/sql-overview/sql-2016-foundation-grammar.html>`_
* `SQL:2003 (working draft) <https://synthesis.frccsc.ru/synthesis/student/oodb/essayRef/sqlFoundation.pdf>`_
* `SQL:1999 (final draft) (1) <https://web.cecs.pdx.edu/~len/sql1999.pdf>`_
* `SQL:1999 (final draft) (2) <http://courses.cms.caltech.edu/cs123/sql99std/ansi-iso-9075-2-1999.pdf>`_
* `SQL-99 Complete, Really <https://sql-99.readthedocs.io/en/latest/>`_ is the
  digital version of
  `the book with the same name <https://www.amazon.com/SQL-99-Complete-Really-Peter-Gulutzan/dp/0879305681>`_,
  from CrateDB.
