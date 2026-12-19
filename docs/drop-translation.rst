DROP TRANSLATION
================

.. contents::

Syntax
------

.. code-block:: text

  DROP TRANSLATION <translation_name>

Delete a translation that ``CREATE TRANSLATION`` created (see
:doc:`create-translation`). The name is in the current schema if it doesn't
have a schema. The translations in the ``INFORMATION_SCHEMA`` can't be dropped.

The translation can't be dropped (the error is ``2BP01``) while a ``CHECK``
constraint or a view uses it. A translation that was copied from it doesn't
use it.

``DROP SCHEMA ... CASCADE`` drops the translations of the schema in the same
way (see :doc:`drop-schema`).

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
