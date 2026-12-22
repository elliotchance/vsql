.. vernacular: checked

SET TIME ZONE
=============

``SET TIME ZONE`` sets the time zone of the connection.

.. contents::

Syntax
------

.. code-block:: text

  SET TIME ZONE LOCAL
  SET TIME ZONE <interval>

.. list-table::
  :header-rows: 1

  * - Form
    - Time zone

  * - ``LOCAL``
    - The time zone at the start of the connection, which is the time zone of
      its clock (see :doc:`dates-times`).

  * - ``<interval>``
    - An ``INTERVAL HOUR TO MINUTE``, such as
      ``INTERVAL '+05:30' HOUR TO MINUTE``. It must be from ``-14:00`` to
      ``+14:00``.

vsql uses the time zone of the connection for:

- ``CURRENT_TIME``, ``CURRENT_TIMESTAMP`` and ``AT LOCAL``.
- A value without a time zone that you compare to, or cast to, a value with a
  time zone.

``SET TIME ZONE`` does not start a transaction, and you can use it in a
transaction.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``22009``
    - The interval is not from ``-14:00`` to ``+14:00``, or it is ``NULL``.

  * - ``42804``
    - The value is not an ``INTERVAL HOUR TO MINUTE``.

Examples
--------

.. code-block:: sql

  SET TIME ZONE INTERVAL '-03:30' HOUR TO MINUTE;
  VALUES TIMESTAMP '2022-07-04 12:00:00+00:00' AT LOCAL;
  -- msg: SET TIME ZONE
  -- COL1: 2022-07-04T08:30:00-0330

  SET TIME ZONE LOCAL;
  -- msg: SET TIME ZONE

See Also
--------

- :doc:`dates-times`
- :doc:`functions-date-and-time`
