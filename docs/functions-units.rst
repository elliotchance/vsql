.. vernacular: checked

Unit Functions
==============

.. contents::
   :local:
   :depth: 1

Unit functions convert a value from one unit of measure to another. They are
vsql extensions, flagged by ``V418`` (see :doc:`sql-flagging`).

The names of the units are the unit identifiers of `Unicode CLDR
<https://cldr.unicode.org/>`_, which ICU and JavaScript's ``Intl.NumberFormat``
also use. The factors and offsets are from the ``<convertUnits>`` section of
`units.xml
<https://github.com/unicode-org/cldr/blob/release-49/common/supplemental/units.xml>`_
of CLDR ``release-49``. Each unit is one of the units in this table, or one of
them with a prefix, a power, or ``per`` (see below):

.. list-table::
  :header-rows: 1

  * - Quantity
    - Base unit
    - Units
    - Units that can have a prefix

  * - Acceleration
    - ``meter-per-square-second``
    - ``g-force``
    - None

  * - Amount of substance
    - ``item``
    - ``item``, ``mole``
    - ``mole``

  * - Angle
    - ``revolution``
    - ``arc-second``, ``arc-minute``, ``degree``, ``radian``, ``revolution``
    - None

  * - Area
    - ``square-meter``
    - ``dunam``, ``acre``, ``hectare``, ``bu-jp``, ``se-jp``, ``cho``
    - None

  * - Catalytic activity
    - ``item-per-second``
    - ``katal``
    - None

  * - Concentration
    - ``item-per-kilogram``
    - ``ofglucose``
    - None

  * - Digital information
    - ``bit``
    - ``bit``, ``byte``
    - ``bit``, ``byte``

  * - Duration
    - ``second``
    - ``second``, ``minute``, ``hour``, ``day``, ``day-person``, ``week``,
      ``week-person``, ``fortnight``
    - ``second``, ``minute``, ``hour``, ``day``

  * - Duration in years
    - ``year``
    - ``month``, ``month-person``, ``quarter``, ``year``, ``year-person``,
      ``decade``, ``century``
    - ``year``

  * - Electric capacitance
    - ``pow4-second-square-ampere-per-kilogram-square-meter``
    - ``farad``
    - ``farad``

  * - Electric charge
    - ``second-ampere``
    - ``coulomb``
    - ``coulomb``

  * - Electric conductance
    - ``cubic-second-square-ampere-per-kilogram-square-meter``
    - ``siemens``
    - ``siemens``

  * - Electric current
    - ``ampere``
    - ``ampere``
    - ``ampere``

  * - Electric inductance
    - ``kilogram-square-meter-per-square-second-square-ampere``
    - ``henry``
    - ``henry``

  * - Electric resistance
    - ``kilogram-square-meter-per-cubic-second-square-ampere``
    - ``ohm``
    - ``ohm``

  * - Energy
    - ``kilogram-square-meter-per-square-second``
    - ``electronvolt``, ``joule``, ``calorie``, ``calorie-it``,
      ``british-thermal-unit``, ``british-thermal-unit-it``, ``foodcalorie``,
      ``therm-us``
    - ``joule``, ``calorie``, ``calorie-it``

  * - Force
    - ``kilogram-meter-per-square-second``
    - ``dyne``, ``poundal``, ``newton``, ``pound-force``, ``kilogram-force``
    - ``newton``

  * - Frequency
    - ``revolution-per-second``
    - ``hertz``
    - ``hertz``

  * - Graphics
    - ``pixel``
    - ``dot``, ``pixel``
    - ``pixel``

  * - Illuminance
    - ``candela-per-square-meter``
    - ``lux``
    - ``lux``

  * - Ionizing radiation
    - ``square-meter-per-square-second``
    - ``gray``, ``sievert``
    - ``gray``, ``sievert``

  * - Length
    - ``meter``
    - ``point``, ``inch``, ``foot``, ``yard``, ``meter``, ``fathom``, ``rod``,
      ``chain``, ``furlong``, ``mile``, ``nautical-mile``,
      ``mile-scandinavian``, ``earth-radius``, ``solar-radius``,
      ``astronomical-unit``, ``light-year``, ``parsec``, ``rin``, ``sun``,
      ``shaku-length``, ``shaku-cloth``, ``ken``, ``jo-jp``, ``ri-jp``
    - ``meter``, ``parsec``

  * - Luminous flux
    - ``candela-square-meter-per-square-meter``
    - ``lumen``
    - ``lumen``

  * - Luminous intensity
    - ``candela``
    - ``candela``
    - ``candela``

  * - Magnetic flux
    - ``kilogram-square-meter-per-square-second-ampere``
    - ``weber``
    - ``weber``

  * - Magnetic induction
    - ``kilogram-per-square-second-ampere``
    - ``tesla``
    - ``tesla``

  * - Mass
    - ``kilogram``
    - ``dalton``, ``grain``, ``carat``, ``gram``, ``ounce``, ``ounce-troy``,
      ``pound``, ``kilogram``, ``stone``, ``slug``, ``ton``, ``tonne``,
      ``earth-mass``, ``solar-mass``, ``fun``
    - ``dalton``, ``gram``, ``tonne``

  * - Nights
    - ``night``
    - ``night``
    - None

  * - Portion
    - ``part``
    - ``permyriad``, ``permille``, ``percent``, ``karat``, ``part``
    - None

  * - Power
    - ``kilogram-square-meter-per-cubic-second``
    - ``watt``, ``horsepower``, ``solar-luminosity``
    - ``watt``

  * - Pressure
    - ``kilogram-per-meter-square-second``
    - ``pascal``, ``bar``, ``atmosphere``, ``gasoline-energy-density``
    - ``pascal``, ``bar``

  * - Pressure per length
    - ``kilogram-per-square-meter-square-second``
    - ``ofhg``
    - None

  * - Radioactivity
    - ``per-second``
    - ``becquerel``
    - ``becquerel``

  * - Solid angle
    - ``square-revolution``
    - ``steradian``
    - None

  * - Speed
    - ``meter-per-second``
    - ``knot``, ``light-speed``
    - None

  * - Temperature
    - ``kelvin``
    - ``rankine``, ``fahrenheit``, ``kelvin``, ``celsius``
    - ``kelvin``

  * - Typographic width
    - ``em``
    - ``em``
    - None

  * - Voltage
    - ``kilogram-square-meter-per-cubic-second-ampere``
    - ``volt``
    - ``volt``

  * - Volume
    - ``cubic-meter``
    - ``drop``, ``pinch``, ``dessert-spoon``, ``dessert-spoon-imperial``,
      ``dram``, ``teaspoon``, ``tablespoon``. ``fluid-ounce-metric``,
      ``fluid-ounce-imperial``, ``fluid-ounce``, ``jigger``, ``cup``,
      ``cup-imperial``, ``cup-metric``. ``pint``, ``pint-metric``,
      ``pint-imperial``, ``quart``, ``liter``, ``quart-imperial``, ``gallon``,
      ``gallon-imperial``, ``bushel``, ``barrel``. ``kosaji``, ``osaji``,
      ``cup-jp``, ``shaku``, ``sai``, ``to-jp``, ``koku``
    - ``liter``

