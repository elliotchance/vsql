.. vernacular: checked

vsql version
============

``version`` shows the current version:

.. code-block:: sh

   vsql version

The options are:

.. list-table::
  :header-rows: 1

  * - Option
    - What it does

  * - ``-verbose`` or ``-v``
    - Shows how vsql was built, as shell variables, sorted by name.

For example, ``vsql version -v`` shows:

.. code-block:: text

   VSQL_BUILD_COMMIT='6b3d76f0a1c2e4d5b6a7f8091a2b3c4d5e6f7081'
   VSQL_BUILD_C_COMPILER='clang'
   VSQL_BUILD_DATE='2026-11-12'
   VSQL_BUILD_VERSION='v1.5.0'
   VSQL_BUILD_V_COMMIT='5634a1f'
   VSQL_BUILD_V_VERSION='0.5.2'

A variable is empty when its item has no value. For example,
``VSQL_BUILD_COMMIT`` is empty for a build that is not a release and not from a
git checkout (see :doc:`functions-build`). A shell can run the output:

.. code-block:: sh

   eval "$(vsql version -v)"
   echo "$VSQL_BUILD_COMMIT"

These functions return the same values:

.. list-table::
  :header-rows: 1

  * - Variable
    - V
    - SQL

  * - ``VSQL_BUILD_COMMIT``
    - ``vsql.build_commit()``
    - ``BUILD_COMMIT()``

  * - ``VSQL_BUILD_C_COMPILER``
    - ``vsql.build_c_compiler()``
    - ``BUILD_C_COMPILER()``

  * - ``VSQL_BUILD_DATE``
    - ``vsql.build_date()``
    - ``BUILD_DATE()``

  * - ``VSQL_BUILD_VERSION``
    - ``vsql.build_version()``
    - ``BUILD_VERSION()``

  * - ``VSQL_BUILD_V_COMMIT``
    - ``vsql.build_v_commit()``
    - ``BUILD_V_COMMIT()``

  * - ``VSQL_BUILD_V_VERSION``
    - ``vsql.build_v_version()``
    - ``BUILD_V_VERSION()``

For the SQL functions, see :doc:`functions-build`.
