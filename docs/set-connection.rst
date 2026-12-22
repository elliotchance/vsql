.. vernacular: checked

SET CONNECTION
==============

``SET CONNECTION`` makes a connection from :doc:`connect` the current
connection.

.. contents::

Syntax
------

.. code-block:: text

  SET CONNECTION <name>
  SET CONNECTION DEFAULT

``<name>`` is a string literal, such as ``'archive'``. ``DEFAULT`` is the file
that ``vsql cli`` opened when it started.

A transaction can be across more than one connection (see :doc:`connect`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``08003``
    - The connection does not exist.

Examples
--------

.. code-block:: text

   vsql> CONNECT TO 'archive.vsql' AS 'archive';
   vsql> SET CONNECTION DEFAULT;
   vsql> SET CONNECTION 'archive';

See Also
--------

- :doc:`connect`
- :doc:`disconnect`
