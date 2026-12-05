File Functions
==============

.. contents::
   :local:
   :depth: 1

File functions read and change files. They're vsql extensions, flagged by
``V416`` (see :doc:`sql-flagging`).

**Common Errors**

The file functions can have these errors (see :doc:`sqlstate`). Errors that only
one function has are with that function.

.. list-table::
   :header-rows: 1

   * - SQLSTATE
     - When

   * - ``58P01`` undefined file
     - The file or directory doesn't exist. A path that isn't given (see below)
       is the same, and so is a symbolic link that leaves its directory. For
       ``WRITE_FILE`` and ``APPEND_FILE``, the directory of a new file must
       exist. For ``MAKE_DIR``, a file can't be before the path, such as
       ``/data/a.txt`` for ``/data/a.txt/b``.

   * - ``42501`` insufficient privilege
     - The file can't be changed, because it's ``-fs-read-only``, ``/``, or a
       directory before a name. Or the file can't be read, because it's
       ``-fs-write-only`` (``READ_FILE``, ``FILE_SIZE`` and ``READ_DIR``).

   * - ``22023`` invalid parameter value
     - The path contains ``..`` or a NUL character. Or it's a directory, but the
       function needs a file (``READ_FILE``, ``FILE_SIZE``, ``WRITE_FILE``,
       ``APPEND_FILE`` and ``DELETE_FILE``). Or it's a file, but the function
       needs a directory (``READ_DIR``, ``MAKE_DIR`` and ``REMOVE_DIR``).

   * - ``58030`` io error
     - The operating system returned an error, such as a file that the user
       of the vsql process can't read or write, or a disk that is full. The
       message has the reason from the operating system.

The file functions can't use any file by default. Each file or directory that
they can use must be given when the connection opens, with one of these options
of the ``vsql`` command (see :doc:`cli`), or ``ConnectionOptions.files`` in V
(see :doc:`v-api`):

- ``-fs-read-only``: It can be read, but not changed.
- ``-fs-write-only``: It can be changed, but not read. ``FILE_EXISTS`` and
  ``DIR_EXISTS`` can still find the files in it, but ``READ_FILE``,
  ``READ_JSON_FILE``, ``FILE_SIZE`` and ``READ_DIR`` are a ``42501`` error.
- ``-fs-read-write``: It can be read and changed.

.. code-block:: sh

   vsql cli -fs-read-only my/directory -fs-read-write ../somepath.txt myfile.vsql

Each one has a name, which is how SQL finds it. The name is the last part of
the path by default, so the files above are:

.. list-table::
   :header-rows: 1

   * - Name
     - Path
     - Can be changed

   * - ``/directory``
     - ``my/directory``
     - No

   * - ``/somepath.txt``
     - ``../somepath.txt``
     - Yes

A different name can be given after a colon:

.. code-block:: sh

   vsql cli -fs-read-only my/directory:/my/dir -fs-read-write ../somepath.txt:secretfile.txt myfile.vsql

Then the names are ``/my/dir`` and ``/secretfile.txt``. Each name must be
different, and a name can't be inside another (such as ``/data`` and
``/data/a.csv``). A relative path is from the current directory when the
connection opens.

Every path in SQL is absolute, and can only be a name, or a path inside the
name of a directory:

.. code-block:: sql

   SELECT READ_FILE('/secretfile.txt');   -- the text of ../somepath.txt
   SELECT READ_FILE('secretfile.txt');    -- the same, it's /secretfile.txt
   SELECT READ_FILE('/my/dir/a.txt');     -- the text of my/directory/a.txt
   SELECT READ_FILE('foo.txt');           -- 58P01, it doesn't exist
   SELECT READ_FILE('../somepath.txt');   -- 22023, it can't contain ".."
   SELECT READ_FILE('/my/dir');           -- 22023, it's a directory

