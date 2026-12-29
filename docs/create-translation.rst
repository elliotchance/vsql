CREATE TRANSLATION
==================

``CREATE TRANSLATION`` creates a translation. A translation (also known as a
transliteration) changes a string of one character set into a string of a
different character set.

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ TEMPORARY ] TRANSLATION <translation_name>
    FOR <source_character_set_name> TO <target_character_set_name>
    FROM <translation_source>

  <translation_source> ::=
      <existing_translation_name>
    | FUNCTION <function_name> [ ( <data_type> [ , ... ] ) ]
    | ROUTINE <function_name> [ ( <data_type> [ , ... ] ) ]
    | SPECIFIC FUNCTION <specific_name>
    | SPECIFIC ROUTINE <specific_name>

You use a translation with ``TRANSLATE(x USING name)`` (see
:doc:`functions-string`). The ``TRANSLATIONS`` view shows the translations (see
:doc:`information-schema`).

If the name of the new translation has no schema, the translation is in the
current schema. If the source and target character sets (see
:doc:`create-character-set`) and the translation to copy have no schema, they
are in the ``INFORMATION_SCHEMA``.

Copy of a Translation
---------------------

The translation can be a copy of a translation that exists. All of the
character sets have the same characters and encoding. Thus, the character sets
of the translation to copy do not have to be the same. These translations are
in the ``INFORMATION_SCHEMA``:

.. list-table::
  :header-rows: 1

  * - Translation
    - What it does

  * - ``UPPERCASE``
    - The same as ``UPPER``.

  * - ``LOWERCASE``
    - The same as ``LOWER``.

  * - ``NFC``
    - The same as ``NORMALIZE(x, NFC)``. It composes characters, such as ``e``
      and a combining acute accent into ``é``.

Translation Function
--------------------

The translation can also use a function that the connection registered with
``create_function`` (see :doc:`language-v`). This function is in the ``VSQL``
schema:

.. list-table::
  :header-rows: 1

  * - Source
    - Function

  * - ``FUNCTION <function_name>``
    - The function with this name. Without argument types, only one function
      can have the name.

  * - ``ROUTINE <function_name>``
    - The same as ``FUNCTION``.

  * - ``SPECIFIC FUNCTION <specific_name>`` or
      ``SPECIFIC ROUTINE <specific_name>``
    - The function with this specific name. ``INFORMATION_SCHEMA.ROUTINES``
      shows the specific names.

The function must have one character string parameter of the source character
set. It must return a character string of the target character set.

The file keeps only the name and argument types of the function. Thus, each
connection that uses the translation must register the function. You cannot
use a translation with a function in a ``CHECK`` constraint, because the
function is not deterministic.

A ``CREATE TRANSLATION`` can also be an element of a ``CREATE SCHEMA`` (see
:doc:`create-schema`).

Temporary Translations
----------------------

``CREATE TEMPORARY TRANSLATION`` creates a translation that only this connection
can use. vsql drops the translation when the connection closes, and does not write
it to a file.

.. code-block:: sql

  CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
  VALUES TRANSLATE('héllo' USING public.up);
  -- msg: CREATE TRANSLATION 1
  -- COL1: HÉLLO

- The translation is in a schema, the same as a different translation. Thus, a
  ``TRANSLATE`` must have the name of the schema. The schema cannot have a permanent
  translation with the same name (``42710``). No connection can create one while the
  temporary translation exists (see
  :ref:`catalogs-and-schemas:Temporary Objects`).
- A query and the definition of a temporary object can use the translation. The
  definition of a permanent object cannot (``42704``).
- A ``DROP TRANSLATION`` of a permanent translation does not look for temporary
  objects.

``CREATE TEMPORARY TRANSLATION`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V128-01`` (see :doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2C000``
    - A character set does not exist.

  * - ``42704``
    - The translation to copy does not exist.

  * - ``42710``
    - A translation with the same name is in the schema.

  * - ``42883``
    - The function does not exist.

Examples
--------

.. code-block:: sql

  CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
  VALUES TRANSLATE('héllo' USING public.up);
  -- msg: CREATE TRANSLATION 1
  -- COL1: HÉLLO

  CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
  CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
  -- msg: CREATE TRANSLATION 1
  -- error 42710: duplicate translation: ":memory:".PUBLIC.UP

See Also
--------

- :doc:`drop-translation`
- :doc:`create-character-set`
