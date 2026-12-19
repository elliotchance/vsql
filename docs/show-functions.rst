.. vernacular: checked

SHOW FUNCTIONS
==============

.. code-block:: text

  SHOW FUNCTIONS [ LIKE <pattern> ]

``SHOW FUNCTIONS`` gives a ``PROTOTYPE`` for each function, also the functions
that are built in, such as ``GCD(A INTEGER, B INTEGER) RETURNS INTEGER``. Each
overload of a function is a different row. A function that is part of the
grammar (such as ``SUBSTRING``) is only its name. It is a query of
``VSQL.FUNCTIONS`` and ``VSQL.FUNCTION_PARAMETERS`` (see :doc:`vsql-schema`).

Some functions are part of the grammar, but also have parameters. Their
prototype is the same as their call, with the optional parts in brackets:

- ``POSITION`` has ``IN`` between its parameters.
- ``POSITION`` (of character strings), ``CHAR_LENGTH`` and ``CHARACTER_LENGTH``
  can have ``USING``.
- ``COUNT(*)`` is its own row.

``LIKE`` gives only the functions with a name that matches the pattern (see
:doc:`show-tables`). It does not examine the rest of the prototype.
``SHOW FUNCTIONS`` cannot have ``IN``, because a function is not in a schema.

``SHOW FUNCTIONS`` is a vsql extension, not standard SQL. For the other rules,
see :doc:`show-tables`.

Its flag is ``V007-01``, and the flag of ``LIKE`` is ``V007-02``.

.. code-block:: sql

   SHOW FUNCTIONS LIKE 'gcd';
   -- PROTOTYPE: GCD(A BIGINT, B BIGINT) RETURNS BIGINT
   -- PROTOTYPE: GCD(A BIGINT, B INTEGER) RETURNS BIGINT
   -- ...

   SHOW FUNCTIONS LIKE 'substring';
   -- PROTOTYPE: SUBSTRING

   SHOW FUNCTIONS LIKE 'position';
   -- PROTOTYPE: POSITION(BINARY LARGE OBJECT IN BINARY LARGE OBJECT) RETURNS INTEGER
   -- ...
   -- PROTOTYPE: POSITION(CHARACTER VARYING IN CHARACTER VARYING [ USING { CHARACTERS | OCTETS } ]) RETURNS INTEGER