A path that isn't given is the same as a file that doesn't exist (``58P01``,
see :doc:`sqlstate`). A path can't contain ``..``, so it can't leave a
directory, and a symbolic link in a directory that leaves it is a file that
doesn't exist. ``/`` is a directory that has the names, and so are the
directories before a name (such as ``/my`` for ``/my/dir``). They can't be
changed. A change to a path of ``-fs-read-only`` is a ``42501`` error
(insufficient privilege).

The file functions do more than return a value, so they can't be in a
``CHECK`` constraint or a generated column. A change to a file isn't part of
the transaction, so ``ROLLBACK`` doesn't undo it. A ``NULL`` argument is
``NULL``, and doesn't change anything. An error from the operating system (such
as a file that can't be read) is a ``58030`` error.

APPEND_FILE
^^^^^^^^^^^

.. code-block:: sql

   APPEND_FILE(path CHARACTER VARYING, content CHARACTER VARYING) BIGINT

Adds ``content`` to the end of the file at ``path`` (or creates the file), and
returns the number of octets that it wrote. Like ``WRITE_FILE``, the path must
be writable, and the directory of a new file must exist.

``APPEND_FILE`` is a vsql extension flagged by ``V416-03`` (see
:doc:`sql-flagging`).

DELETE_FILE
^^^^^^^^^^^

.. code-block:: sql

   DELETE_FILE(path CHARACTER VARYING) BOOLEAN

Deletes the file at ``path``. The result is ``TRUE`` if the file was deleted,
and ``FALSE`` if it doesn't exist. The path must be writable. It's a ``22023``
error for a directory (see ``REMOVE_DIR``).

``DELETE_FILE`` is a vsql extension flagged by ``V416-06`` (see
:doc:`sql-flagging`).

DIR_EXISTS
^^^^^^^^^^

.. code-block:: sql

   DIR_EXISTS(path CHARACTER VARYING) BOOLEAN

``TRUE`` if ``path`` is a directory (also ``/`` and the directories before a
name), and ``FALSE`` if it's a file, doesn't exist or isn't given.

``DIR_EXISTS`` is a vsql extension flagged by ``V416-10`` (see
:doc:`sql-flagging`).

FILE_EXISTS
^^^^^^^^^^^

.. code-block:: sql

   FILE_EXISTS(path CHARACTER VARYING) BOOLEAN

``TRUE`` if ``path`` is a file, and ``FALSE`` if it's a directory (see
``DIR_EXISTS``), doesn't exist or isn't given.

``FILE_EXISTS`` is a vsql extension flagged by ``V416-04`` (see
:doc:`sql-flagging`).

FILE_SIZE
^^^^^^^^^

.. code-block:: sql

   FILE_SIZE(path CHARACTER VARYING) BIGINT

The number of octets in the file at ``path``. It's a ``58P01`` error if the
file doesn't exist, and a ``22023`` error for a directory.

``FILE_SIZE`` is a vsql extension flagged by ``V416-05`` (see
:doc:`sql-flagging`).

MAKE_DIR
^^^^^^^^

.. code-block:: sql

   MAKE_DIR(path CHARACTER VARYING) BOOLEAN

Creates a directory at ``path``, and the directories before it that don't
exist. The result is ``TRUE`` if the directory was created, and ``FALSE`` if it
already exists. The path must be writable. It's a ``22023`` error if there's a
file at ``path``, and a ``58P01`` error if there's a file before it.

``MAKE_DIR`` is a vsql extension flagged by ``V416-07`` (see
:doc:`sql-flagging`).

READ_DIR
^^^^^^^^

.. code-block:: sql

   READ_DIR(path CHARACTER VARYING) TABLE (NAME CHARACTER VARYING, PATH CHARACTER VARYING, TYPE CHARACTER VARYING, SIZE BIGINT, MODIFIED TIMESTAMP(0) WITH TIME ZONE)

A table with a row for each file and directory in the directory at ``path``
(but not the ones inside them), ordered by ``NAME``. A name that starts with
``.`` is listed, but ``.`` and ``..`` are not:

- ``NAME`` is the name of the file or directory, such as ``a.csv``.
- ``PATH`` is its full path, such as ``/data/a.csv``. It can be given to the
  other file functions.
