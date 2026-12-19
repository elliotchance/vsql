File Format
===========

.. contents::

Overview
--------

vsql stores the entire database (also known as the catalog) in a single file.
The default extension is ``.vsql``, although that is not required.

A second file, with the same name followed by ``.session``, is created next to
the database file. It is always empty and is only used for locking (see
:ref:`mvcc:Crashed Transactions`). It can be deleted whenever there are no open connections to the
database.

A third file, with the same name followed by ``.wal``, is the `Write-Ahead
Log`_. It must not be deleted, because it may contain the only copy of a
statement that was committed when the process stopped. It's removed when the
last connection to the database is closed.

A fourth file, with the same name followed by ``.isolation``, is created the
first time a ``SERIALIZABLE`` transaction (the default) is started (see
:doc:`transactions`). Like the ``.session`` file,
it's always empty, is only used for locking, and can be deleted whenever there
are no open connections to the database. The same goes for a fifth file, with
that name followed by ``.queue``, which is created the first time a connection
waits for a transaction to start, and a sixth, followed by ``.deferred``, which
is created the first time a ``SERIALIZABLE`` transaction keeps its changes in
memory until it ends.

The last connection to close deletes these lock files (except on Windows), as
well as the log, so that only the database file is left behind. Each one is deleted
while that connection holds its lock exclusively, and a connection that locks a
file checks that it's still the file with that name afterwards (otherwise it
locked a file that was deleted, so it locks the new one instead). On Windows a
lock file can be deleted while it's locked, so they are kept.

The file must include a *Header*, followed by zero or more pages. That is, when
the database file is initially created it will only have a *Header* and zero
pages.

Every page must be the same size, but this is configurable. The page size cannot
be changed after the file is created (the page size is stored in the *Header*).

A page can be one of two types: leaf and non-leaf, and they may appear in any
order in the file. They may also be reordered or removed as the file expands and
contracts.

.. list-table::
  :header-rows: 1

  * - Offset
    - Part
    - Size

  * - 0
    - `Header`_
    - 4096 bytes

  * - 4096
    - Page 0
    - *Page Size*

  * - 4096 + *Page Size*
    - Page 1
    - *Page Size*

  * - 4096 + (*N* x *Page Size*)
    - Page *N*
    - *Page Size*

Also see :doc:`limitations`.

Header
------

The header is always 4kb (4096 bytes), regardless of the page size. Like the
rest of the file, all numbers are big-endian. Not all of this space is used, the
remaining space is reserved (see `Compatibility`_).

