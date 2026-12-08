Unit Functions
==============

.. contents::
   :local:
   :depth: 1

Unit functions convert a value from one unit of measure to another. They're
vsql extensions, flagged by ``V418`` (see :doc:`sql-flagging`).

The names of the units are the unit identifiers of `Unicode CLDR
<https://cldr.unicode.org/>`_, which ICU and JavaScript's ``Intl.NumberFormat``
also use. The factors and offsets are from the ``<convertUnits>`` section of
`units.xml
<https://github.com/unicode-org/cldr/blob/release-49/common/supplemental/units.xml>`_
of CLDR ``release-49``. Each unit is one of these, or one of these with a
prefix, a power, or ``per``:

- **Acceleration** (``meter-per-square-second``): ``g-force``.
- **Amount of substance** (``item``): ``item``, ``mole``.
- **Angle** (``revolution``): ``arc-second``, ``arc-minute``, ``degree``,
  ``radian``, ``revolution``.
- **Area** (``square-meter``): ``dunam``, ``acre``, ``hectare``, ``bu-jp``,
  ``se-jp``, ``cho``.
- **Catalytic activity** (``item-per-second``): ``katal``.
- **Concentration** (``item-per-kilogram``): ``ofglucose``.
- **Digital information** (``bit``): ``bit``, ``byte``.
- **Duration** (``second``): ``second``, ``minute``, ``hour``, ``day``,
  ``day-person``, ``week``, ``week-person``, ``fortnight``.
- **Duration in years** (``year``): ``month``, ``month-person``, ``quarter``,
  ``year``, ``year-person``, ``decade``, ``century``.
- **Electric capacitance**
  (``pow4-second-square-ampere-per-kilogram-square-meter``): ``farad``.
- **Electric charge** (``second-ampere``): ``coulomb``.
- **Electric conductance**
  (``cubic-second-square-ampere-per-kilogram-square-meter``): ``siemens``.
- **Electric current** (``ampere``): ``ampere``.
- **Electric inductance**
  (``kilogram-square-meter-per-square-second-square-ampere``): ``henry``.
- **Electric resistance**
  (``kilogram-square-meter-per-cubic-second-square-ampere``): ``ohm``.
- **Energy** (``kilogram-square-meter-per-square-second``): ``electronvolt``,
  ``joule``, ``calorie``, ``calorie-it``, ``british-thermal-unit``,
  ``british-thermal-unit-it``, ``foodcalorie``, ``therm-us``.
- **Force** (``kilogram-meter-per-square-second``): ``dyne``, ``poundal``,
  ``newton``, ``pound-force``, ``kilogram-force``.
- **Frequency** (``revolution-per-second``): ``hertz``.
- **Graphics** (``pixel``): ``dot``, ``pixel``.
- **Illuminance** (``candela-per-square-meter``): ``lux``.
- **Ionizing radiation** (``square-meter-per-square-second``): ``gray``,
  ``sievert``.
- **Length** (``meter``): ``point``, ``inch``, ``foot``, ``yard``, ``meter``,
  ``fathom``, ``rod``, ``chain``, ``furlong``, ``mile``, ``nautical-mile``,
  ``mile-scandinavian``, ``earth-radius``, ``solar-radius``,
  ``astronomical-unit``, ``light-year``, ``parsec``, ``rin``, ``sun``,
  ``shaku-length``, ``shaku-cloth``, ``ken``, ``jo-jp``, ``ri-jp``.
- **Luminous flux** (``candela-square-meter-per-square-meter``): ``lumen``.
- **Luminous intensity** (``candela``): ``candela``.
- **Magnetic flux** (``kilogram-square-meter-per-square-second-ampere``):
  ``weber``.
- **Magnetic induction** (``kilogram-per-square-second-ampere``): ``tesla``.
- **Mass** (``kilogram``): ``dalton``, ``grain``, ``carat``, ``gram``,
  ``ounce``, ``ounce-troy``, ``pound``, ``kilogram``, ``stone``, ``slug``,
  ``ton``, ``tonne``, ``earth-mass``, ``solar-mass``, ``fun``.
- **Nights** (``night``): ``night``.
- **Portion** (``part``): ``permyriad``, ``permille``, ``percent``, ``karat``,
  ``part``.
- **Power** (``kilogram-square-meter-per-cubic-second``): ``watt``,
  ``horsepower``, ``solar-luminosity``.
- **Pressure** (``kilogram-per-meter-square-second``): ``pascal``, ``bar``,
  ``atmosphere``, ``gasoline-energy-density``.
- **Pressure per length** (``kilogram-per-square-meter-square-second``):
  ``ofhg``.
- **Radioactivity** (``per-second``): ``becquerel``.
- **Solid angle** (``square-revolution``): ``steradian``.
- **Speed** (``meter-per-second``): ``knot``, ``light-speed``.
- **Temperature** (``kelvin``): ``rankine``, ``fahrenheit``, ``kelvin``,
  ``celsius``.
