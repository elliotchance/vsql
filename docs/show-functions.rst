SHOW FUNCTIONS
==============

.. code-block:: text

  SHOW FUNCTIONS [ LIKE <pattern> ]

``SHOW FUNCTIONS`` returns a ``PROTOTYPE`` for each function, also the ones
that are built in, such as ``GCD(A INTEGER, B INTEGER) RETURNS INTEGER``. Each
overload of a function is a different row. A function that's part of the
grammar (such as ``SUBSTRING``) is only its name. It's a query of
``VSQL.FUNCTIONS`` and ``VSQL.FUNCTION_PARAMETERS`` (see :doc:`vsql-schema`).

Some functions are part of the grammar but also have parameters. Their
prototype is written as you call them, with the optional parts in brackets:
``POSITION`` has ``IN`` between its parameters, ``POSITION`` (of character
strings), ``CHAR_LENGTH`` and ``CHARACTER_LENGTH`` can have ``USING``, and
``COUNT(*)`` is its own row.

``LIKE`` only returns the functions whose name matches the pattern (see
:doc:`show-tables`), not the rest of the prototype. ``SHOW FUNCTIONS`` can't
have ``IN``, because a function isn't in a schema.

``SHOW FUNCTIONS`` is a vsql extension, not standard SQL. It's a query, so it
can be prepared, and :doc:`explain` shows the plan of its query. Its rows are
sorted. The features of its query aren't flagged, because the statement doesn't
have the query in it.

It's flagged as ``V007-01``, and ``LIKE`` as ``V007-02``.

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
