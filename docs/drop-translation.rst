DROP TRANSLATION
================

``DROP TRANSLATION`` deletes a translation that ``CREATE TRANSLATION`` created
(see :doc:`create-translation`).

.. contents::

Syntax
------

.. code-block:: text

  DROP TRANSLATION <translation_name>

If the name has no schema, the translation is in the current schema. You
cannot drop the translations in the ``INFORMATION_SCHEMA``.

You cannot drop the translation while a ``CHECK`` constraint, a domain, a view, an
SQL function or a procedure uses it (``2BP01``). A copy of the translation does
not use it.

``DROP SCHEMA ... CASCADE`` drops the translations of the schema in the same
way (see :doc:`drop-schema`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - A ``CHECK`` constraint, a domain, a view, an SQL function or a procedure uses
      the translation.

  * - ``42501``
    - The translation is in the ``INFORMATION_SCHEMA``.

  * - ``42704``
    - The translation does not exist.

Examples
--------

.. code-block:: sql

  CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
  DROP TRANSLATION up;
  -- msg: CREATE TRANSLATION 1
  -- msg: DROP TRANSLATION 1

See Also
--------

- :doc:`create-translation`