- **Typographic width** (``em``): ``em``.
- **Voltage** (``kilogram-square-meter-per-cubic-second-ampere``): ``volt``.
- **Volume** (``cubic-meter``): ``drop``, ``pinch``, ``dessert-spoon``,
  ``dessert-spoon-imperial``, ``dram``, ``teaspoon``, ``tablespoon``,
  ``fluid-ounce-metric``, ``fluid-ounce-imperial``, ``fluid-ounce``, ``jigger``,
  ``cup``, ``cup-imperial``, ``cup-metric``, ``pint``, ``pint-metric``,
  ``pint-imperial``, ``quart``, ``liter``, ``quart-imperial``, ``gallon``,
  ``gallon-imperial``, ``bushel``, ``barrel``, ``kosaji``, ``osaji``,
  ``cup-jp``, ``shaku``, ``sai``, ``to-jp``, ``koku``.

Two units can only be converted if they have the same base unit, which is in
parentheses above. ``month`` and ``year`` have their own base unit, because
their length in seconds isn't fixed, so they can't be converted to ``day`` or
``second``. ``beaufort`` isn't supported, because it isn't a factor and an
offset.

A unit can also be:

- A prefix and a unit, such as ``kilometer`` or ``kibibyte``. The SI prefixes
  are ``quecto`` (10\ :sup:`-30`) to ``quetta`` (10\ :sup:`30`), including
  ``deka``, ``hecto``, ``deci`` and ``centi``. The binary prefixes are ``kibi``
  (2\ :sup:`10`) to ``yobi`` (2\ :sup:`80`). Only these units can have a prefix:
  ``candela``, ``dalton``, ``gram``, ``tonne``, ``liter``, ``meter``,
  ``parsec``, ``second``, ``minute``, ``hour``, ``day``, ``year``, ``ampere``,
  ``kelvin``, ``mole``, ``bit``, ``byte``, ``pixel``, ``hertz``, ``newton``,
  ``pascal``, ``bar``, ``joule``, ``calorie``, ``calorie-it``, ``watt``,
  ``volt``, ``ohm``, ``coulomb``, ``farad``, ``henry``, ``siemens``,
  ``becquerel``, ``gray``, ``sievert``, ``tesla``, ``weber``, ``lux``,
  ``lumen``.
- A power of a unit, with ``square``, ``cubic`` or ``pow2`` to ``pow15``, such
  as ``square-kilometer`` or ``cubic-foot``.
- Units that are multiplied, such as ``kilowatt-hour`` or ``newton-meter``.
- Units that are divided, after ``per``, such as ``kilometer-per-hour``. Every
  unit after ``per`` divides, so ``meter-per-second-second`` is the same as
  ``meter-per-square-second``.
- A positive integer, such as ``liter-per-100-kilometer``.

Only a unit that's one simple unit has an offset, such as ``celsius``. In
``celsius-per-second``, it's the same as ``kelvin-per-second``. A mixed unit,
such as ``foot-and-inch``, and the other names of units (such as ``km``, ``mi``
or UCUM's ``[mi_i]``) aren't supported.

CONVERT_UNIT
^^^^^^^^^^^^

.. code-block:: sql

   CONVERT_UNIT(x DOUBLE PRECISION, from_unit CHARACTER VARYING, to_unit CHARACTER VARYING) DOUBLE PRECISION

Converts ``x`` from ``from_unit`` to ``to_unit``, such as kilometers to miles.
The units are the unit identifiers of Unicode CLDR, such as ``kilometer``,
``mile-per-hour`` and ``fahrenheit`` (see the list of units above). The case of
a unit isn't important, so ``'Kilometer'`` is the same as ``'kilometer'``.

``x`` can be any number, and the result is always a ``DOUBLE PRECISION``. It's
``NULL`` if any argument is ``NULL``. A temperature also has an offset, so 100
``celsius`` is 212 ``fahrenheit``.

These are a ``22023`` error (invalid parameter value):

- A unit that isn't known, such as ``'km'`` or ``'kilometre'``.
- Units of different quantities, such as ``'meter'`` and ``'second'``.

A result that is too large for a ``DOUBLE PRECISION`` is a ``22003`` error.

``CONVERT_UNIT`` is a vsql extension flagged by ``V418-01`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES CONVERT_UNIT(10, 'kilometer', 'mile');
  -- COL1: 6.213711922373e0

  VALUES CONVERT_UNIT(100, 'celsius', 'fahrenheit');
  -- COL1: 212e0

  VALUES CONVERT_UNIT(100, 'kilometer-per-hour', 'mile-per-hour');
  -- COL1: 62.137119223733e0

  VALUES CONVERT_UNIT(1, 'gallon', 'liter');
  -- COL1: 3.785411784e0

  VALUES CONVERT_UNIT(1, 'meter', 'second');
  -- error 22023: invalid parameter value: CONVERT_UNIT: cannot convert meter to second

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: the ``postgresql-unit`` extension has a ``unit`` type, such as
    ``'10 km'::unit @ 'mi'``.
  - MySQL, SQLite, SQL Server and Oracle don't have one.
  - Kusto has ``convert_length``, ``convert_mass`` and other functions for
    each quantity.
  - Excel, Google Sheets and LibreOffice have ``CONVERT(number, from_unit,
    to_unit)``, with other names of units (see
    :ref:`compatibility-spreadsheet:CONVERT`).
