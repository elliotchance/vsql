File Functions
==============

.. contents::
   :local:
   :depth: 1

File functions read and change files. They are vsql extensions, flagged by
``V416`` (see :doc:`sql-flagging`).

**Common Errors**

The file functions can have these errors (see :doc:`sqlstate`). The errors of
only one function are with that function.

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - When

  * - ``58P01`` undefined file
    - The file or directory does not exist. A path that is not given (see
      below) is the same. A symbolic link that goes out of its directory is
      also the same. For ``WRITE_FILE`` and ``APPEND_FILE``, the directory of
      a new file must exist. For ``MAKE_DIR``, a file cannot be before the
      path, such as ``/data/a.txt`` for ``/data/a.txt/b``.

  * - ``42501`` insufficient privilege
    - You cannot change the file, because it is ``-fs-read-only``, ``/``, or
      a directory before a name. Or, you cannot read the file, because it is
      ``-fs-write-only`` (``READ_FILE``, ``FILE_SIZE`` and ``READ_DIR``).

  * - ``22023`` invalid parameter value
    - The path contains ``..`` or a NUL character. Or, it is a directory, but
      the function needs a file (``READ_FILE``, ``FILE_SIZE``,
      ``WRITE_FILE``, ``APPEND_FILE`` and ``DELETE_FILE``). Or, it is a file,
      but the function needs a directory (``READ_DIR``, ``MAKE_DIR`` and
      ``REMOVE_DIR``).

  * - ``58030`` io error
    - The operating system gave an error. For example, the user of the vsql
      process cannot read or write the file, or the disk is full. The message
      has the cause from the operating system.

``VACUUM INTO`` uses the same file names and permissions as ``WRITE_FILE``.
It can only make a new file (see :doc:`vacuum`).

By default, the file functions cannot use files. When the connection opens,
give each file or directory that they can use. Use these options of the
``vsql`` command (see :doc:`cli`), or ``ConnectionOptions.files`` in V (see
:doc:`v-api`):

.. list-table::
  :header-rows: 1

  * - Option
    - Read
    - Change

  * - ``-fs-read-only``
    - Yes
    - No

  * - ``-fs-write-only``
    - No (a ``42501`` error from ``READ_FILE``, ``FILE_SIZE`` and
      ``READ_DIR``). ``FILE_EXISTS`` and ``DIR_EXISTS`` can find its files.
    - Yes

  * - ``-fs-read-write``
    - Yes
    - Yes

.. code-block:: sh

   vsql cli -fs-read-only my/directory -fs-read-write ../somepath.txt myfile.vsql

Each one has a name. SQL uses the name to find it. By default, the name is the
last part of the path. Thus, the files in the example are:

.. list-table::
  :header-rows: 1

  * - Name
    - Path
    - Can change

  * - ``/directory``
    - ``my/directory``
    - No

  * - ``/somepath.txt``
    - ``../somepath.txt``
    - Yes

To give a different name, put it after a colon:

.. code-block:: sh

   vsql cli -fs-read-only my/directory:/my/dir -fs-read-write ../somepath.txt:secretfile.txt myfile.vsql

Then, the names are ``/my/dir`` and ``/secretfile.txt``. Each name must be
different. A name cannot be in a different name (such as ``/data`` and
``/data/a.csv``). A relative path starts from the current directory when the
connection opens.

Each path in SQL is absolute. It can only be a name, or a path in the name of a
directory:

.. code-block:: sql

   SELECT READ_FILE('/secretfile.txt');   -- the text of ../somepath.txt
   SELECT READ_FILE('secretfile.txt');    -- the same, it's /secretfile.txt
   SELECT READ_FILE('/my/dir/a.txt');     -- the text of my/directory/a.txt
   SELECT READ_FILE('foo.txt');           -- 58P01, it doesn't exist
   SELECT READ_FILE('../somepath.txt');   -- 22023, it can't contain ".."
   SELECT READ_FILE('/my/dir');           -- 22023, it's a directory