- ``TYPE`` is ``FILE`` or ``DIRECTORY``.
- ``SIZE`` is the number of octets of a file, or ``NULL`` for a directory.
- ``MODIFIED`` is when it was last changed, in the time zone of the session.

``READ_DIR('/')`` lists the names that are given. Their parent directories
(such as ``/my`` for ``/my/dir``), and the names of ``-fs-write-only``, have a
``NULL`` ``SIZE`` and ``MODIFIED``. A name of a file that doesn't exist yet
isn't listed. A ``NULL`` ``path`` has no rows.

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

The text of the file at ``path``, which must be UTF-8 (otherwise it's a
``22021`` error). It's a ``58P01`` error if the file doesn't exist (or isn't
given), and a ``22023`` error for a directory.

With only ``path``, it reads the whole file. It's a ``22001`` error if the file
has more characters than a ``CHARACTER VARYING`` can have (10485760).

With ``offset`` and ``size``, it reads up to ``size`` characters (from 0 to
10485760, otherwise it's a ``22023`` error), from the character at ``offset``.
The first character is 0, and a negative ``offset`` is from the end (-1 is the
last character). The ``offset`` must be in the file, or at its end (which reads
nothing), otherwise it's a ``22011`` error.

``READ_FILE`` is a vsql extension flagged by ``V416-01`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

   -- The file has "hello world".
   VALUES READ_FILE('/data/a.txt', 0, 5);
   -- COL1: hello

   VALUES READ_FILE('/data/a.txt', -5, 100);
   -- COL1: world

READ_JSON_FILE
^^^^^^^^^^^^^^

.. code-block:: sql

   READ_JSON_FILE(path CHARACTER VARYING) JSON

The JSON value of the JSON text in the file at ``path``. It's the same as
``JSON(READ_FILE(path))``, so it has the same errors as ``READ_FILE``, such as
``22001`` if the file has more characters than a ``CHARACTER VARYING`` can have
(10485760). It's a ``22032`` error if the text isn't JSON.

``READ_JSON_FILE`` is a vsql extension flagged by ``V416-11`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

   -- The file has {"name": "vsql", "tags": ["sql", "v"]}.
   VALUES JSON_VALUE(READ_JSON_FILE('/data/a.json'), 'lax $.tags[1]');
   -- COL1: v

REMOVE_DIR
^^^^^^^^^^

.. code-block:: sql

   REMOVE_DIR(path CHARACTER VARYING) BOOLEAN

Removes the directory at ``path``, which must be empty. The result is ``TRUE``
if the directory was removed, and ``FALSE`` if it doesn't exist. The path must
be writable. It's a ``22023`` error for a file (see ``DELETE_FILE``) or a
directory that isn't empty.

``REMOVE_DIR`` is a vsql extension flagged by ``V416-08`` (see
:doc:`sql-flagging`).

WRITE_FILE
^^^^^^^^^^

.. code-block:: sql

   WRITE_FILE(path CHARACTER VARYING, content CHARACTER VARYING) BIGINT

Writes ``content`` to the file at ``path`` as UTF-8, and returns the number of
octets that it wrote. It replaces the file if it exists, otherwise it creates
it. The path must be writable (``42501`` otherwise), and the directory of a new
file must exist (``58P01`` otherwise).

``WRITE_FILE`` is a vsql extension flagged by ``V416-02`` (see
:doc:`sql-flagging`).

WRITE_JSON_FILE
^^^^^^^^^^^^^^^

.. code-block:: sql

   WRITE_JSON_FILE(path CHARACTER VARYING, content JSON) BIGINT

Writes the JSON text of ``content`` to the file at ``path``, and returns the
number of octets that it wrote. It's the same as ``WRITE_FILE``, but the
content is a JSON value.

``WRITE_JSON_FILE`` is a vsql extension flagged by ``V416-12`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

   VALUES WRITE_JSON_FILE('/data/a.json', JSON_OBJECT('a' VALUE 1 RETURNING JSON));
   -- COL1: 7
