.. vernacular: checked

SQL Compliance
==============

.. contents::

The aim of vsql is to comply with the SQL standard (ISO/IEC 9075), for the BNF
syntax and the mandatory features. The standard has parts, and vsql uses three
of them. Each part has its own page:

.. list-table::
   :header-rows: 1

   * - Document
     - Defines
     - Mandatory features
     - Optional features

   * - :doc:`sql-compliance-9075-2`
     - The SQL language
     - :features:`2 mandatory`
     - :features:`2 optional`

   * - :doc:`sql-compliance-9075-3`
     - The C API
     - :features:`3 mandatory`
     - None

   * - :doc:`sql-compliance-9075-11`
     - The tables that describe a database
     - :features:`11 mandatory`
     - :features:`11 optional`

The counts include subfeatures, and count only the features that vsql fully
supports (✅ on the page of the part). Part 3 is the SQL:2003 working draft
(2003-09) and Part 11 is the SQL:2008 committee draft (2006-02).

.. toctree::
   :hidden:

   sql-compliance-9075-2.rst
   sql-compliance-9075-3.rst
   sql-compliance-9075-11.rst

Each part is pinned to one edition of the standard (see :doc:`standard-index`).
Each page uses only that edition, and its feature IDs, feature names and table
numbers can be different in other editions. The mandatory features of each part
show that vsql must have many more features before it is fully compliant.

Standard Index
--------------

The pages for each part are by feature. For the most detailed compliance notes,
see :doc:`standard-index`. It has each rule of each Subclause, and it records:

- whether vsql has the rule, where, and how it is tested
- the rules that do not apply, or that need a closer look

To show a summary of it, use:

.. code-block:: sh

  scripts/standard-index.py report      # each part
  scripts/standard-index.py report 2    # each clause of Part 2

For each part (or clause), the summary shows these counts:

- the number of rules
- the percentage of the rules that a person examined
- the percentage of the examined rules that apply to vsql, and that vsql has (a
  rule that vsql has only partially counts as half)
- the number of rules that are missing, that do not apply (``n/a``), and that
  are not clear

Then it lists the rules that need attention. These are the rules that are
missing (with their issue), partial, without a test, different on purpose, or
not clear. A rule that no person examined is not counted as implemented or as
missing. Thus, the percentage implemented is only for the rules that a person
examined.

See Also
--------

- `SQL compliance on Wikipedia <https://en.wikipedia.org/wiki/SQL_compliance>`_