A path that is not given is the same as a file that does not exist (``58P01``,
see :doc:`sqlstate`). A path cannot contain ``..``. Thus, it cannot go out of a
directory. A symbolic link in a directory that goes out of it is a file that
does not exist.

``/`` is a directory that has the names. The directories before
a name (such as ``/my`` for ``/my/dir``) are also directories. You cannot change
them. A change to a path of ``-fs-read-only`` is a ``42501`` error
(insufficient privilege).

The file functions do more than return a value. Thus, a ``CHECK`` constraint
or a generated column cannot use them. A change to a file is not part of the
transaction. Thus, ``ROLLBACK`` does not undo it. A ``NULL`` argument gives
``NULL``, and does not change a file. An error from the operating system (such
as a file that vsql cannot read) is a ``58030`` error.

To read or write a ``JSON`` value (see :doc:`json`), use ``JSON`` and
``JSON_SERIALIZE`` (see :doc:`functions-json`) with ``READ_FILE`` and
``WRITE_FILE``:

.. code-block:: sql

   SELECT JSON(READ_FILE('/data/config.json'));
   SELECT WRITE_FILE('/data/config.json', JSON_SERIALIZE(JSON('{"debug": true}')));

APPEND_FILE
^^^^^^^^^^^

.. code-block:: sql

   APPEND_FILE(path CHARACTER VARYING, content CHARACTER VARYING) BIGINT

Adds ``content`` to the end of the file at ``path`` (or makes the file). It
returns the number of octets that it wrote. Like ``WRITE_FILE``, you must be
able to change the path, and the directory of a new file must exist.

``APPEND_FILE`` is a vsql extension flagged by ``V416-03`` (see
:doc:`sql-flagging`).

DELETE_FILE
^^^^^^^^^^^

.. code-block:: sql

   DELETE_FILE(path CHARACTER VARYING) BOOLEAN

Deletes the file at ``path``. The result is ``TRUE`` if it deleted the file,
and ``FALSE`` if the file does not exist. You must be able to change the path.
A directory is a ``22023`` error (see ``REMOVE_DIR``).

``DELETE_FILE`` is a vsql extension flagged by ``V416-06`` (see
:doc:`sql-flagging`).

DIR_EXISTS
^^^^^^^^^^

.. code-block:: sql

   DIR_EXISTS(path CHARACTER VARYING) BOOLEAN

``TRUE`` if ``path`` is a directory (also ``/`` and the directories before a
name). ``FALSE`` if it is a file, does not exist, or is not given.

``DIR_EXISTS`` is a vsql extension flagged by ``V416-10`` (see
:doc:`sql-flagging`).

FILE_EXISTS
^^^^^^^^^^^

.. code-block:: sql

   FILE_EXISTS(path CHARACTER VARYING) BOOLEAN

``TRUE`` if ``path`` is a file. ``FALSE`` if it is a directory (see
``DIR_EXISTS``), does not exist, or is not given.

``FILE_EXISTS`` is a vsql extension flagged by ``V416-04`` (see
:doc:`sql-flagging`).

FILE_SIZE
^^^^^^^^^

.. code-block:: sql

   FILE_SIZE(path CHARACTER VARYING) BIGINT

The number of octets in the file at ``path``. If the file does not exist, it
is a ``58P01`` error. A directory is a ``22023`` error.

``FILE_SIZE`` is a vsql extension flagged by ``V416-05`` (see
:doc:`sql-flagging`).

MAKE_DIR
^^^^^^^^

.. code-block:: sql

   MAKE_DIR(path CHARACTER VARYING) BOOLEAN

Makes a directory at ``path``, and the directories before it that do not
exist. The result is ``TRUE`` if it made the directory, and ``FALSE`` if the
directory exists. You must be able to change the path. A file at ``path`` is a
``22023`` error. A file before it is a ``58P01`` error.

``MAKE_DIR`` is a vsql extension flagged by ``V416-07`` (see
:doc:`sql-flagging`).

READ_DIR
^^^^^^^^