You can convert two units only if they have the same base unit. ``month`` and
``year`` have their own base unit, because their length in seconds is not
fixed. Thus, you cannot convert them to ``day`` or ``second``. vsql does not
have ``beaufort``, because it is not a factor and an offset.

A unit can also be:

- A prefix and a unit, such as ``kilometer`` or ``kibibyte``. The SI prefixes
  are ``quecto`` (10\ :sup:`-30`) to ``quetta`` (10\ :sup:`30`), including
  ``deka``, ``hecto``, ``deci`` and ``centi``. The binary prefixes are ``kibi``
  (2\ :sup:`10`) to ``yobi`` (2\ :sup:`80`). Only the units in the last column
  of the table can have a prefix.
- A power of a unit, with ``square``, ``cubic`` or ``pow2`` to ``pow15``, such
  as ``square-kilometer`` or ``cubic-foot``.
- Units that are multiplied, such as ``kilowatt-hour`` or ``newton-meter``.
- Units that are divided, after ``per``, such as ``kilometer-per-hour``. Every
  unit after ``per`` divides, so ``meter-per-second-second`` is the same as
  ``meter-per-square-second``.
- A positive integer, such as ``liter-per-100-kilometer``.

Only a unit that is one simple unit has an offset, such as ``celsius``. In
``celsius-per-second``, it is the same as ``kelvin-per-second``. A mixed unit,
such as ``foot-and-inch``, and the other names of units (such as ``km``, ``mi``
or UCUM's ``[mi_i]``) are not supported.

CONVERT_UNIT
^^^^^^^^^^^^

.. code-block:: sql

   CONVERT_UNIT(x DOUBLE PRECISION, from_unit CHARACTER VARYING, to_unit CHARACTER VARYING) DOUBLE PRECISION

Converts ``x`` from ``from_unit`` to ``to_unit``, such as kilometers to miles.
The units are the unit identifiers of Unicode CLDR, such as ``kilometer``,
``mile-per-hour`` and ``fahrenheit`` (see the table above). The case of
a unit is not important, so ``'Kilometer'`` is the same as ``'kilometer'``.

``x`` can be any number, and the result is always a ``DOUBLE PRECISION``. It is
``NULL`` if any argument is ``NULL``. A temperature also has an offset, so 100
``celsius`` is 212 ``fahrenheit``.

These are a ``22023`` error (invalid parameter value):

- A unit that is not known, such as ``'km'`` or ``'kilometre'``.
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
  - MySQL, SQLite, SQL Server and Oracle do not have one.
  - Kusto has ``convert_length``, ``convert_mass`` and other functions for
    each quantity.
  - Excel, Google Sheets and LibreOffice have ``CONVERT(number, from_unit,
    to_unit)``, with other names of units (see
    :ref:`compatibility-spreadsheet:CONVERT`).
