.. vernacular: checked

SHOW COSTS
==========

.. code-block:: text

  SHOW COSTS

``SHOW COSTS`` gives the weights of the costs of the current catalog.
``SET COSTS`` changes these weights (see :doc:`set-costs`). ``SHOW COSTS`` is a
query of ``VSQL.COSTS``:

.. code-block:: sql

   SELECT name, weight, source
   FROM vsql.costs
   ORDER BY name

It cannot have ``IN`` or ``LIKE``. Its flag is ``V019-01``.

.. code-block:: sql

   SET COSTS PAGE_READ TO 25;
   SHOW COSTS;
   -- NAME: EVALUATION WEIGHT: 0.302053e0 SOURCE: DEFAULT
   -- NAME: HASH_PROBE WEIGHT: 1.511243e0 SOURCE: DEFAULT
   -- NAME: LOOP WEIGHT: 0e0 SOURCE: DEFAULT
   -- NAME: PAGE_READ WEIGHT: 25e0 SOURCE: SET
   -- NAME: ROW WEIGHT: 0.200352e0 SOURCE: DEFAULT
   -- NAME: ROW_READ WEIGHT: 1e0 SOURCE: DEFAULT
   -- NAME: SORT_COMPARISON WEIGHT: 0.180698e0 SOURCE: DEFAULT