.. code-block:: sql

   READ_DIR(path CHARACTER VARYING) TABLE (NAME CHARACTER VARYING, PATH CHARACTER VARYING, TYPE CHARACTER VARYING, SIZE BIGINT, MODIFIED TIMESTAMP(0) WITH TIME ZONE)

A table with a row for each file and directory in the directory at ``path``
(but not the files and directories in them), sorted by ``NAME``. The table
shows a name that starts with ``.``, but not ``.`` and ``..``:

.. list-table::
  :header-rows: 1

  * - Column
    - Value

  * - ``NAME``
    - The name of the file or directory, such as ``a.csv``.

  * - ``PATH``
    - Its full path, such as ``/data/a.csv``. You can give it to the other
      file functions.

  * - ``TYPE``
    - ``FILE`` or ``DIRECTORY``.

  * - ``SIZE``
    - The number of octets of a file, or ``NULL`` for a directory.

  * - ``MODIFIED``
    - The time of the last change, in the time zone of the session.

``READ_DIR('/')`` shows the names that are given. Their parent directories
(such as ``/my`` for ``/my/dir``), and the names of ``-fs-write-only``, have a
``NULL`` ``SIZE`` and ``MODIFIED``. The table does not show the name of a file
that does not exist. A ``NULL`` ``path`` gives no rows.

``READ_DIR`` is a vsql extension flagged by ``V416-09`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

   SELECT name, size FROM READ_DIR('/data') WHERE type = 'FILE';

   SELECT r.name, READ_FILE(r.path) FROM READ_DIR('/data') AS r WHERE r.name LIKE '%.txt';

READ_FILE
^^^^^^^^^

.. code-block:: sql

   READ_FILE(path CHARACTER VARYING) CHARACTER VARYING
   READ_FILE(path CHARACTER VARYING, offset BIGINT, size BIGINT) CHARACTER VARYING

The text of the file at ``path``, which must be UTF-8 (otherwise, a ``22021``
error). If the file does not exist (or is not given), it is a ``58P01`` error. A
directory is a ``22023`` error.

With only ``path``, it reads all of the file. If the file has more characters
than a ``CHARACTER VARYING`` can have (10485760), it is a ``22001`` error.

With ``offset`` and ``size``, it reads a maximum of ``size`` characters, from
the character at ``offset``. ``size`` must be from 0 to 10485760 (otherwise, a
``22023`` error). The first character is 0. A negative ``offset`` is from the
end (-1 is the last character). The ``offset`` must be in the file, or at its
end (which reads nothing). Otherwise, it is a ``22011`` error.

``READ_FILE`` is a vsql extension flagged by ``V416-01`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

   -- The file has "hello world".
   VALUES READ_FILE('/data/a.txt', 0, 5);
   -- COL1: hello

   VALUES READ_FILE('/data/a.txt', -5, 100);
   -- COL1: world

REMOVE_DIR
^^^^^^^^^^

.. code-block:: sql

   REMOVE_DIR(path CHARACTER VARYING) BOOLEAN

Removes the directory at ``path``, which must be empty. The result is ``TRUE``
if it removed the directory, and ``FALSE`` if the directory does not exist. You
must be able to change the path. A file (see ``DELETE_FILE``), or a directory
that is not empty, is a ``22023`` error.

``REMOVE_DIR`` is a vsql extension flagged by ``V416-08`` (see
:doc:`sql-flagging`).

WRITE_FILE
^^^^^^^^^^

.. code-block:: sql

   WRITE_FILE(path CHARACTER VARYING, content CHARACTER VARYING) BIGINT

Writes ``content`` to the file at ``path`` as UTF-8. It returns the number of
octets that it wrote. If the file exists, it replaces the file. Otherwise, it
makes the file. You must be able to change the path (otherwise, a ``42501``
error). The directory of a new file must exist (otherwise, a ``58P01`` error).

``WRITE_FILE`` is a vsql extension flagged by ``V416-02`` (see
:doc:`sql-flagging`).

