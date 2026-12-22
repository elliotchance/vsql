.. vernacular: checked

Limitations
===========

.. contents::

These limits come from the design of vsql and the :doc:`file-format`. Some of
them (such as the maximum file size) are theoretical, and we did not test
them.

File
----

.. list-table::
  :header-rows: 1

  * - Description
    - Limit

  * - The default page size (for a new file)
    - 16384 bytes (16 KiB)

  * - The maximum page size (for a new file)
    - 65535 bytes (64 KB)

  * - The maximum number of pages in a file
    - 2147483647 (~2.1 billion)

  * - The maximum file size (with the default page size)
    - 32 TB

  * - The maximum file size (with the maximum page size)
    - 128 TB

  * - The maximum size of a row
    - 2147418089 bytes (~2 GB), with 4 bytes for each ``CHARACTER`` or
      ``CHARACTER VARYING`` value (otherwise a ``54000`` error)

  * - The maximum length of a schema or sequence name in the file
    - Its key must fit in a page. This is important only for a small page
      size (otherwise a ``54000`` error)

  * - The maximum size of the values of the columns of an index (see
      :doc:`create-index`), for each row
    - Approximately half a page (2000 bytes for the default page size), the
      same as a ``PRIMARY KEY`` (otherwise a ``54000`` error)

Database
--------

.. list-table::
  :header-rows: 1

  * - Description
    - Limit

  * - The maximum number of transactions over the life of a file
    - 18446744073709551615 (~18 quintillion)

  * - The maximum number of transactions that are active at the same time
      (across all connections and processes)
    - 256

  * - The number of uncommitted versions of a row
    - 1 (if a different transaction changes the same row, it gets a
      ``40001`` serialization failure)

  * - The maximum length of a name (such as a table or column)
    - 128 characters

  * - The maximum number of columns in a table
    - 1600 (otherwise a ``54000`` error)

Types
-----

A declared type that is larger than its limit, such as ``VARCHAR(10485761)`` in
``CREATE TABLE`` or ``CAST``, is a ``42601`` error. A value that does not fit
in its type is a ``22001`` (for text) or ``22003`` (for numbers) error. But a
``CAST`` of a string that is too long cuts the string, with a ``01004``
warning.

For all of the types, with their parameters and defaults, see
:doc:`data-types`.

.. list-table::
  :header-rows: 1

  * - Description
    - Limit

  * - The maximum length of a ``CHARACTER(n)`` or ``CHARACTER VARYING(n)``
      (see :doc:`text`)
    - 10485760 characters

  * - The maximum precision of a ``NUMERIC(p)`` or ``DECIMAL(p)``, which is also
      the precision of a ``NUMERIC`` or ``DECIMAL`` without one (see
      :doc:`numbers`)
    - 1000 digits

  * - The maximum scale of a ``NUMERIC`` or ``DECIMAL``, also the result of
      an expression such as a multiplication (see :doc:`numbers`)
    - 1000

  * - The maximum number of digits in a numeric literal (without the zeros at
      the start)
    - 1000

  * - The maximum precision of a ``FLOAT(p)``
    - 53

  * - The range of a ``SMALLINT``
    - -32768 to 32767

  * - The range of an ``INTEGER``
    - -2147483648 to 2147483647

  * - The range of a ``BIGINT``
    - -9223372036854775808 to 9223372036854775807

  * - The range of a ``REAL``
    - -3.4e+38 to 3.4e+38

  * - The range of a ``DOUBLE PRECISION``
    - -1.7e+308 to 1.7e+308

  * - The range of a ``DATE`` or ``TIMESTAMP`` (see :doc:`dates-times`)
    - ``0001-01-01`` to ``9999-12-31``

  * - The maximum fractional seconds precision of a ``TIME`` or ``TIMESTAMP``
    - 6 (microseconds)

  * - The range of a time zone
    - ``-14:00`` to ``+14:00``
