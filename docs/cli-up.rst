.. vernacular: checked

vsql up
=======

``up`` replaces the ``vsql`` binary that runs with the binary from the
`latest release <https://github.com/elliotchance/vsql/releases/latest>`_. The
new binary is for the same OS and architecture. Use it to keep vsql up to date:

.. code-block:: text

   $ vsql up
   Downloading vsql-v1.6.78-macos-arm64.zip
   Replaced /Users/me/.local/bin/vsql with vsql v1.6.78

The latest release is the newest release that has a zip for the OS and
architecture. A release gets its zips some time after it is published. If
``vsql`` is already the latest release, ``up`` changes nothing.

``up`` has these requirements:

- It needs ``curl``. macOS, Windows 10 and most Linux distributions include
  ``curl``.
- It must be able to write to the directory of the binary. For a binary in
  ``/usr/local/bin``, use ``sudo``.

``up`` replaces only the ``vsql`` binary. It does not replace the library in
the zip (see :doc:`language-c`).

On Windows, ``up`` cannot replace the binary while it runs. Thus, it renames
the old binary to ``vsql.exe.old``, and the next ``vsql up`` deletes it.

The options are:

.. list-table::
  :header-rows: 1

  * - Option
    - What it does

  * - ``-force`` or ``-f``
    - Replaces the binary, also if it is already the latest release. Also
      replaces a binary that is not from a release, which is otherwise an
      error. Such a binary has no version (it is compiled from source), or a
      version such as ``v1.8.5-12-g1a2b3c4``.