.. list-table::
  :header-rows: 1

  * - Offset
    - Part
    - Format
    - Description

  * - 0
    - *Magic*
    - 8 bytes
    - Always ``76 73 71 6c 0d 0a 1a 0a`` (``vsql\r\n\x1a\n``). Any file that
      does not start with these bytes is not a vsql database.

  * - 8
    - *Read Version*
    - u16 (2 bytes)
    - The oldest version of the file format that can read this file. See
      `Compatibility`_.

  * - 10
    - *Write Version*
    - u16 (2 bytes)
    - The oldest version of the file format that can change this file. See
      `Compatibility`_.

  * - 12
    - *Schema Version*
    - i32 (4 bytes)
    - Incremented whenever the schema changes, so that connections know when
      to reload it.

  * - 16
    - *Page Size*
    - i32 (4 bytes)
    - The size of every page, in bytes.

  * - 20
    - *Root Page*
    - i32 (4 bytes)
    - The page number (not including the header) of the root of the B-tree.

  * - 24
    - *Transaction ID*
    - u64 (8 bytes)
    - The last transaction ID that was issued.

  * - 32
    - *Row ID*
    - u64 (8 bytes)
    - The last row ID that was issued. Rows in a table without a ``PRIMARY
      KEY`` are keyed by a row ID. Row IDs are never reused.

  * - 40
    - *Active Transactions*
    - 256 x u64 (2048 bytes)
    - The IDs of the transactions that are in progress. Unused slots are 0.

  * - 2088
    - *Table ID*
    - u64 (8 bytes)
    - The last table ID that was issued. Table IDs are never reused.

  * - 2096
    - *Index ID*
    - u64 (8 bytes)
    - The last index ID that was issued. Index IDs are never reused. Added in
      version 2 (it was reserved, so it's zero in an older file).

  * - 2104
    - *First Free Page*
    - i32 (4 bytes)
    - The page number of the first `Free Page`_, plus one. It's 0 when there
      are no free pages (so a file from before free pages has none).

  * - 2108
    - *Reserved*
    - 1988 bytes
    - Zero in this version of the file format. See `Compatibility`_.

Compatibility
-------------

The version of the file format that vsql reads and writes is 13. Every version
of vsql can open a file created by an older version, and most features don't
need to change the file format at all. The *Read Version* and *Write Version*
in the `Header`_ work the same way as the read and write versions of SQLite:

- If the *Read Version* is newer than the version of the file format that vsql
  supports, the file is refused. Some part of the file can't be understood.

- If the *Write Version* is newer, the file can be read but not changed. Any
  statement that changes the file returns a ``25006`` error. The file uses a
  feature that this version of vsql doesn't know how to keep correct, such as
  an index that wouldn't be updated when a row is inserted.

A new file has both set to 1. A feature that needs a newer version only raises
them the first time it's used, so a file that never uses the feature can still
be read and changed by older versions of vsql. Neither is ever lowered, even if
the feature is no longer used.

.. list-table::
  :header-rows: 1

  * - Version
    - Changes

  * - 1
    - The first version.

  * - 2
    - Indexes (see `Index Object`_). The first ``CREATE INDEX`` (or the first
      index of a ``UNIQUE`` constraint) raises the
      *Write Version* to 2. The *Read Version* stays at 1, because version 1
      ignores the new objects.

  * - 3
    - Snapshots of ``REPEATABLE READ`` transactions (see `Snapshot Object`_
      and `Retained Version Object`_). The first ``REPEATABLE READ``
      transaction raises the *Write Version* to 3, because an older version
      would remove versions of rows that the snapshot needs when it commits.
      The *Read Version* stays at 1, because older versions ignore the new
      objects.

  * - 4
    - The ``CHARACTER LARGE OBJECT``, ``BINARY``, ``BINARY VARYING``,
      ``BINARY LARGE OBJECT``, ``DECFLOAT`` and ``INTERVAL`` types, and
      `Large Values`_. The first table with a column of one of these types
      (from a ``CREATE TABLE`` or an ``ALTER TABLE``), or the first value
      that's stored as a large value, raises the *Read Version* and the
      *Write Version* to 4, because an older version can't read their values
      in a row. Everything added in the same release shares this version.

  * - 5
    - Views (see `View Object`_). The first ``CREATE VIEW`` raises the
      *Write Version* to 5, because an older version would ignore the view,
      and could create a table with the same name. The *Read Version* isn't
      raised, because older versions ignore the new objects.

  * - 6
    - The ``JSON`` type (see `JSON Values`_). The first table with a ``JSON``
      column (from a ``CREATE TABLE`` or an ``ALTER TABLE``) raises the
      *Read Version* and the *Write Version* to 6, because an older version
      can't read its values in a row.

  * - 7
    - A ``JSON`` column in an index. The first index with a ``JSON`` column
      (from a ``CREATE INDEX`` or a ``UNIQUE`` constraint) raises the
      *Read Version* and the *Write Version* to 7, because an older version
      would read and write a different key for a ``JSON`` (see
      `Primary Key`_). A ``PRIMARY KEY`` or ``FOREIGN KEY`` with a ``JSON``
      column doesn't need this, because an older version refuses the
      definition of its table.

  * - 8
    - SQL/JSON datetimes in a ``JSON`` value (tag 38 of `JSON Values`_). The
      first row with a ``JSON`` value that has a datetime raises the
      *Read Version* and the *Write Version* to 8, because an older version
      can't read the value.

  * - 9
    - Collations (see `Collation Object`_). The first ``CREATE COLLATION``
      raises the *Write Version* to 9, because an older version would not
      drop the collation with its schema. The *Read Version* isn't changed,
      because an older version ignores the new objects. A column with a
      collation is new syntax, so an older version refuses its table.

  * - 10
    - Character sets (see `Character Set Object`_). The first ``CREATE
      CHARACTER SET`` raises the *Write Version* to 10, because an older
      version would ignore the character set, and a ``DROP SCHEMA`` would
      leave it behind. An older version can still read a file that only has
      character sets. The first table or view that uses one (in a column
      type, a ``CHECK``, a ``DEFAULT`` or a query) also raises the *Read
      Version* to 10, because an older version can't parse its definition.

  * - 11
    - Translations (see `Translation Object`_). The first ``CREATE
      TRANSLATION`` raises the *Write Version* to 11, because an older version
      would ignore the translation, and a ``DROP SCHEMA`` would leave it
      behind. The *Read Version* isn't raised: an older version ignores the
      new objects, and it can't parse a view that uses one.

  * - 12
    - The default character set of a schema (see `Schema Object`_). The first
      ``CREATE SCHEMA`` with a ``DEFAULT CHARACTER SET`` other than ``UTF8``
      raises the *Write Version* to 12, because an older version would create
      a column of the schema without the character set. It also raises the
      *Read Version* to 10, because version 10 is the first that can parse it.

  * - 13
    - SQL functions (see `Function Object`_). The first ``CREATE FUNCTION``
      with a ``RETURN`` raises the *Write Version* to 13, because an older
      version would ignore the function, so it could drop or change an object
      that the function uses. The *Read Version* isn't raised, because older
      versions ignore the new objects.

`Free Page`_\ s don't need a newer version. An older version of vsql never
reaches them from the B-tree, and it writes the *First Free Page* back as it
was (it's in what was the *Reserved* space), so the list is still right when a
newer version uses it again. An older version only adds pages to the end of the
file.

These rules keep changes compatible:

1. The *Magic*, *Read Version* and *Write Version* never move, so that every
   version of vsql can check them.

2. New header fields go in the *Reserved* space, which is zero until a field is
   added. vsql writes the reserved space back exactly as it read it, so a field
   added by a newer version isn't lost when an older version changes the file.

3. Schema objects, such as tables, are stored as SQL (see `Schema Objects`_).
   Most features that add to a definition, such as ``DEFAULT`` or ``CHECK``,
   only need the SQL to be extended, rather than a new layout. This doesn't
   raise the *Read Version*: an older version can't parse the new syntax, so
   it already refuses to open the file (every definition is parsed when the
   file is opened).

4. Things that can be described separately from the object they belong to
   should be stored as their own objects, with a new key prefix (see
   `Object`_), rather than added to the existing definition. For example,
   constraints can be stored as ``ALTER TABLE ... ADD CONSTRAINT`` statements.
   Older versions ignore key prefixes they don't know about, so this only needs
   to raise the *Write Version* (or nothing at all, if it doesn't change how
   rows are written).

5. A change to how values are encoded, such as a new data type, must raise the
   *Read Version* when a table that uses it is created. Existing encodings
   never change.

Page
----

All page types (defined by *Kind*) use the same basic structure: a 16 byte
*Page Header* followed by the *Data*. The format of the data itself depends on
the *Kind*.

.. list-table::
  :header-rows: 1

  * - Offset
    - Part
    - Format
    - Description

  * - 0
    - *Kind*
    - u8 (1 byte)
    - The page type, see below.

  * - 1
    - *Flags*
    - u8 (1 byte)
    - Always 0. Reserved for changes to the layout of individual pages.

  * - 2
    - *Used*
    - u16 (2 bytes)
    - The number of bytes used by the page, including the *Page Header*.

  * - 4
    - *Checksum*
    - u32 (4 bytes)
    - Always 0. Reserved for detecting torn or corrupted pages.

  * - 8
    - *Log Sequence Number*
    - u64 (8 bytes)
    - Always 0. Reserved for a write-ahead log.

  * - 16
    - *Data*
    - (page size - 16) bytes
    - The objects in the page.

.. list-table::
  :header-rows: 1

  * - Kind
    - Page Type

  * - 0
    - `Leaf Page`_

  * - 1
    - `Non-leaf Page`_

  * - 2
    - `Free Page`_

Since *Used* has a max value of 65535 this is also the maximum possible size
for a page. Although, the default page size for new files is 4096 bytes. [1]_

So an empty page has a *Used* of 16 and an entirely full page has a *Used* equal
to the page size.

Leaf Page
---------

The *Page Header* has a *Kind* of ``0``.

The *Data* will contain zero or more objects. Although, zero objects is valid if
that were the case the page should be removed as part of the garbage collection.

Each `Object`_ may be variable length and can be any number of bytes so long as
the *Object* size is equal to or less than the (page size - 16). For objects
that cannot fit into a page, they are stored as a `Blob Object`_ and
referenced from the *Object*.

Objects within a page are kept sorted by key and unused space is always located
after the used data. You should not assume that the unused portion is zeroed.
For example, a leaf page of 4096 bytes that contains three objects:

.. list-table::
  :header-rows: 1

  * - Offset
    - Part
    - Size

  * - 0
    - *Page Header* (*Used* is 979)
    - 16 bytes

  * - 16
    - Object 0
    - 230 bytes

  * - 246
    - Object 1
    - 512 bytes

  * - 758
    - Object 2
    - 221 bytes

  * - 979
    - Unused
    - 3117 bytes

Non-leaf Page
-------------

A non-leaf page shares a lot of similarities with a `Leaf Page`_. However, the
Objects are pointers to Leaf pages. That is the *Value* within the *Object* is a
i32 that references the `Leaf Page`_ number. For example, a non-leaf page of
4096 bytes that contains three objects:

.. list-table::
  :header-rows: 1

  * - Offset
    - Part
    - Size

  * - 0
    - *Page Header* (*Kind* is 1, *Used* is 120)
    - 16 bytes

  * - 16
    - Object 0 (23 bytes of metadata, a 5 byte *Key* and an i32 *Value*)
    - 32 bytes

  * - 48
    - Object 1 (a 13 byte *Key*)
    - 40 bytes

  * - 88
    - Object 2 (a 5 byte *Key*)
    - 32 bytes

  * - 120
    - Unused
    - 3976 bytes

Objects within a non-leaf page are ordered based on the object's *Key*. This is
important for scanning (such as range queries) to improve performance. The *Key*
of a pointer is a lower bound of the keys in the referenced `Leaf Page`_, and it's
more than the keys in the page before it. It doesn't have to be a key in the page:
when a leaf page splits, the pointer to the new page is the shortest beginning of
its first *Key* that's more than the last *Key* of the page before it. This keeps
the non-leaf pages small when the keys are long (such as paths). Here is an
example of how a `Non-leaf Page`_ references a `Leaf Page`_ (the keys are
written as text to keep them short):

.. list-table:: Page 123 (non-leaf)
  :header-rows: 1

  * - Object
    - *Key*
    - *Value*

  * - 0
    - ``apple``
    - 234 (i32)

  * - 1
    - ``m``
    - 345 (i32)

.. list-table:: Page 234 (leaf)
  :header-rows: 1

  * - Object
    - *Key*
    - *Value*

  * - 0
    - ``apple``
    - ...

  * - 1
    - ``banana``
    - ...

  * - 2
    - ``kiwi``
    - ...

Any key from ``apple`` up to (but not including) ``m`` is in page 234, and keys
from ``m`` onwards (such as ``mango``, the first *Key* of page 345) are in page
345.

It's also important to note that as the B-tree gets larger, there may be
multiple non-leaf pages that need to be traversed this way. The process will
always end with a leaf page. A parent of a non-leaf (which must also be a
non-leaf) uses the first *Key* in the child page.

Files from older versions of vsql have the full first *Key* of each page in the
pointers. Both kinds of pointers can be in the same file, and any version of
vsql can read and change it.

Free Page
---------

A page that's no longer in the B-tree is a free page, which is used again for
the next page that's needed, before the file is made longer. The free pages are
a list that starts at the *First Free Page* in the `Header`_. A free page has a
*Used* of 16 (it has no objects), and its *Data* starts with the page number of
the next free page (i32), or -1 for the last one.

A leaf page is removed from the B-tree when the last object in it is removed (by
a ``COMMIT`` or ``ROLLBACK``, or when a large value is removed), so that the file
doesn't keep growing as rows are deleted and others are added. A leaf page that
is left less than a quarter full is merged with the page before it (or after it,
when it's the first page of its parent) if they fit in one page, and the page
that's left empty is removed. A non-leaf page is removed when it has no pointers
left, except for the root page.

A file is only made shorter by :doc:`vacuum`, otherwise the free pages stay in
the file until they're used again.

Object
------

Individual objects can be of different types and are encoded/decoded based on
the first byte of the *Key*. Objects with a first byte that isn't listed here
are ignored, so that new types of objects can be added (see
`Compatibility`_):

.. list-table::
  :header-rows: 1

  * - First Byte
    - Object Type

  * - ``B``
    - `Blob Object`_

  * - ``C``
    - `Cost Object`_

  * - ``F``
    - `Fragment Object`_

  * - ``G``
    - `Retained Version Object`_

  * - ``H``
    - `Character Set Object`_

  * - ``I``
    - `Identity Value Object`_

  * - ``K``
    - `Function Object`_

  * - ``L``
    - `Large Value Object`_

  * - ``N``
    - `Index Object`_

  * - ``O``
    - `Collation Object`_

  * - ``P``
    - `Snapshot Object`_

  * - ``Q``
    - `Sequence Object`_

  * - ``R``
    - `Row Object`_

  * - ``S``
    - `Schema Object`_

  * - ``T``
    - `Table Object`_

  * - ``U``
    - `Translation Object`_

  * - ``V``
    - `Sequence Value Object`_

  * - ``W``
    - `View Object`_

  * - ``X``
    - `Index Entry Object`_

Every object has this layout. Everything except the *Key* and *Value* is
metadata, which is 23 bytes in total:

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Length*
    - i32 (4 bytes)
    - Is the total length of the object (including the metadata).

  * - *TID*
    - u64 (8 bytes)
    - Transaction ID that created this object. [2]_

  * - *XID*
    - u64 (8 bytes)
    - Transaction ID that expired this object. [2]_

  * - *Key Len*
    - i16 (2 bytes)
    - The number of bytes in the *Key*.

  * - *Key*
    - *Key Len* bytes
    - The key. The first byte is the type of the object (see above).

  * - *Ref*
    - bool (1 byte)
    - When ``true``, the *Value* is a reference to blob objects. See
      `Blob Object`_.

  * - *Value*
    - The rest of the object
    - Depends on the type of the object.

Using this metadata we can say that the length of *Value* will be: (*Length* -
23 - *Key Len*). For example, an object of 230 bytes with a 4 byte *Key*:

.. list-table::
  :header-rows: 1

  * - Offset
    - Part
    - Size

  * - 0
    - *Length* (230)
    - 4 bytes

  * - 4
    - *TID*
    - 8 bytes

  * - 12
    - *XID*
    - 8 bytes

  * - 20
    - *Key Len* (4)
    - 2 bytes

  * - 22
    - *Key*
    - 4 bytes

  * - 26
    - *Ref*
    - 1 byte

  * - 27
    - *Value*
    - 203 bytes (230 - 23 - 4)

Blob Object
-----------

When an object is added to the B-tree that is larger than half a page, it must
be split into *blob* (B) and *fragment* (F) objects. Half a page, rather than a
whole page, because two versions of the same key (such as the row before and
after an ``UPDATE`` that hasn't been committed yet) must always fit into the
same page, and that includes their blob and fragment objects.

All of the bytes of the original object (including its metadata, see
`Object`_) are divided, in order, into blob objects that are each as large as
possible without being larger than half a page, followed by a fragment object
containing any left over data. The fragment is optional because the object
might happen to fit perfectly in a whole number of blob objects. The original
object is then replaced with a reference to them, which has the same key.

If the original object has the key *K*, it's stored as:

.. list-table::
  :header-rows: 1

  * - Key
    - *Ref*
    - Value

  * - ``B``, *K*, ``0`` (the character) and then the part number as an i32,
      starting at 0. There is one of these for each blob object.
    - ``false``
    - The next part of the bytes of the original object.

  * - ``F`` and then *K*, if there is a fragment.
    - ``false``
    - The remaining bytes of the original object.

  * - *K*
    - ``true``
    - The number of blob objects (i32), followed by whether there is a fragment
      object (bool). 5 bytes in total.

The blob and fragment objects have the *TID* of the original object. Only the
reference is expired when the object is deleted, and the blob and fragment
objects are removed along with it. When the object is read, the reference is
replaced with the original object, put back together from the blob and fragment
objects.

Fragment Object
---------------

A fragment object (uses the prefix ``F``) contains a portion of data from
splitting a large object. See `Blob Object`_.

Row Object
----------

A Row Object (has the ``R`` prefix) contains a table row:

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Row ID Length*
    - u16 (2 bytes)
    - The length of *Row ID*.

  * - *Row ID*
    - *Row ID Length* bytes
    - The same as the end of the key.

  * - *Column Count*
    - u16 (2 bytes)
    - The number of columns in the table when the row was written.

  * - *Values*
    - variable
    - The value of each column, in the order of the columns in the table.

A row with fewer columns than the table was written before the remaining
columns existed, and those columns are ``NULL``. Values after the last column of
the table are ignored. This lets columns be added to (or removed from the end
of) a table without rewriting its rows.

The serialization of each value does not need to be explained in detail here.
You can check the code for ``Row.bytes()`` and ``new_row_from_bytes()``
respectively.

Large Values
^^^^^^^^^^^^

A character string or binary string (of any of those types) is written as a
4 byte length and its octets. One that's longer than a quarter of the page size
(1024 bytes for a page of 4096 bytes) is stored outside of the row instead, in
`Large Value Object`_\ s, so that reading the row (such as for a table scan)
doesn't read it. The row then has a reference in its place:

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Marker*
    - i32 (4 bytes)
    - Always -1, where the length would be. A length can't be negative.

  * - *Value ID*
    - u64 (8 bytes)
    - The ID of the value, which is issued from the same counter as the *Row ID*
      in the `Header`_.

  * - *Octets*
    - i32 (4 bytes)
    - The length of the value in octets.

  * - *Characters*
    - i32 (4 bytes)
    - The length of the value in characters. For a binary string, it's the same
      as *Octets*.

  * - *Chunk Size*
    - i32 (4 bytes)
    - The number of octets in each Large Value Object, except the last.

Whether a value is in the row or is a reference is known from each value, so
the threshold and the chunk size can change (even for each value) without
changing the file format.

A row that's changed keeps the reference of a large value that isn't changed,
so the value isn't copied. A large value that's replaced, or whose row is
deleted, is expired with that version of the row. A large value that's copied
to another row (or table) is stored again for that row.

JSON Values
^^^^^^^^^^^

A ``JSON`` value is written like a binary string: a 4 byte length and its
octets, or a reference to a `Large Value Object`_ when it's long. The octets
are a binary encoding of the value, so that it doesn't need to be parsed again
when it's read. The first octet is the *Format*:

.. list-table::
  :header-rows: 1

  * - Format
    - Description

  * - 0
    - The JSON ``null``. There are no more octets.

  * - 1
    - ``false``. There are no more octets.

  * - 2
    - ``true``. There are no more octets.

  * - 3
    - The empty string (``""``). There are no more octets.

  * - 4
    - The empty array (``[]``). There are no more octets.

  * - 5
    - The empty object (``{}``). There are no more octets.

  * - 6 to 15
    - The integers 0 to 9 (6 is 0, 7 is 1, and so on). There are no more
      octets.

  * - 16 to 31
    - Reserved for other values that are only one octet.

  * - 32
    - JSONB version 1. The rest of the octets are one *Node*.

  * - 33 to 255
    - Reserved for future encodings. A new encoding gets a new *Format*, so
      that values in an older encoding can still be read.

Each *Node* of JSONB version 1 starts with a *Tag* octet. Tags 0 to 31 are the
same values as the *Format*\ s 0 to 31, so they have no more octets either.
The other tags start at 32. All numbers are big-endian:

.. list-table::
  :header-rows: 1

  * - Tag
    - Value
    - Format after the tag

  * - 32
    - An exact number without a fraction, such as ``-12``, that fits in a
      ``BIGINT`` (and isn't 0 to 9).
    - i64 (8 bytes)

  * - 33
    - Any other exact number, such as ``1.50`` or
      ``123456789012345678901234567890``.
    - u32 (4 bytes) length, and then the characters of the number, as it was
      written. It keeps all of its digits, so ``1.50`` isn't ``1.5``.

  * - 34
    - An approximate number, which is a number with an exponent, such as
      ``1e2``.
    - f64 (8 bytes)

  * - 35
    - A string that isn't empty.
    - u32 (4 bytes) length in octets, and then the string in UTF-8, without
      escapes.

  * - 36
    - An array that isn't empty.
    - u32 (4 bytes) *Size*, which is the number of octets after it, then u32
      (4 bytes) *Count* of elements, then a u32 (4 bytes) *Offset* for each
      element (from the first element), and then each element as a *Node*.

  * - 37
    - An object that isn't empty.
    - u32 (4 bytes) *Size*, which is the number of octets after it, then u32
      (4 bytes) *Count* of members, then a u32 (4 bytes) *Offset* for each
      member (from the first member), and then each member: a u32 (4 bytes)
      length, the key in UTF-8, and the value as a *Node*.

  * - 38
    - An SQL/JSON datetime, such as the result of ``datetime()`` in a path.
      JSON text doesn't have datetimes, but a ``JSON`` value can.
    - u8 (1 byte) type (0 is ``DATE``, 1 is ``TIME WITHOUT TIME ZONE``, 2 is
      ``TIME WITH TIME ZONE``, 3 is ``TIMESTAMP WITHOUT TIME ZONE`` and 4 is
      ``TIMESTAMP WITH TIME ZONE``), u8 (1 byte) precision, then the datetime
      as in a row: an i64 (8 bytes) with each field at a fixed position, and an
      i16 (2 bytes) time zone in minutes for a type ``WITH TIME ZONE``.

The *Offset*\ s let a reader go to an element of an array, or find a member of
an object, without reading the nodes before it. The members of an object are
in the order of the JSON text, but their *Offset*\ s are sorted by key (octet by
octet), so that a key can be found with a binary search. An object can have
more than one member with the same key, which keep their order.

Primary Key
^^^^^^^^^^^

For a table with a ``PRIMARY KEY``, the *Row ID* (which is also at the end of
the key of the row) is the value of each column in the ``PRIMARY KEY``, one
after another in the order that they are listed in the ``PRIMARY KEY``. Each
value is encoded so that comparing the bytes gives the same order as comparing
the values. This
keeps the rows in order of their ``PRIMARY KEY``, so that a range of keys can
be read without reading the whole table.

.. list-table::
  :header-rows: 1

  * - Type
    - Encoding

  * - ``SMALLINT``, ``INTEGER``, ``BIGINT``
    - Big-endian, 2, 4 and 8 bytes respectively, with the sign bit flipped (so
      that negative values come before positive values). For example, the
      ``INTEGER`` values -1, 0 and 1 are ``7fffffff``, ``80000000`` and
      ``80000001``.

  * - ``BOOLEAN``
    - One byte, 1 for ``FALSE`` and 2 for ``TRUE``.

  * - ``REAL``, ``DOUBLE PRECISION``
    - The IEEE 754 bits, big-endian, 4 and 8 bytes respectively. A positive
      number has the sign bit flipped and a negative number has every bit
      flipped. -0 is written as 0, because they are equal.

  * - ``NUMERIC``, ``DECIMAL``
    - One byte for the sign (0 negative, 1 zero, 2 positive). A zero has nothing
      else. Otherwise, the exponent as a 2 byte integer (like ``SMALLINT``),
      which is the number of digits before the decimal point, or minus the
      number of zeros after the decimal point for a number less than 1. Then
      each significant digit plus 1 as a byte, without leading or trailing
      zeros, and a 0 byte. Every byte after the sign is flipped for a negative
      number. For example, 1.5 and 1.50 are both ``02 8001 02 06 00``, and
      0.05 is ``02 7fff 06 00``. The digits are of the value truncated to
      2 × *s* + 3 decimal places, where *s* is the scale. A value always has
      exactly *s* decimal places now, so that doesn't change its digits, but
      files written by older versions can have a ``DECIMAL`` with more digits
      than its scale (such as 123/500 in a ``DECIMAL(3, 2)``), and that's
      enough to keep those values apart.

  * - ``CHARACTER``, ``CHARACTER VARYING``
    - The UTF-8 bytes of the string, without trailing spaces (because 'a' is
      equal to 'a '). Each space is followed by ``02`` if the next character
      that isn't a space sorts after a space, or ``00`` if it sorts before a
      space (such as a tab). The string ends with ``20 01``. This sorts the
      same way as comparing the strings, where the shorter one is padded with
      spaces. For example, 'a b' is ``61 20 02 62 20 01``.

      A column with a case-insensitive collation (such as ``UCS_BASIC_CI``)
      has the simple case folding of the string instead, so 'A' and 'a' have
      the same key. A column with a ``NO PAD`` collation (such as
      ``UCS_BASIC_NO_PAD``) keeps the trailing spaces, and is written like a
      ``BINARY VARYING``. The row has the string as it was inserted.

  * - ``DATE``, ``TIME WITHOUT TIME ZONE``, ``TIMESTAMP WITHOUT TIME ZONE``
    - The value in the internal datetime format (the same number that is used to
      compare them) as an 8 byte integer (like ``BIGINT``).

  * - ``TIME WITH TIME ZONE``, ``TIMESTAMP WITH TIME ZONE``
    - The number of microseconds in UTC as an 8 byte integer (like ``BIGINT``),
      so that values in different time zones that are equal have the same key.
      The time zone is kept in the row.

  * - ``BINARY``, ``BINARY VARYING``
    - Each octet, where ``00`` is written as ``00 ff``, then ``00 00``. A binary
      string that's the start of a longer one sorts before it. For example,
      ``X'0100'`` is ``01 00 ff 00 00``.

  * - ``DECFLOAT``
    - The same as ``NUMERIC``, from the significant digits and the exponent, so
      1.5 and 1.50 have the same key.

  * - ``INTERVAL``
    - The number of months (for a year-month interval) or microseconds (for a
      day-time interval) as an 8 byte integer (like ``BIGINT``).

  * - ``JSON``
    - One byte for the kind of the value, and then the value. Values that are
      equal (such as ``1.5`` and ``1.50``, or two objects with the same members
      in a different order) have the same key:

      - ``01``: the JSON ``null``.
      - ``02``: a string, then its UTF-8 bytes (like ``BINARY``).
      - ``03``: a number, then the number (like ``NUMERIC``). An approximate
        number uses the shortest exact number with the same value, so ``1e-1``
        is the same as ``0.1``.
      - ``03 03``: an SQL/JSON datetime, then ``01`` for a ``TIME`` or ``02``
        for a ``DATE`` or ``TIMESTAMP``, then the microseconds since
        1970-01-01 00:00:00 UTC as an 8 byte integer (like ``BIGINT``). A
        ``TIME`` is only the time of day, and a datetime without a time zone is
        in UTC. A number never starts with ``03``, so a datetime comes after
        all numbers.
      - ``04``: ``false``, and ``05``: ``true``.
      - ``06``: an array, then each element (each a key like this one), then
        ``00``.
      - ``07``: an object, then each member, then ``00``. A member is its key
        (like ``BINARY``), then its value (a key like this one). The members
        are sorted by these bytes.

      For example, ``[1.5, "a"]`` is ``06 03 02 8001 02 06 00 02 61 00 00 00``.

A ``CHARACTER LARGE OBJECT`` or ``BINARY LARGE OBJECT`` can't be in a
``PRIMARY KEY``, a ``UNIQUE`` or ``FOREIGN KEY`` constraint, or an index.

The encoding of any type added later must also keep the order of the values,
and must be self-delimiting (the length can be worked out from the bytes
themselves), so that the values of each column in a ``PRIMARY KEY`` with more
than one column can be put one after another and still be in order.

Schema Objects
--------------

The definition of each schema, sequence, table, view, character set and
translation is stored as the SQL
statement that would create it, like SQLite does. When the file is opened, the
statements are parsed to rebuild the schema in memory.

The SQL is written so that it means the same thing in any version of vsql:

- Every name is a delimited identifier (``"PUBLIC"."FOO"``), so it isn't
  affected by case folding or by new reserved words.

- Names don't include the catalog, since the catalog is the file itself.

- Data types are written in full, such as ``TIMESTAMP(0) WITHOUT TIME ZONE``,
  rather than relying on defaults.

The exceptions are the ``DEFAULT`` of a column and the expression of a
generated column, which are kept exactly as they were written (including any
comments and new lines in them), because that's how the ``INFORMATION_SCHEMA``
shows them. They're still SQL, so this didn't change the layout. A table that
was created by an older version of vsql has them in the form that vsql printed
them in, since the text as it was written wasn't kept.

Schema Object
-------------

A Schema Object (has the ``S`` prefix) contains a schema definition, as a
``CREATE SCHEMA`` statement:

.. code-block:: sql

  CREATE SCHEMA "PUBLIC"

A schema with a default character set other than ``UTF8`` has it after the
name, in the same form as the ``CHARACTER SET`` of a column:

.. code-block:: sql

  CREATE SCHEMA "S" DEFAULT CHARACTER SET SQL_CHARACTER

Collation Object
----------------

A Collation Object (has the ``O`` prefix, followed by the name of the
collation, as it's written in a key, such as ``PUBLIC.CI``) contains a
collation, as a ``CREATE COLLATION`` statement:

.. code-block:: sql

  CREATE COLLATION "PUBLIC"."CI" FOR "UTF8" FROM "INFORMATION_SCHEMA"."UCS_BASIC_CI" NO PAD

The ``FROM`` is always ``UCS_BASIC`` or ``UCS_BASIC_CI``, and the pad
characteristic is always written, so a collation does not depend on a
different collation. The collations are read before the tables, which can use
them (as ``COLLATE "PUBLIC"."CI"`` after the data type of a column).

Character Set Object
--------------------

A Character Set Object (has the ``H`` prefix) contains the definition of a
character set, as a ``CREATE CHARACTER SET`` statement. The character set after
``GET`` is always a predefined one, because a copy of a copy is a copy of the
predefined character set:

.. code-block:: sql

  CREATE CHARACTER SET "PUBLIC".LATIN GET INFORMATION_SCHEMA.UTF8

A character string type in a table has the character set that it was created
with, if it has one. A character set that was created has its schema, such as
``VARCHAR(10) CHARACTER SET "PUBLIC".LATIN``.

Translation Object
------------------

A Translation Object (has the ``U`` prefix) contains the definition of a
translation, as a ``CREATE TRANSLATION`` statement. Every name is in full. The
source is a function with its argument types, or a translation of the
``INFORMATION_SCHEMA``, because a copy of a translation has the source of the
translation that it was copied from:

.. code-block:: sql

  CREATE TRANSLATION "PUBLIC"."UP" FOR "INFORMATION_SCHEMA".UTF8
    TO "PUBLIC".LATIN FROM "INFORMATION_SCHEMA"."UPPERCASE"
  CREATE TRANSLATION "PUBLIC"."T" FOR "INFORMATION_SCHEMA".UTF8
    TO "INFORMATION_SCHEMA".UTF8 FROM FUNCTION "VSQL"."F"(CHARACTER VARYING(10))

Each one is on one line.

Sequence Object
---------------

A Sequence Object (has the ``Q`` prefix) contains the definition for a sequence
(not including the next value, see `Sequence Value Object`_), as a ``CREATE
SEQUENCE`` statement:

.. code-block:: sql

  CREATE SEQUENCE "PUBLIC"."SEQ1"
    AS SMALLINT
    START WITH 10
    INCREMENT BY 5
    MINVALUE 10

The ``AS`` is only written when the data type isn't ``BIGINT``, which is the
data type of a sequence without one (including one from an older version of
vsql). The ``START WITH`` is the value that ``ALTER SEQUENCE ... RESTART`` goes back
to. Older versions of vsql didn't write it. Without it, the start value is the
``MINVALUE`` (or ``MAXVALUE`` for a descending sequence), otherwise 1.

Sequence Value Object
---------------------

A Sequence Value Object (has the ``V`` prefix) contains the current value of a
sequence (as an i64). It's followed by a bool that's true when the current value
is the last value of the sequence, because adding the increment would go past
the range of a ``BIGINT``. Then a bool that's true when the current value plus
the increment hasn't been returned by ``NEXT VALUE FOR`` yet (a new sequence, or
one that has been restarted), otherwise the current value is the last value that
was returned. Each bool is only written when it, or the one after it, is true,
so they're false if the object is shorter. Older versions of vsql didn't write
the second bool.

``NEXT VALUE FOR`` is not part of the transaction (a value is never handed out
twice, even if the transaction is rolled back), so it changes the value of the
visible version in place, without changing its *TID* or *XID*. However,
``CREATE SEQUENCE``, ``DROP SEQUENCE`` and an ``ALTER SEQUENCE`` that changes
the value (such as ``RESTART``) create or expire versions like any other object,
so they are undone by a ``ROLLBACK``.

Cost Object
-----------

A Cost Object (has the ``C`` prefix, followed by the name of the weight, such
as ``CPAGES_READ``) contains a weight of the costs of the catalog (see
:doc:`set-costs`):

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Weight*
    - f64 (8 bytes)
    - The weight.

  * - *Source*
    - u8 (1 byte)
    - What set the weight: ``0`` (``DEFAULT``), ``1`` (``SET``) or ``2``
      (``CALIBRATED``).

  * - *Changed At*
    - i64 (8 bytes)
    - When the weight changed, in microseconds since 1970-01-01 00:00:00 UTC.

A new file has an object for each weight, with the default weights. A file made
by an older version of vsql has none until ``SET COSTS`` changes a weight, and
a weight without an object is the default. ``SET COSTS`` creates a new version
of the object, like an ``UPDATE`` of a row, so a ``ROLLBACK`` undoes it. A name
that vsql doesn't know is ignored, so a newer version can add a weight. The
objects don't need a newer version of the file format: an older version of vsql
ignores them, and it doesn't use the weights.

Large Value Object
------------------

A Large Value Object (has the ``L`` prefix, followed by the table ID as a u64,
the *Value ID* as a u64 and the chunk number, from 0, as an i32) contains part
of a large value (see `Large Values`_): the octets from the chunk number times
the *Chunk Size*. The chunks of a value are never changed. They're created and
expired along with the version of the row that has the reference, so they are
visible to the same transactions, are undone by a ``ROLLBACK`` and are removed
at the same time. ``DROP TABLE`` expires every Large Value Object of the table.

Identity Value Object
---------------------

An Identity Value Object (has the ``I`` prefix, followed by the table ID as a
u64) contains the current value of the sequence of the identity column of the
table, the same as a `Sequence Value Object`_. The options of the sequence are
part of the column in the `Table Object`_. It's created with the table (or by
``ALTER TABLE ... ADD COLUMN``), and expired when the table or the column is
dropped. Like a sequence, the value is changed in place, but
``ALTER TABLE ... ALTER COLUMN`` creates a new version.

Table Object
------------

A Table Object (has the ``T`` prefix, followed by the table ID as a u64)
contains a table definition, as a ``CREATE TABLE`` statement:

.. code-block:: sql

  CREATE TABLE "PUBLIC"."FOO" (
    "ID" INTEGER NOT NULL,
    "BAR" CHARACTER VARYING(10),
    PRIMARY KEY ("ID")
  )

Each row of the table is a `Row Object`_ with a key of ``R``, the table ID as a
u64 and then the row ID. The row ID is the encoded ``PRIMARY KEY``, or a u64
from the *Row ID* in the `Header`_ for a table without a ``PRIMARY KEY``.
Since rows are keyed by the table ID rather than its name, a table or schema
can be renamed without changing its rows.

``ALTER TABLE ... ADD COLUMN`` replaces the definition with a new version that
has the same table ID. The new column is NULL for the existing rows (see
`Row Object`_), so they're only rewritten when its ``DEFAULT`` isn't ``NULL``.
``ALTER TABLE ... ALTER COLUMN`` only replaces the definition, the rows aren't
changed.

A constraint only has a ``CONSTRAINT "<name>"`` when its name isn't the
default for its position (``<table>_CHECK_2`` for the second ``CHECK``, see
:doc:`create-table`), such as a name that was given by the ``CREATE TABLE``,
or the name of a constraint that has moved because an earlier constraint was
dropped. A constraint without one gets the default name for its position when
the file is opened, so the name of a constraint never changes, and a table
that only has default names can still be read by older versions of vsql:

.. code-block:: sql

  CREATE TABLE "PUBLIC"."FOO" (
    "ID" INTEGER CONSTRAINT "ID_NOT_NULL" NOT NULL,
    CONSTRAINT "FOO_PK" PRIMARY KEY ("ID"),
    CHECK (ID > 0)
  )

``ALTER TABLE ... ADD CONSTRAINT`` and ``DROP CONSTRAINT`` replace the
definition. The rows are only rewritten when the ``PRIMARY KEY`` is added or
dropped, because it changes the row ID of every row.

View Object
-----------

A View Object (has the ``W`` prefix, followed by the name of the view, as it's
written in a key, such as ``PUBLIC.FOO``) contains a view definition, as a
``CREATE VIEW`` statement:

.. code-block:: sql

  CREATE VIEW "PUBLIC"."FOO" ("ID", "TOTAL") AS SELECT id, SUM(x) FROM bar GROUP BY id

It always has the names of the columns, which are fixed when the view is
created. The query is kept as it was written (including any comments and new
lines in it), so its names are resolved again each time the view is read, in
the schema of the view. Only a string with a control character (such as a
newline) is written again as a Unicode string, such as ``U&'a\000Ab'``. This
is the same string, so any version of vsql can read it.

A view with a CHECK OPTION ends with ``WITH CHECK OPTION`` (when it's
``CASCADED``) or ``WITH LOCAL CHECK OPTION``, after the query.

Function Object
---------------

A Function Object (has the ``K`` prefix, followed by the name of the function,
as it's written in a key, such as ``PUBLIC.ADD_TAX``) contains an SQL function
(see :doc:`create-function`), as a ``CREATE FUNCTION`` statement:

.. code-block:: sql

  CREATE FUNCTION "PUBLIC"."ADD_TAX"("AMOUNT" NUMERIC(10, 2)) RETURNS NUMERIC(10, 2) CONTAINS SQL RETURN amount * 1.1

It always has the names and types of the parameters and the type of the result,
and ``RETURNS NULL ON NULL INPUT`` (after ``CONTAINS SQL``) when the function
has it. The ``RETURN`` is kept as it was written, the same as the query of a
`View Object`_, so its names are resolved again each time the function is
read, in the schema of the function.

Index Object
------------

An Index Object (has the ``N`` prefix, followed by the table ID and then the
index ID, each as a u64) contains the definition of an index (see
:doc:`create-index`), as a ``CREATE INDEX`` (or ``CREATE UNIQUE INDEX``)
statement:

.. code-block:: sql

  CREATE INDEX "FOO_BAR" ON "PUBLIC"."FOO" ("BAR", "BAZ" DESC)

The index is always in the schema of the table. The table is found by the table
ID in the key, rather than the name in the statement. The index ID is issued
from the *Index ID* in the `Header`_.

The indexes of a table are expired with the table. Every transaction that
changes a row keeps the entries of every index of the table up to date, so the
entries must never miss a row that another transaction can't see yet:
``CREATE INDEX`` waits for the other transactions with changes to the table to
finish, and while an index is created or dropped (and not committed) other
transactions can't change the rows of the table (they get a ``40001`` error).

A ``UNIQUE`` constraint has its own index, and a ``FOREIGN KEY`` uses any index
with its columns (see :doc:`create-index`). These are stored like any other
index. A table from version 1 gets the index of a ``UNIQUE`` constraint the
first time it's needed, when another transaction can't have changes to the table
(otherwise it's a ``40001`` error). A file can have an index that a ``FOREIGN
KEY`` made for itself (before it stopped doing that), which is an ordinary
index.

Index Entry Object
------------------

Each row of the table has an Index Entry Object (has the ``X`` prefix) in each
index of the table. The key is the index ID as a u64, followed by the value of
each column of the index, in order, and then the row ID (the same as the end of
the key of the `Row Object`_). The value is empty.

Each value is a byte that's ``00`` for ``NULL`` (so that it sorts before any
other value), or ``01`` followed by the value encoded like a `Primary Key`_.
Every byte of a ``DESC`` column (including the first) is flipped, so that it
sorts the other way. Like a ``PRIMARY KEY``, the encoding of each value is
self-delimiting, so the entries are in order of the values of the columns, then
the row ID. Two rows with the same values have different entries.

The entries follow the versions of the row, so that each transaction finds the
version of the row that it can see:

- A row that's inserted adds an entry, and a row that's deleted expires its
  entries.

- A row that's updated expires its old entry and adds a new one only in the
  indexes that have a column whose value changed. Otherwise, the entry is the
  same for both versions of the row.

- A row that's moved (because its ``PRIMARY KEY`` changed) is deleted and
  inserted, so its entries have the new row ID.

Snapshot Object
---------------

A ``REPEATABLE READ`` transaction has a snapshot of which transactions had
committed when it started (see :doc:`mvcc`). The snapshot is published as a
Snapshot Object (has the ``P`` prefix), so that other connections don't remove
versions of rows that it can still see when they commit. The key is the
transaction ID of the transaction as a u64. The object is created by that
transaction, and removed when it commits or rolls back (or by recovery, if
the process stopped).

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Transaction ID*
    - u64 (8 bytes)
    - The ID of the transaction itself. Every transaction with a lower ID had
      committed (or rolled back) when the snapshot was taken, except for the
      *Active Transactions*.

  * - *Active Transactions*
    - u64 (8 bytes) each
    - The other transactions that were active when the snapshot was taken.
      There can be none.

Retained Version Object
-----------------------

When a transaction commits, it removes the versions of objects that it expired.
A version that a snapshot (see `Snapshot Object`_) can still see is kept
instead, and gets a Retained Version Object (has the ``G`` prefix). The key is
the ID of the transaction that expired the version as a u64, followed by the
key of the version. The value is the TID of the version as a u64.

When a ``REPEATABLE READ`` transaction ends, every version that no snapshot can
see anymore is removed, with its Retained Version Object.

Statistics Object
-----------------

A Statistics Object (has the ``A`` prefix, followed by the table ID as a u64)
contains the statistics of a table, from the last ``VACUUM ANALYZE`` of the
table (see :ref:`vacuum:Statistics`). ``VACUUM ANALYZE`` replaces it with a new
version, so a ``ROLLBACK`` undoes it, and ``DROP TABLE`` expires it.

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Rows*
    - i64 (8 bytes)
    - The number of rows of the table.

  * - *Column Count*
    - i32 (4 bytes)
    - The number of columns that follow.

  * - *Columns*
    - variable
    - For each column, in order of their names: the name of the column (its
      length as an i32, then the name), the number of ``NULL`` values (i64),
      the estimated number of distinct values (i64), whether the column has a
      range (bool), and the smallest and largest values (f64 each). The
      smallest and largest values are 0 when the column has no range.

  * - *Leaf Pages*
    - i64 (8 bytes)
    - The number of leaf pages of the rows of the table.

  * - *Depth*
    - i32 (4 bytes)
    - The number of pages from the root of the B-tree to a leaf page.

The columns have their names, rather than their positions, so the statistics of
a column are still found after another column is dropped. It doesn't need a
newer version (see `Compatibility`_): an older version of vsql ignores it, and
it doesn't change how rows are written. A Statistics Object of a table that an
older version dropped is never used, because the table ID is never used
again.

*Leaf Pages* and *Depth* were added later, so the statistics that an older
version of vsql collected don't have them. An older version doesn't read past
the columns, and a newer version reads them only when the object has them.

Write-Ahead Log
---------------

The write-ahead log makes each statement that changes the database atomic and
durable. Even if the process stops (or the power fails) part way through, the
database contains either all or none of the changes made by the statement.

While a statement is running, the pages it changes are only kept in memory.
When it finishes (still holding the exclusive lock on the database file):

1. The changed pages and the new `Header`_ are added to the end of the log,
   which is synced to the disk (with ``fsync``). This is the point where the
   statement is committed.

2. The pages and header are copied into the database file and the file is
   truncated to the number of pages. The database file is **not** synced,
   because the log has everything that hasn't reached the disk. If this fails,
   the statement still succeeds (it has been committed), and the log is copied
   again before the file is next read.

3. The *State* in the log header is changed to *Checkpointed*, and the *Tail* is
   moved to the end of the statement. This doesn't need to be synced, see below.

A statement in an explicit transaction (after ``START TRANSACTION``) doesn't need
to survive the power failing, because the transaction would be rolled back
anyway. So the log isn't synced in step 1 if every page that the statement
changes is either:

- in a frame of the log that the connection has already synced, or
- a page that was added to the file since the connection last synced the log.

If the power fails, copying the log puts each of those pages back (or truncates
the file to remove them), so the database file is the same as it was after the
last statement that was synced. Any other statement (including the ``COMMIT``)
syncs the log, which also syncs the statements before it.

A new log is started (with a new *Salt*) when the statement wouldn't fit in the
16 MiB limit, unless the log is empty. The database file is synced first, because
the statements in the log are about to be lost. Then the new log header is
synced before any frames are written, otherwise frames from the new log could
replace some of the old ones while the old header is still on the disk, which
would look like a log containing only the oldest statements. A statement larger
than 16 MiB gets a log of its own.

The whole log is copied into the database file, the file is synced and the log
is emptied (with a *Tail* of 0) in these two cases:

- Before a connection reads or changes the database file, if the *State* isn't
  *Checkpointed*. This is when a process stopped during a statement. The file
  has been kept up to date otherwise, even if it hasn't reached the disk.

- When the first connection to the database file is opened, if the *Tail* is past
  the log header. This is because the power may have failed since the last
  connection, in which case any part of the changes that weren't synced may be
  missing from the database file, even if the log header says *Checkpointed*.

The log is removed when the last connection to the database file is closed,
like SQLite removes its ``-wal`` file. The connection knows that it's the last
one when it can lock the ``.session`` file exclusively (see :doc:`mvcc`). Then,
with the database file locked exclusively, it copies the log into the database
file if the *State* isn't *Checkpointed*, syncs the database file (if the *Tail*
is past the log header) and deletes the log. If the process stops before the
log is deleted, the next connection copies it again as above. A connection that
isn't the last one leaves the log as it is, because the other connections are
still using it. The lock files are deleted too, except on Windows (see
`Overview`_).

Reading the log stops at the first frame that isn't valid, so a statement without
a valid *Commit* frame is ignored, because it didn't change the database file.
Copying statements that are already in the database file doesn't change it,
because the log has every change since the file was last synced.

The log belongs to its database file while it has statements. When moving or
copying a database file, also move or copy the log. A database file that's
replaced with an older copy (such as a backup) must have the log deleted,
otherwise the log will be copied over it.

This is about the order that a statement is made permanent. Transactions (which
may contain many statements) are still made atomic with MVCC (see :doc:`mvcc`),
and a transaction that was left behind by a process that stopped is rolled back
by the next connection.

A statement (such as a ``COMMIT``) that changes more than one database file
(catalog) uses the log of each file. The pages are added to every log first,
and only then is the *Commit* frame added to each log in turn, so failing to
write the pages of any file leaves all of them unchanged. Each log is still
recovered on its own, so if adding a *Commit* frame fails (or the process stops)
after another file has been committed, that file keeps the changes and the rest
don't.

On macOS, ``fsync`` doesn't wait for the drive to write its cache, so the steps
above may reach the disk in a different order if the power fails, unless the
``full_fsync`` connection option is used (see
:ref:`durability:Power Failures on macOS`).

The log starts with a 32 byte header:

.. list-table::
  :header-rows: 1

  * - Offset
    - Part
    - Format
    - Description

  * - 0
    - *Magic*
    - 8 bytes
    - Always ``76 73 71 6c 77 61 6c 0a`` (``vsqlwal\n``).

  * - 8
    - *Version*
    - u16 (2 bytes)
    - The version of the log format, currently 2.

  * - 10
    - *State*
    - u8 (1 byte)
    - 0 (*Committed*) when a statement is being written, and 1 (*Checkpointed*)
      once it has been copied into the database file.

  * - 11
    - *Reserved*
    - 1 byte
    - Always 0.

  * - 12
    - *Page Size*
    - u32 (4 bytes)
    - The page size of the database.

  * - 16
    - *Salt*
    - u32 (4 bytes)
    - A random number that is the start of the chain of checksums. Each log
      uses a new salt, so that frames left over from a previous log are never
      valid.

  * - 20
    - *Tail*
    - u32 (4 bytes)
    - The position to write the next statement. 0 means the log is empty, and the
      next statement starts a new one. It's only used to add to the log. The log
      is always read from the start when it's recovered.

  * - 24
    - *Tail Checksum*
    - u32 (4 bytes)
    - The checksum of the frame before *Tail*, or the *Salt* if there isn't one.

  * - 28
    - *Checksum*
    - u32 (4 bytes)
    - The CRC-32 of the first 28 bytes, with the *State*, *Tail* and *Tail
      Checksum* as 0.

Followed by frames, each with a 16 byte header and then its data:

.. list-table::
  :header-rows: 1

  * - Offset
    - Part
    - Format
    - Description

  * - 0
    - *Kind*
    - u8 (1 byte)
    - 1 for a *Page* frame, or 2 for a *Commit* frame.

  * - 1
    - *Reserved*
    - 3 bytes
    - Always 0.

  * - 4
    - *Number*
    - u32 (4 bytes)
    - For a *Page* frame, the page number. For a *Commit* frame, the total
      number of pages in the database.

  * - 8
    - *Length*
    - u32 (4 bytes)
    - The length of the data. A *Page* frame contains a whole page. A *Commit*
      frame contains the whole `Header`_.

  * - 12
    - *Checksum*
    - u32 (4 bytes)
    - The CRC-32 of the previous checksum (the *Salt* for the first frame),
      the first 12 bytes of this frame and its data.

Frames are read until one is incomplete or has the wrong checksum, which is
where a process stopped while writing the log. Only the pages up to the last
*Commit* frame are used.

Notes
-----

.. [1] See ``default_connection_options()`` in
   https://github.com/elliotchance/vsql/blob/main/vsql/connection.v.

.. [2] This is used for transaction visibility. See :doc:`mvcc`.
