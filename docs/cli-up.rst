vsql up
=======

``up`` replaces the ``vsql`` binary that's running with the one from the
`latest release <https://github.com/elliotchance/vsql/releases/latest>`_ for the
same OS and architecture, so that it can be kept up to date:

.. code-block:: text

   $ vsql up
   Downloading vsql-v1.6.78-macos-arm64.zip
   Replaced /Users/me/.local/bin/vsql with vsql v1.6.78

The latest release is the newest one that has a zip for the OS and architecture
(a release's zips are added a while after it's published). It does nothing if
it's already the latest release. It needs ``curl``, which
macOS, Windows 10 and most Linux distributions include, and it must be able to
write to the directory of the binary (use ``sudo`` for one that's installed in
``/usr/local/bin``). Only the ``vsql`` binary is replaced, not the library in
the zip (see :doc:`language-c`).

On Windows the binary can't be replaced while it's running, so the old one is
renamed to ``vsql.exe.old``, which the next ``vsql up`` deletes.

Options are:

- ``-force`` or ``-f``: Replace it even if it's already the latest release, or
  if it wasn't built for a release (such as one compiled from source, which has
  no version or one like ``v1.8.5-12-g1a2b3c4``), which is otherwise an error.
