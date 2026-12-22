.. vernacular: checked

FETCH
=====

``FETCH`` moves a cursor that :doc:`open` opened to another row, and gives that
row (see :doc:`cursors`).

.. contents::

Syntax
------

.. code-block:: text

  FETCH [ [ <orientation> ] FROM ] <cursor_name>

  <orientation> ::=
      NEXT
    | PRIOR
    | FIRST
    | LAST
    | ABSOLUTE <number>
    | RELATIVE <number>

The SQL standard lets you use ``FETCH`` only in an SQL-client module (see
:doc:`sql-client-modules`). There, it puts the values of the row into variables
(with ``INTO``). To run it directly is a vsql extension. Then, ``FETCH`` gives
the row, and does not put its values into variables. The flag for this is
``V110-01`` (see :doc:`sql-flagging`).

Each ``FETCH`` moves to the next row and gives it. After the last row, ``FETCH``
gives no rows, with the completion condition ``02000`` (no data).

If the cursor is not open, the result is a ``24000`` error.

``FETCH`` gives the row as it was when the cursor opened (see :doc:`open`). A
``WITH HOLD`` cursor must fetch a row in the current transaction before a
positioned :doc:`delete` or :doc:`update` can change that row (otherwise, the
result is a ``24000`` error).

Scrollable Cursors
------------------

A ``SCROLL`` cursor (see :doc:`declare-cursor`) can also fetch in other
directions. A cursor that is not ``SCROLL`` (also ``NO SCROLL``) can only
``FETCH NEXT``. All other directions cause a ``42601`` error.

.. list-table::
  :header-rows: 1

  * - Orientation
    - Row

  * - ``NEXT`` (the default)
    - The row after the cursor.

  * - ``PRIOR``
    - The row before the cursor.

  * - ``FIRST``
    - The first row.

  * - ``LAST``
    - The last row.

  * - ``ABSOLUTE n``
    - Row number ``n`` (the first row is 1). A negative ``n`` counts from the
      end. Thus, ``ABSOLUTE -1`` is the last row.

  * - ``RELATIVE n``
    - The row ``n`` rows after the cursor, or before the cursor if ``n`` is
      negative. ``RELATIVE 0`` is the current row, and does not move the
      cursor.

``n`` must be an integer literal (an exact numeric with a scale of 0).
Otherwise, the result is a ``42601`` error.

If there is no such row, the ``FETCH`` gives no rows (``02000``). The cursor is
then after the last row if it moved forward (``NEXT``, ``LAST``, or past the
end with ``ABSOLUTE`` or ``RELATIVE``). Otherwise, it is before the first row.
Thus, for example, a ``PRIOR`` after the cursor went past the end fetches the
last row.

The rows of a ``SCROLL`` cursor do not change while it is open:

- You can fetch a row again after a positioned ``DELETE`` deleted it, but you
  cannot change it (``24000``).
- After a positioned ``UPDATE`` changed a row, a ``FETCH`` gives its old
  values.

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50), price NUMERIC(10, 2));
  INSERT INTO products (name, price) VALUES ('Coffee', 4.50), ('Bagel', 2.25);

  START TRANSACTION;
  DECLARE c CURSOR FOR SELECT * FROM products;
  OPEN c;
  FETCH c;
  FETCH NEXT FROM c;
  FETCH c;
  CLOSE c;
  COMMIT;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: START TRANSACTION
  -- msg: DECLARE CURSOR
  -- msg: OPEN
  -- NAME: Coffee PRICE: 4.50
  -- NAME: Bagel PRICE: 2.25
  -- warning 02000: no data
  -- msg: CLOSE
  -- msg: COMMIT

A ``SCROLL`` cursor:

.. code-block:: sql

  CREATE TABLE t (x INT);
  INSERT INTO t (x) VALUES (1), (2), (3), (4);

  START TRANSACTION;
  DECLARE c SCROLL CURSOR FOR SELECT x FROM t ORDER BY x;
  OPEN c;
  FETCH LAST FROM c;
  FETCH PRIOR FROM c;
  FETCH ABSOLUTE 1 FROM c;
  FETCH RELATIVE 2 FROM c;
  FETCH ABSOLUTE -2 FROM c;
  FETCH ABSOLUTE 5 FROM c;
  FETCH PRIOR FROM c;
  COMMIT;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 4
  -- msg: START TRANSACTION
  -- msg: DECLARE CURSOR
  -- msg: OPEN
  -- X: 4
  -- X: 3
  -- X: 1
  -- X: 3
  -- X: 3
  -- warning 02000: no data
  -- X: 4
  -- msg: COMMIT

See Also
--------

- :doc:`cursors`
- :doc:`declare-cursor`
- :doc:`open`
- :doc:`close`
