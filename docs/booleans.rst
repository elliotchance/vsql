.. vernacular: checked

Booleans
========

.. contents::

BOOLEAN Type
------------

A ``BOOLEAN`` value is ``TRUE`` or ``FALSE``. If the value can be ``NULL``, it
can also be ``NULL`` or ``UNKNOWN`` (these two names mean the same thing). See
:ref:`null:Three-Valued Logic` for how ``UNKNOWN`` works in a condition.

``BOOL`` is another name for ``BOOLEAN``, which is a vsql extension
(``V701-01``, see :doc:`sql-flagging`).

A ``BOOLEAN`` is stored as a single byte, even if it permits ``UNKNOWN``.

Casting
-------

You can cast a character string to a ``BOOLEAN`` if it is ``TRUE``, ``FALSE``
or ``UNKNOWN`` (in any case). Spaces at the start and end are removed first.
Anything else is an error (``22018``). A ``BOOLEAN`` cast to a character string
is ``'TRUE'`` or ``'FALSE'``. If the string type is too short for it, it is an
error (``22018``):

.. code-block:: sql

  VALUES CAST(' true ' AS BOOLEAN);
  -- COL1: TRUE

  VALUES CAST('yes' AS BOOLEAN);
  -- error 22018: invalid character value for cast

  VALUES CAST(FALSE AS VARCHAR(10));
  -- COL1: FALSE

  VALUES CAST(FALSE AS VARCHAR(4));
  -- error 22018: invalid character value for cast

Logical Operations
------------------

.. list-table::
  :header-rows: 1

  * - AND
    - TRUE
    - FALSE
    - UNKNOWN

  * - **TRUE**
    - TRUE
    - FALSE
    - UNKNOWN

  * - **FALSE**
    - FALSE
    - FALSE
    - FALSE

  * - **UNKNOWN**
    - UNKNOWN
    - FALSE
    - UNKNOWN

.. list-table::
  :header-rows: 1

  * - OR
    - TRUE
    - FALSE
    - UNKNOWN

  * - **TRUE**
    - TRUE
    - TRUE
    - TRUE

  * - **FALSE**
    - TRUE
    - FALSE
    - UNKNOWN

  * - **UNKNOWN**
    - TRUE
    - UNKNOWN
    - UNKNOWN

.. list-table::
  :header-rows: 1

  * - IS
    - TRUE
    - FALSE
    - UNKNOWN

  * - **TRUE**
    - TRUE
    - FALSE
    - FALSE

  * - **FALSE**
    - FALSE
    - TRUE
    - FALSE

  * - **UNKNOWN**
    - FALSE
    - FALSE
    - TRUE
