DROP SCHEMA
===========

``DROP SCHEMA`` deletes a schema.

.. contents::

Syntax
------

.. code-block:: text

  DROP SCHEMA [ IF EXISTS ] <schema_name> { CASCADE | RESTRICT }

The statement must have ``CASCADE`` or ``RESTRICT``:

.. list-table::
  :header-rows: 1

  * - Option
    - What it does

  * - ``RESTRICT``
    - If the schema is not empty, the error is ``2BP01``, and nothing changes.

  * - ``CASCADE``
    - vsql drops the schema and all of the objects in it.

``CASCADE`` also drops these objects in other schemas (see :doc:`drop-table`,
:doc:`drop-view` and :doc:`drop-function`):

- A ``FOREIGN KEY`` that references one of the tables of the schema.
- A view, function or procedure that uses one of the tables, views or functions
  of the schema.

``CASCADE`` drops each collation of the schema like :doc:`drop-collation` with
``CASCADE``. Thus, a column in a different schema that uses the collation gets
the default collation.

``CASCADE`` drops each domain of the schema like ``DROP DOMAIN`` with ``CASCADE``
(see :doc:`drop-domain`). Thus, a column in a different schema that uses the domain
keeps the data type. If a ``CAST`` in a different schema uses the domain, the
error is ``2BP01``.

``CASCADE`` drops each distinct type of the schema like ``DROP TYPE`` with
``CASCADE`` (see :doc:`drop-type`). Thus, it also drops each column in a different
schema that has the type.

``CASCADE`` then drops each translation, and then each character set, of the
schema like a ``DROP TRANSLATION`` and a ``DROP CHARACTER SET``. Thus, if an
object in a different schema uses one of them, the error is ``2BP01`` (see
:doc:`drop-translation` and :doc:`drop-character-set`). The error is the same if
a table in a different schema calls one of the functions in a ``CHECK``
constraint or a generated column.

The temporary objects of the connection are also objects of the schema. If a
different connection has temporary objects in the schema, the error is ``2BP01``,
also with ``CASCADE``. That connection must drop them or close first (see
:ref:`catalogs-and-schemas:Temporary Objects`).

With ``IF EXISTS``, a schema that does not exist does not cause an error.
Nothing changes, and the result is ``DROP SCHEMA 0``. A catalog that does not
exist is still an error. If the schema exists, the statement is the same as
``DROP SCHEMA``, with the same ``CASCADE``, ``RESTRICT`` and errors. Thus, the
statement must still have ``CASCADE`` or ``RESTRICT``.

``IF EXISTS`` is a vsql extension, not standard SQL. The SQL flagger flags it
with ``V102-01`` (see :doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - With ``RESTRICT``, the schema is not empty. With ``CASCADE``, an object in
      a different schema uses a translation or character set of the schema. Or, a
      table in a different schema calls a function of the schema. Or, a different
      connection has temporary objects in the schema.

  * - ``3D000``
    - The catalog does not exist.

  * - ``3F000``
    - The schema does not exist (without ``IF EXISTS``).

Examples
--------

.. code-block:: sql

  DROP SCHEMA warehouse CASCADE;

See Also
--------

- :doc:`catalogs-and-schemas`
- :doc:`create-schema`
