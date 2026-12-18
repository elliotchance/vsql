CREATE TRANSLATION
==================

.. contents::

Syntax
------

.. code-block:: text

  CREATE TRANSLATION <translation_name>
    FOR <source_character_set_name> TO <target_character_set_name>
    FROM <translation_source>

  <translation_source> ::=
      <existing_translation_name>
    | FUNCTION <function_name> [ ( <data_type> [ , ... ] ) ]
    | ROUTINE <function_name> [ ( <data_type> [ , ... ] ) ]
    | SPECIFIC FUNCTION <specific_name>
    | SPECIFIC ROUTINE <specific_name>

A translation (also called a transliteration) changes a string of one character
set into a string of another character set. It's used with ``TRANSLATE(x USING
name)`` (see :doc:`functions-string`), and it's listed in the ``TRANSLATIONS``
view (see :doc:`information-schema`).

The new translation is in the current schema if its name doesn't have a schema.
The source and target character sets (see :doc:`create-character-set`), and an
existing translation, are in the ``INFORMATION_SCHEMA`` if they don't have a
schema.

The translation can be a copy of an existing translation. Every character set
has the same characters and encoding, so the character sets of the existing
translation don't need to be the same. These translations are in the
``INFORMATION_SCHEMA``:

- ``UPPERCASE`` and ``LOWERCASE``, which are the same as ``UPPER`` and
  ``LOWER``.
- ``NFC``, which is the same as ``NORMALIZE(x, NFC)``. It composes characters,
  such as ``e`` and a combining acute accent into ``é``.

Or the translation can use a function that the connection registered with
``create_function`` (see :doc:`language-v`), which is in the
``VSQL`` schema. Without argument types, there must be only one function with
the name. ``SPECIFIC`` names the function by its specific name, which is listed
in ``INFORMATION_SCHEMA.ROUTINES``. ``ROUTINE`` is the same as ``FUNCTION``.
The function must have one character string parameter of the source character
set, and return a character string of the target character set.

Only the name and argument types of the function are in the file, so each
connection that uses the translation must register the function. A translation
with a function can't be used in a ``CHECK`` constraint, because the function
isn't deterministic.

A ``CREATE TRANSLATION`` can also be an element of a ``CREATE SCHEMA`` (see
:doc:`create-schema`).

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
