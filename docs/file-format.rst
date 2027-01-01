File Format
===========

.. contents::

Overview
--------

vsql keeps the full database (the catalog) in one file. The default extension
is ``.vsql``, but you can use a different extension.

While the database is open, it has other files next to it. The name of each
file is the name of the database file (such as ``mydb.vsql``), followed by a
different extension:

.. list-table::
  :header-rows: 1

  * - File
    - What it is for

  * - ``mydb.vsql.session``
    - A lock file (see :ref:`mvcc:Crashed Transactions`). Each connection
      creates it.

  * - ``mydb.vsql.wal``
    - The `Write-Ahead Log`_. **Do not delete it**. It can contain the only
      copy of a statement that was committed when the process stopped.

  * - ``mydb.vsql.isolation``
    - A lock file for the isolation of transactions (see
      :doc:`transactions`). vsql creates it the first time that it needs the
      lock.

  * - ``mydb.vsql.isolation.queue``
    - A lock file. vsql creates it the first time that a connection waits for a
      transaction to start.

  * - ``mydb.vsql.isolation.deferred`` and
      ``mydb.vsql.isolation.deferred.queue``
    - Lock files. vsql creates them the first time that a ``SERIALIZABLE``
      transaction keeps its changes in memory until it ends.

  * - ``mydb.vsql.temporary.<id>`` and ``mydb.vsql.temporary.<id>.lock``
    - The names of the temporary objects of a connection, and a lock file (see
      :ref:`catalogs-and-schemas:Temporary Objects`). The ``<id>`` is different
      for each connection, and starts with the ID of its process. The connection
      deletes the files when it closes. If its process stopped, the next
      connection that needs the names deletes them.

The lock files are always empty, and vsql uses them only for locks. You can
delete them when no connections to the database are open.

The last connection to close deletes the log and the lock files (but not on
Windows). Thus, only the database file stays. The connection deletes each lock
file while it has an exclusive lock on it. A connection that locks a file then
makes sure that it is still the file with that name. If it is not, the
connection locked a deleted file, thus it locks the new file. On Windows, a
program can delete a locked file, thus vsql keeps the lock files.

The file has a *Header*, followed by zero or more pages. Thus, a new database
file has only a *Header* and no pages.

All pages are the same size, but you can configure the size. You cannot change
the page size after vsql creates the file (the *Header* has the page size).

There are three types of page: leaf, non-leaf and free. They can be in any
order in the file. When the file becomes larger or smaller, vsql can move or
remove pages.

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

The header is always 4 KB (4096 bytes), for all page sizes. All numbers are
big-endian, the same as in the remaining part of the file. vsql does not use
all of this space. The remaining space is reserved (see `Compatibility`_).

.. list-table::
  :header-rows: 1

  * - Offset
    - Part
    - Format
    - Description

  * - 0
    - *Magic*
    - 8 bytes
    - Always ``76 73 71 6c 0d 0a 1a 0a`` (``vsql\r\n\x1a\n``). A file that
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
    - Increases each time that the schema changes. Thus, connections know when
      to load it again.

  * - 16
    - *Page Size*
    - i32 (4 bytes)
    - The size of each page, in bytes.

  * - 20
    - *Root Page*
    - i32 (4 bytes)
    - The page number (without the header) of the root of the B-tree.

  * - 24
    - *Transaction ID*
    - u64 (8 bytes)
    - The last transaction ID that vsql issued.

  * - 32
    - *Row ID*
    - u64 (8 bytes)
    - The last row ID that vsql issued. The key of a row in a table without a
      ``PRIMARY KEY`` is a row ID. vsql never uses a row ID again.

  * - 40
    - *Active Transactions*
    - 256 x u64 (2048 bytes)
    - The IDs of the active transactions. Slots that are not used are 0.

  * - 2088
    - *Table ID*
    - u64 (8 bytes)
    - The last table ID that vsql issued. vsql never uses a table ID again.

  * - 2096
    - *Index ID*
    - u64 (8 bytes)
    - The last index ID that vsql issued. vsql never uses an index ID again.
      Version 2 added it. It was reserved, thus it is zero in an older file.

  * - 2104
    - *First Free Page*
    - i32 (4 bytes)
    - The page number of the first `Free Page`_, plus one. It is 0 when there
      are no free pages. Thus, a file from before free pages has no free
      pages.

  * - 2108
    - *Reserved*
    - 1988 bytes
    - Zero in this version of the file format. See `Compatibility`_.

Compatibility
-------------

vsql reads and writes version 17 of the file format. All versions of vsql can
open a file that an older version created. Most features do not change the
file format. The *Read Version* and *Write Version* in the `Header`_ work the
same as the read and write versions of SQLite:

- If the *Read Version* is newer than the version of the file format that vsql
  supports, vsql does not open the file. vsql cannot read some part of the
  file.

- If the *Write Version* is newer, vsql can read the file, but it cannot change
  it. Each statement that changes the file returns a ``25006`` error. The file
  uses a feature that this version of vsql cannot keep correct. For example,
  an index that vsql does not update when it inserts a row.

A new file has the two versions set to 1. A feature that needs a newer version
increases them only the first time that it is used. Thus, older versions of
vsql can still read and change a file that never uses the feature. vsql never
decreases the two versions, also if the file does not use the feature now.

.. list-table::
  :header-rows: 1

  * - Version
    - Changes

  * - 1
    - The first version.

  * - 2
    - Indexes (see `Index Object`_). The first ``CREATE INDEX`` (or the first
      index of a ``UNIQUE`` constraint) increases the *Write Version* to 2.
      The *Read Version* stays at 1, because version 1 ignores the new
      objects.

  * - 3
    - Snapshots of ``REPEATABLE READ`` transactions (see `Snapshot Object`_
      and `Retained Version Object`_). The first ``REPEATABLE READ``
      transaction increases the *Write Version* to 3. At a commit, an older
      version removes versions of rows that the snapshot needs. The *Read
      Version* stays at 1, because older versions ignore the new objects.

  * - 4
    - The ``CHARACTER LARGE OBJECT``, ``BINARY``, ``BINARY VARYING``,
      ``BINARY LARGE OBJECT``, ``DECFLOAT`` and ``INTERVAL`` types, and
      `Large Values`_. The first table with a column of one of these types
      (from a ``CREATE TABLE`` or an ``ALTER TABLE``), or the first large
      value, increases the *Read Version* and the *Write Version* to 4. An
      older version cannot read their values in a row. All of the features of
      the same release use this version.

  * - 5
    - Views (see `View Object`_). The first ``CREATE VIEW`` increases the
      *Write Version* to 5. An older version ignores the view, thus it can
      create a table with the same name. The *Read Version* does not change,
      because older versions ignore the new objects.

  * - 6
    - The ``JSON`` type (see `JSON Values`_). The first table with a ``JSON``
      column (from a ``CREATE TABLE`` or an ``ALTER TABLE``) increases the
      *Read Version* and the *Write Version* to 6. An older version cannot
      read its values in a row.

  * - 7
    - A ``JSON`` column in an index. The first index with a ``JSON`` column
      (from a ``CREATE INDEX`` or a ``UNIQUE`` constraint) increases the
      *Read Version* and the *Write Version* to 7. An older version reads and
      writes a different key for a ``JSON`` (see `Primary Key`_). A
      ``PRIMARY KEY`` or ``FOREIGN KEY`` with a ``JSON`` column does not need
      this, because an older version does not accept the definition of its
      table.

  * - 8
    - SQL/JSON datetimes in a ``JSON`` value (tag 38 of `JSON Values`_). The
      first row with a ``JSON`` value that has a datetime increases the
      *Read Version* and the *Write Version* to 8. An older version cannot
      read the value.

  * - 9
    - Collations (see `Collation Object`_). The first ``CREATE COLLATION``
      increases the *Write Version* to 9. An older version does not drop the
      collation with its schema. The *Read Version* does not change, because
      an older version ignores the new objects. A column with a collation is
      new syntax, thus an older version does not accept its table.

  * - 10
    - Character sets (see `Character Set Object`_). The first
      ``CREATE CHARACTER SET`` increases the *Write Version* to 10. An older
      version ignores the character set, and a ``DROP SCHEMA`` does not remove
      it. An older version can still read a file that has only character sets.
      The first table or view that uses one (in a column type, a ``CHECK``, a
      ``DEFAULT`` or a query) also increases the *Read Version* to 10. An
      older version cannot parse its definition.

  * - 11
    - Translations (see `Translation Object`_). The first
      ``CREATE TRANSLATION`` increases the *Write Version* to 11. An older
      version ignores the translation, and a ``DROP SCHEMA`` does not remove
      it. The *Read Version* does not change. An older version ignores the new
      objects, and it cannot parse a view that uses one.

  * - 12
    - The default character set of a schema (see `Schema Object`_). The first
      ``CREATE SCHEMA`` with a ``DEFAULT CHARACTER SET`` other than ``UTF8``
      increases the *Write Version* to 12. An older version creates a column
      of the schema without the character set. It also increases the
      *Read Version* to 10, because version 10 is the first version that can
      parse it.

  * - 13
    - SQL functions (see `Function Object`_). The first ``CREATE FUNCTION``
      with a ``RETURN`` increases the *Write Version* to 13. An older version
      ignores the function, thus it can drop or change an object that the
      function uses. The *Read Version* does not change, because older
      versions ignore the new objects.

  * - 14
    - Domains (see `Domain Object`_). The first ``CREATE DOMAIN`` raises the
      *Read Version* and the *Write Version* to 14. An older version cannot
      read a table that uses a domain as the type of a column.

  * - 15
    - User-defined casts (see `Cast Object`_). The first ``CREATE CAST``
      raises the *Write Version* to 15. An older version ignores the cast.
      Thus, it would use the built-in ``CAST`` in a ``CHECK`` that uses the
      cast. The *Read Version* does not change, because older versions ignore
      the new objects.

  * - 16
    - SQL procedures (see `Procedure Object`_). The first ``CREATE PROCEDURE``
      increases the *Write Version* to 16. An older version ignores a procedure,
      so it could drop an object that the procedure uses. An older version can
      still read the file.

  * - 17
    - Distinct types. The first ``CREATE TYPE`` increases the *Read Version* and
      the *Write Version* to 17. An older version finds a domain, not a distinct
      type, for the type of a column. Thus, it would read the wrong values.

A `Free Page`_ does not need a newer version:

- An older version of vsql never gets to a free page from the B-tree.
- An older version writes the *First Free Page* back with no change (it is in
  the old *Reserved* space). Thus, the list is still correct when a newer
  version uses it again.
- An older version adds pages only to the end of the file.

These rules keep changes compatible:

1. The *Magic*, *Read Version* and *Write Version* never move. Thus, all
   versions of vsql can examine them.

2. New fields of the header go in the *Reserved* space, which is zero until a
   version adds a field. vsql writes the reserved space back with no change.
   Thus, when an older version changes the file, a field of a newer version
   stays.

3. vsql keeps schema objects, such as tables, as SQL (see `Schema Objects`_).
   Most features that add to a definition, such as ``DEFAULT`` or ``CHECK``,
   only need more SQL, not a new layout. This does not increase the
   *Read Version*. An older version cannot parse the new syntax, thus it
   already does not open the file. (vsql parses each definition when it opens
   the file.)

4. If an item can have a description that is separate from its object, keep
   it as a new object with a new key prefix (see `Object`_). Do not add
   it to the definition of its object. For example, vsql can keep constraints
   as ``ALTER TABLE ... ADD CONSTRAINT`` statements. Older versions ignore key
   prefixes that they do not know. Thus, this increases only the
   *Write Version*, or nothing if it does not change how vsql writes rows.

5. A change to how vsql encodes values, such as a new data type, must increase
   the *Read Version* when a table that uses it is created. vsql never
   changes an encoding that exists.

Page
----

All page types (the *Kind*) have the same structure: a 16 byte *Page Header*,
followed by the *Data*. The format of the data is different for each *Kind*.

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
    - Always 0. Reserved for changes to the layout of one page.

  * - 2
    - *Used*
    - u16 (2 bytes)
    - The number of bytes that the page uses, with the *Page Header*.

  * - 4
    - *Checksum*
    - u32 (4 bytes)
    - Always 0. Reserved to find torn or corrupt pages.

  * - 8
    - *Log Sequence Number*
    - u64 (8 bytes)
    - Always 0. Reserved for a write-ahead log. The `Write-Ahead Log`_ does
      not use it.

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

The maximum value of *Used* is 65535. Thus, this is also the maximum size of a
page. The default page size for new files is 16384 bytes (before v1.11, it was
4096 bytes). [1]_

Each version of vsql reads the page size from the *Header*. Thus, each version
can open a file with pages of any size. A file always keeps the page size that
it had when vsql created it.

Thus, an empty page has a *Used* of 16, and a full page has a *Used* that is
equal to the page size.

Leaf Page
---------

The *Page Header* has a *Kind* of ``0``.

The *Data* contains zero or more objects. A page with no objects is valid, but
vsql removes such a page from the B-tree (see `Free Page`_).

Each `Object`_ can have a different length. Its length must be equal to or
less than the page size, minus 16. vsql keeps an object that is larger than
half a page as `Blob Object`_\ s, and the *Object* refers to them.

The objects in a page are in the order of their keys. The space that is not
used is always after the data. Do not think that the space that is not used
contains only zeros. For example, a leaf page of 4096 bytes that contains three
objects:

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
    - Not used
    - 3117 bytes

Non-leaf Page
-------------

A non-leaf page is almost the same as a `Leaf Page`_. But its objects are
pointers to other pages. The *Value* of each *Object* is an i32, which is the
number of a `Leaf Page`_. For example, a non-leaf page of 4096 bytes that
contains three objects:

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
    - Not used
    - 3976 bytes

The objects in a non-leaf page are in the order of their *Key*. This makes
scans (such as range queries) faster:

- The *Key* of a pointer is a lower bound of the keys in its `Leaf Page`_.
  It is more than the keys in the page before it.
- It does not have to be a key in the page. When a leaf page splits, vsql
  makes the pointer to the new page from the start of its first *Key*. It is
  the shortest start that is more than the last *Key* of the page before it.

Thus, the non-leaf pages stay small when the keys are long (such as paths).
This example shows how a `Non-leaf Page`_ refers to a `Leaf Page`_ (the keys
are text, to keep them short):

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

All keys from ``apple`` up to ``m`` (but not ``m``) are in page 234. The keys
from ``m`` (such as ``mango``, the first *Key* of page 345) are in page 345.

When the B-tree becomes larger, a search can go through many non-leaf pages in
this way. The search always ends at a leaf page. The parent of a non-leaf page
(which must also be a non-leaf page) uses the first *Key* in the child page.

In files from older versions of vsql, the pointers have the full first *Key* of
each page. The two types of pointer can be in the same file, and all versions
of vsql can read and change it.

Free Page
---------

A page that is not in the B-tree is a free page. vsql uses it again for the
next page that it needs, before it makes the file longer. The free pages are a
list that starts at the *First Free Page* in the `Header`_. A free page has a
*Used* of 16 (it has no objects). Its *Data* starts with the page number of the
next free page (i32), or -1 for the last free page.

vsql removes a leaf page from the B-tree when it removes the last object in it.
This occurs at a ``COMMIT`` or ``ROLLBACK``, or when vsql removes a large
value. Thus, the file does not become larger when you delete rows and add other
rows.

If a leaf page is less than a quarter full, vsql merges it with the page
before it if they fit in one page. (For the first page of its parent, vsql uses
the page after it.) vsql removes the page that becomes empty. vsql removes a
non-leaf page when it has no pointers, but not the root page.

Only :doc:`vacuum` makes a file shorter. Otherwise, the free pages stay in the
file until vsql uses them again.

Object
------

Objects can be of different types. The first byte of the *Key* gives the type,
and thus how vsql encodes and decodes the object. vsql ignores an object with a
first byte that is not in this list. Thus, a newer version can add types of
objects (see `Compatibility`_):

.. list-table::
  :header-rows: 1

  * - First Byte
    - Object Type

  * - ``A``
    - `Statistics Object`_

  * - ``B``
    - `Blob Object`_

  * - ``C``
    - `Cost Object`_

  * - ``D``
    - `Domain Object`_

  * - ``E``
    - `Property Object`_

  * - ``F``
    - `Fragment Object`_

  * - ``G``
    - `Retained Version Object`_

  * - ``H``
    - `Character Set Object`_

  * - ``I``
    - `Identity Value Object`_

  * - ``J``
    - `Procedure Object`_

  * - ``K``
    - `Function Object`_

  * - ``L``
    - `Large Value Object`_

  * - ``M``
    - `Distinct Type Object`_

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

  * - ``Y``
    - `Cast Object`_

All objects have this layout. All parts other than the *Key* and the *Value*
are metadata, which is 23 bytes in total:

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Length*
    - i32 (4 bytes)
    - The total length of the object (with the metadata).

  * - *TID*
    - u64 (8 bytes)
    - The ID of the transaction that created this object. [2]_

  * - *XID*
    - u64 (8 bytes)
    - The ID of the transaction that expired this object. [2]_

  * - *Key Len*
    - i16 (2 bytes)
    - The number of bytes in the *Key*.

  * - *Key*
    - *Key Len* bytes
    - The key. The first byte is the type of the object (see above).

  * - *Ref*
    - bool (1 byte)
    - When ``true``, the *Value* refers to blob objects. See `Blob Object`_.

  * - *Value*
    - The remaining part of the object
    - Different for each type of object.

Thus, the length of the *Value* is (*Length* - 23 - *Key Len*). For example,
an object of 230 bytes with a 4 byte *Key*:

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

When vsql adds an object that is larger than half a page, it splits the
object into *blob* (B) and *fragment* (F) objects. Two versions of the same
key must always fit into the same page, with their blob and fragment objects.
Thus, the limit is half a page, not a full page. An example is
the row before and after an ``UPDATE`` that is not committed.

vsql divides all of the bytes of the original object (with its metadata, see
`Object`_), in order:

- Into blob objects that are each as large as possible, but not larger than
  half a page.
- Then into a fragment object that contains the remaining data. The fragment
  is optional, because the object can fit exactly in a number of blob
  objects.

Then vsql replaces the original object with a reference to them, which has
the same key. If the original object has the key *K*, vsql keeps it as:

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

The blob and fragment objects have the *TID* of the original object. When you
delete the object, vsql expires only the reference, and removes the blob and
fragment objects with it. When vsql reads the object, it replaces the
reference with the original object, which it makes again from the blob and
fragment objects.

Fragment Object
---------------

A fragment object (with the prefix ``F``) contains a part of the data of a
large object that vsql split. See `Blob Object`_.

Row Object
----------

A Row Object (with the prefix ``R``) contains a row of a table:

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

If a row has fewer columns than the table, vsql wrote the row before the
remaining columns existed. These columns are ``NULL``. vsql ignores the values
after the last column of the table. Thus, you can add columns to a table (or
remove them from the end of a table), and vsql does not write its rows again.

For the details of how vsql encodes each value, see ``Row.bytes()`` and
``new_row_from_bytes()`` in the code.

Large Values
^^^^^^^^^^^^

vsql writes a character string or a binary string (of all of these types) as a
4 byte length and its octets. vsql keeps a string that is longer than a quarter
of the page size (1024 bytes for a page of 4096 bytes) outside of the row, in
`Large Value Object`_\ s. Thus, a read of the row (such as for a table scan)
does not read the string. The row then has a reference in its place:

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Marker*
    - i32 (4 bytes)
    - Always -1, in the position of the length. A length cannot be negative.

  * - *Value ID*
    - u64 (8 bytes)
    - The ID of the value. vsql issues it from the same counter as the
      *Row ID* in the `Header`_.

  * - *Octets*
    - i32 (4 bytes)
    - The length of the value in octets.

  * - *Characters*
    - i32 (4 bytes)
    - The length of the value in characters. For a binary string, it is the same
      as *Octets*.

  * - *Chunk Size*
    - i32 (4 bytes)
    - The number of octets in each Large Value Object, except the last.

Each value shows if it is in the row or if it is a reference. Thus, the limit
and the chunk size can change (also for each value), and the file format does
not change.

When vsql changes a row, the row keeps the reference of a large value that
does not change. Thus, vsql does not copy the value. vsql expires a large value
with the version of its row, when the value is replaced or the row is deleted.
When vsql copies a large value to a different row (or table), it keeps the
value again for that row.

JSON Values
^^^^^^^^^^^

vsql writes a ``JSON`` value the same as a binary string. It is a 4 byte
length and its octets, or a reference to a `Large Value Object`_ when it is
long. The
octets are a binary encoding of the value. Thus, vsql does not parse the value
again when it reads it. The first octet is the *Format*:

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
same values as the *Format*\ s 0 to 31, thus they also have no more octets.
The other tags start at 32. All numbers are big-endian:

.. list-table::
  :header-rows: 1

  * - Tag
    - Value
    - Format after the tag

  * - 32
    - An exact number without a fraction, such as ``-12``, that fits in a
      ``BIGINT`` (and is not 0 to 9).
    - i64 (8 bytes)

  * - 33
    - Any other exact number, such as ``1.50`` or
      ``123456789012345678901234567890``.
    - u32 (4 bytes) length, and then the characters of the number, as it was
      written. It keeps all of its digits. Thus, ``1.50`` is not ``1.5``.

  * - 34
    - An approximate number, which is a number with an exponent, such as
      ``1e2``.
    - f64 (8 bytes)

  * - 35
    - A string that is not empty.
    - u32 (4 bytes) length in octets, and then the string in UTF-8, without
      escapes.

  * - 36
    - An array that is not empty.
    - In this order:

      - u32 (4 bytes) *Size*, the number of octets after it.
      - u32 (4 bytes) *Count* of elements.
      - A u32 (4 bytes) *Offset* for each element (from the first element).
      - Each element as a *Node*.

  * - 37
    - An object that is not empty.
    - In this order:

      - u32 (4 bytes) *Size*, the number of octets after it.
      - u32 (4 bytes) *Count* of members.
      - A u32 (4 bytes) *Offset* for each member (from the first member).
      - Each member: a u32 (4 bytes) length, the key in UTF-8, and the value
        as a *Node*.

  * - 38
    - An SQL/JSON datetime, such as the result of ``datetime()`` in a path.
      JSON text does not have datetimes, but a ``JSON`` value can.
    - In this order:

      - u8 (1 byte) type: 0 is ``DATE``, 1 is ``TIME WITHOUT TIME ZONE``, 2
        is ``TIME WITH TIME ZONE``, 3 is ``TIMESTAMP WITHOUT TIME ZONE`` and
        4 is ``TIMESTAMP WITH TIME ZONE``.
      - u8 (1 byte) precision.
      - The datetime, the same as in a row: an i64 (8 bytes) with each field
        at a fixed position.
      - For a type ``WITH TIME ZONE``, an i16 (2 bytes) time zone in
        minutes.

With the *Offset*\ s, a reader can go to an element of an array, or find a
member of an object. It does not have to read the nodes before it.

The members of an object are in the order of the JSON text. But their *Offset*\ s are in the
order of their keys (octet by octet). Thus, a binary search can find a key. An
object can have more than one member with the same key. These members keep
their order.

Primary Key
^^^^^^^^^^^

For a table with a ``PRIMARY KEY``, the *Row ID* (which is also at the end of
the key of the row) is the value of each column in the ``PRIMARY KEY``. The
values are one after the other, in the order of the ``PRIMARY KEY``. vsql
encodes each value so that the order of the bytes is the same as the order of
the values. Thus, the rows are in the order of their ``PRIMARY KEY``, and vsql
can read a range of keys without a read of the full table.

.. list-table::
  :header-rows: 1

  * - Type
    - Encoding

  * - ``SMALLINT``, ``INTEGER``, ``BIGINT``
    - Big-endian, 2, 4 and 8 bytes, with the sign bit flipped. Thus,
      negative values come before positive values. For example, the
      ``INTEGER`` values -1, 0 and 1 are ``7fffffff``, ``80000000`` and
      ``80000001``.

  * - ``BOOLEAN``
    - One byte, 1 for ``FALSE`` and 2 for ``TRUE``.

  * - ``REAL``, ``DOUBLE PRECISION``
    - The IEEE 754 bits, big-endian, 4 and 8 bytes. A positive number has the
      sign bit flipped, and a negative number has all of its bits flipped.
      vsql writes -0 as 0, because they are equal.

  * - ``NUMERIC``, ``DECIMAL``
    - The sign, the exponent and the significant digits (see
      `Numeric Keys`_).

  * - ``CHARACTER``, ``CHARACTER VARYING``
    - The UTF-8 bytes of the string, with a mark after each space (see
      `Character Keys`_).

  * - ``DATE``, ``TIME WITHOUT TIME ZONE``, ``TIMESTAMP WITHOUT TIME ZONE``
    - The value in the internal datetime format (the same number that vsql
      compares) as an 8 byte integer (the same as ``BIGINT``).

  * - ``TIME WITH TIME ZONE``, ``TIMESTAMP WITH TIME ZONE``
    - The number of microseconds in UTC as an 8 byte integer (the same as
      ``BIGINT``). Thus, equal values in different time zones have the same
      key. The row keeps the time zone.

  * - ``BINARY``, ``BINARY VARYING``
    - Each octet, with ``00`` written as ``00 ff``, then ``00 00``. A binary
      string that is the start of a longer string sorts before it. For example,
      ``X'0100'`` is ``01 00 ff 00 00``.

  * - ``DECFLOAT``
    - The same as ``NUMERIC``, from the significant digits and the exponent.
      Thus, 1.5 and 1.50 have the same key.

  * - ``INTERVAL``
    - The number of months (for a year-month interval) or microseconds (for a
      day-time interval) as an 8 byte integer (the same as ``BIGINT``).

  * - ``JSON``
    - One byte for the kind of the value, and then the value. Equal values
      have the same key, such as ``1.5`` and ``1.50``, or two objects with
      the same members in a different order:

      - ``01``: the JSON ``null``.
      - ``02``: a string, then its UTF-8 bytes (the same as ``BINARY``).
      - ``03``: a number, then the number (the same as ``NUMERIC``). An
        approximate number uses the shortest exact number with the same
        value. Thus, ``1e-1`` is the same as ``0.1``.
      - ``03 03``: an SQL/JSON datetime. Then ``01`` for a ``TIME``, or ``02``
        for a ``DATE`` or ``TIMESTAMP``. Then the microseconds since
        1970-01-01 00:00:00 UTC as an 8 byte integer (the same as ``BIGINT``).
        A ``TIME`` is only the time of day. A datetime without a time zone is
        in UTC. A number never starts with ``03``, thus a datetime comes after
        all numbers.
      - ``04``: ``false``, and ``05``: ``true``.
      - ``06``: an array, then each element (each a key like this one), then
        ``00``.
      - ``07``: an object, then each member, then ``00``. A member is its key
        (like ``BINARY``), then its value (a key like this one). The members
        are sorted by these bytes.

      For example, ``[1.5, "a"]`` is ``06 03 02 8001 02 06 00 02 61 00 00 00``.

Numeric Keys
""""""""""""

The key of a ``NUMERIC`` or ``DECIMAL`` has these parts, in this order:

#. One byte for the sign (0 negative, 1 zero, 2 positive). A zero has nothing
   more.
#. The exponent as a 2 byte integer (the same as ``SMALLINT``).
#. Each significant digit plus 1, as a byte, without the zeros at the start or
   at the end.
#. A 0 byte.

The exponent is the number of digits before the decimal point. For a number
less than 1, it is minus the number of zeros after the decimal point. For a
negative number, all of the bytes after the sign are flipped. For example, 1.5
and 1.50 are both ``02 8001 02 06 00``, and 0.05 is ``02 7fff 06 00``.

The digits are of the value truncated to 2 × *s* + 3 decimal places, where *s*
is the scale. Now, a value always has exactly *s* decimal places, thus this
does not change its digits. But in files from older versions, a ``DECIMAL`` can
have more digits than its scale (such as 123/500 in a ``DECIMAL(3, 2)``). The
truncation keeps those values different.

Character Keys
""""""""""""""

The key of a ``CHARACTER`` or ``CHARACTER VARYING`` is the UTF-8 bytes of the
string, without the spaces at the end (because 'a' is equal to 'a '):

- After each space is ``02`` if the next character that is not a space sorts
  after a space. It is ``00`` if that character sorts before a space (such as a
  tab).
- The string ends with ``20 01``.

This sorts the same as a comparison of the strings, with spaces added to the
shorter string. For example, 'a b' is ``61 20 02 62 20 01``.

A column with a case-insensitive collation (such as ``UCS_BASIC_CI``) has the
simple case folding of the string. Thus, 'A' and 'a' have the same key. A
column with a ``NO PAD`` collation (such as ``UCS_BASIC_NO_PAD``) keeps the
spaces at the end, and its key is the same as for a ``BINARY VARYING``. The row
has the string as it was inserted.

A ``CHARACTER LARGE OBJECT`` or ``BINARY LARGE OBJECT`` cannot be in a
``PRIMARY KEY``, a ``UNIQUE`` or ``FOREIGN KEY`` constraint, or an index.

The encoding of each type that a newer version adds must also keep the order
of the values. It must also be self-delimiting (a reader can find the length
from the bytes). Thus, in a ``PRIMARY KEY`` with more than one column, the
values of the columns can be one after the other and still be in order.

Schema Objects
--------------

vsql keeps the definition of each schema object as the SQL statement that
creates it, the same as SQLite. The schema objects are schemas, collations,
character sets, translations, sequences, domains, distinct types, tables, views,
functions, procedures, casts and indexes. When vsql opens the file, it parses the
statements to make the schema in memory again.

vsql writes the SQL so that it has the same meaning in all versions of vsql:

- Each name is a delimited identifier (``"PUBLIC"."FOO"``). Thus, case folding
  and new reserved words do not change it.

- Names do not have the catalog, because the catalog is the file.

- Data types are written in full, such as ``TIMESTAMP(0) WITHOUT TIME ZONE``.
  They do not use the defaults.

The ``DEFAULT`` of a column and the expression of a generated column are
different. vsql keeps them as they were written (with all of their comments
and new lines), because the ``INFORMATION_SCHEMA`` shows them in that form.
They are still SQL, thus the layout did not change. A table that an older
version of vsql created has them in the form that vsql printed them. That
version did not keep the text as it was written.

Schema Object
-------------

A Schema Object (with the prefix ``S``) contains the definition of a schema,
as a ``CREATE SCHEMA`` statement:

.. code-block:: sql

  CREATE SCHEMA "PUBLIC"

If the default character set of a schema is not ``UTF8``, it is after the
name. It has the same form as the ``CHARACTER SET`` of a column:

.. code-block:: sql

  CREATE SCHEMA "S" DEFAULT CHARACTER SET SQL_CHARACTER

Collation Object
----------------

A Collation Object (with the prefix ``O``, followed by the name of the
collation as it is in a key, such as ``PUBLIC.CI``) contains a collation, as a
``CREATE COLLATION`` statement:

.. code-block:: sql

  CREATE COLLATION "PUBLIC"."CI" FOR "UTF8" FROM "INFORMATION_SCHEMA"."UCS_BASIC_CI" NO PAD

The ``FROM`` is always ``UCS_BASIC`` or ``UCS_BASIC_CI``, and the statement
always has the pad characteristic. Thus, a collation does not depend on a
different collation. vsql reads the collations before the tables, because the
tables can use them (as ``COLLATE "PUBLIC"."CI"`` after the data type of a
column).

Character Set Object
--------------------

A Character Set Object (with the prefix ``H``) contains the definition of a
character set, as a ``CREATE CHARACTER SET`` statement. The character set after
``GET`` is always a predefined character set, because a copy of a copy is a
copy of the predefined character set:

.. code-block:: sql

  CREATE CHARACTER SET "PUBLIC".LATIN GET INFORMATION_SCHEMA.UTF8

A character string type in a table has the character set that it was created
with, if it has one. A character set that was created has its schema, such as
``VARCHAR(10) CHARACTER SET "PUBLIC".LATIN``.

Translation Object
------------------

A Translation Object (with the prefix ``U``) contains the definition of a
translation, as a ``CREATE TRANSLATION`` statement. Each name is in full. The
source is a function with its argument types, or a translation of the
``INFORMATION_SCHEMA``. This is because a copy of a translation has the source
of the translation that it is a copy of:

.. code-block:: sql

  CREATE TRANSLATION "PUBLIC"."UP" FOR "INFORMATION_SCHEMA".UTF8
    TO "PUBLIC".LATIN FROM "INFORMATION_SCHEMA"."UPPERCASE"
  CREATE TRANSLATION "PUBLIC"."T" FOR "INFORMATION_SCHEMA".UTF8
    TO "INFORMATION_SCHEMA".UTF8 FROM FUNCTION "VSQL"."F"(CHARACTER VARYING(10))

Each statement is on one line.

Sequence Object
---------------

A Sequence Object (with the prefix ``Q``) contains the definition of a
sequence, as a ``CREATE SEQUENCE`` statement. It does not contain the next
value (see `Sequence Value Object`_):

.. code-block:: sql

  CREATE SEQUENCE "PUBLIC"."SEQ1"
    AS SMALLINT
    START WITH 10
    INCREMENT BY 5
    MINVALUE 10

The statement has the ``AS`` only when the data type is not ``BIGINT``. A
sequence without an ``AS`` is a ``BIGINT`` (also a sequence from an older
version of vsql). ``ALTER SEQUENCE ... RESTART`` goes back to the
``START WITH``. Older versions of vsql did not write it. Without it, the start
value is the ``MINVALUE`` (or the ``MAXVALUE`` for a descending sequence), or
otherwise 1.

Sequence Value Object
---------------------

A Sequence Value Object (with the prefix ``V``) contains the current value of
a sequence (as an i64). Two bools follow it:

#. True when the current value is the last value of the sequence, because the
   increment would go out of the range of a ``BIGINT``.
#. True when ``NEXT VALUE FOR`` did not return the current value plus the
   increment yet (a new sequence, or a sequence that was restarted).
   Otherwise, the current value is the last value that was returned.

vsql writes each bool only when it, or the bool after it, is true. Thus, they
are false if the object is shorter. Older versions of vsql did not write the
second bool.

``NEXT VALUE FOR`` is not part of the transaction (vsql never gives a value
two times, also if the transaction rolls back). Thus, it changes the value of
the visible version where it is, and does not change its *TID* or *XID*. But
``CREATE SEQUENCE``, ``DROP SEQUENCE`` and an ``ALTER SEQUENCE`` that changes
the value (such as ``RESTART``) create or expire versions, the same as all
other objects. Thus, a ``ROLLBACK`` undoes them.

Cost Object
-----------

A Cost Object (with the prefix ``C``, followed by the name of the weight, such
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

A new file has an object for each weight, with the default weights. A file
from an older version of vsql has no objects until ``SET COSTS`` changes a
weight. A weight without an object has its default value.

``SET COSTS`` creates
a new version of the object, the same as an ``UPDATE`` of a row. Thus, a
``ROLLBACK`` undoes it. vsql ignores a name that it does not know. Thus, a
newer version can add a weight. The objects do not need a newer version of the
file format. An older version of vsql ignores them, and does not use the
weights.

Large Value Object
------------------

A Large Value Object contains a part of a large value (see `Large Values`_).
Its key is the prefix ``L`` and then:

- The table ID as a u64.
- The *Value ID* as a u64.
- The chunk number (from 0) as an i32.

The part starts at the chunk number times the *Chunk Size*.

vsql never changes the chunks of a value. vsql
creates and expires them with the version of the row that has the reference.
Thus, the same transactions see them, a ``ROLLBACK`` undoes them, and vsql
removes them at the same time. ``DROP TABLE`` expires all of the Large Value
Objects of the table.

Identity Value Object
---------------------

An Identity Value Object (with the prefix ``I``, followed by the table ID as a
u64) contains the current value of the sequence of the identity column of the
table, the same as a `Sequence Value Object`_. The options of the sequence are
part of the column in the `Table Object`_. vsql creates it with the table (or
with ``ALTER TABLE ... ADD COLUMN``), and expires it when you drop the table
or the column. The same as for a sequence, vsql changes the value where it is.
But ``ALTER TABLE ... ALTER COLUMN`` creates a new version.

Table Object
------------

A Table Object (with the prefix ``T``, followed by the table ID as a u64)
contains the definition of a table, as a ``CREATE TABLE`` statement:

.. code-block:: sql

  CREATE TABLE "PUBLIC"."FOO" (
    "ID" INTEGER NOT NULL,
    "BAR" CHARACTER VARYING(10),
    PRIMARY KEY ("ID")
  )

Each row of the table is a `Row Object`_. Its key is ``R``, the table ID as a
u64, and then the row ID. The row ID is the encoded ``PRIMARY KEY``. For a
table without a ``PRIMARY KEY``, it is a u64 from the *Row ID* in the
`Header`_. The key of a row has the table ID, not the name of the table. Thus,
you can rename a table or a schema, and its rows do not change.

``ALTER TABLE ... ADD COLUMN`` replaces the definition with a new version that
has the same table ID. The new column is ``NULL`` for the rows that exist (see
`Row Object`_). Thus, vsql writes them again only when the ``DEFAULT`` of the
column is not ``NULL``. ``ALTER TABLE ... ALTER COLUMN`` replaces only the
definition, and the rows do not change.

A constraint has a ``CONSTRAINT "<name>"`` only when its name is not the
default name for its position (``<table>_CHECK_2`` for the second ``CHECK``,
see :doc:`create-table`). For example, a name that the ``CREATE TABLE`` gave,
or the name of a constraint that moved because an earlier constraint was
dropped. When vsql opens the file, a constraint without a name gets the
default name for its position. Thus, the name of a constraint never changes,
and older versions of vsql can still read a table that has only default names:

.. code-block:: sql

  CREATE TABLE "PUBLIC"."FOO" (
    "ID" INTEGER CONSTRAINT "ID_NOT_NULL" NOT NULL,
    CONSTRAINT "FOO_PK" PRIMARY KEY ("ID"),
    CHECK (ID > 0)
  )

A column that uses a domain has the name of the domain, not its data type. The
data type is only in the `Domain Object`_. The table has its own copy of the
default and the constraints of the domain. In the copy of a ``CHECK``, the name of
the column replaces ``VALUE``. For example, this is a table with two columns that
use the domain ``AGE``:

.. code-block:: sql

  CREATE TABLE "PUBLIC"."PEOPLE" (
    "AGE" "PUBLIC"."AGE" DEFAULT 1 NOT NULL,
    "OTHER" "PUBLIC"."AGE" DEFAULT 5 NOT NULL,
    CHECK (AGE > 0),
    CHECK (OTHER > 0)
  )

``ALTER TABLE ... ADD CONSTRAINT`` and ``DROP CONSTRAINT`` replace the
definition. vsql writes the rows again only when you add or drop the
``PRIMARY KEY``, because it changes the row ID of each row.

View Object
-----------

A View Object (with the prefix ``W``, followed by the name of the view as it is
in a key, such as ``PUBLIC.FOO``) contains the definition of a view, as a
``CREATE VIEW`` statement:

.. code-block:: sql

  CREATE VIEW "PUBLIC"."FOO" ("ID", "TOTAL") AS SELECT id, SUM(x) FROM bar GROUP BY id

It always has the names of the columns, which do not change after vsql creates
the view. vsql keeps the query as it was written (with all of its comments and
new lines). Thus, vsql finds its names again each time that it reads the view,
in the schema of the view. vsql writes only a string with a control character
(such as a newline) in a different form, as a Unicode string, such as
``U&'a\000Ab'``. This is the same string, thus all versions of vsql can read
it.

A view with a ``CHECK OPTION`` ends with ``WITH CHECK OPTION`` (when it is
``CASCADED``) or ``WITH LOCAL CHECK OPTION``, after the query.

Function Object
---------------

A Function Object (with the prefix ``K``, followed by the name of the function
as it is in a key, such as ``PUBLIC.ADD_TAX``) contains an SQL function (see
:doc:`create-function`), as a ``CREATE FUNCTION`` statement:

.. code-block:: sql

  CREATE FUNCTION "PUBLIC"."ADD_TAX"("AMOUNT" NUMERIC(10, 2)) RETURNS NUMERIC(10, 2) CONTAINS SQL RETURN amount * 1.1

It always has the names and types of the parameters, and the type of the
result. It has ``RETURNS NULL ON NULL INPUT`` (after ``CONTAINS SQL``) when the
function has it, and ``SQL SECURITY INVOKER`` or ``SQL SECURITY DEFINER``
(after that) when the function has a <rights clause>. vsql keeps the ``RETURN``
as it was written, the same as the query of a `View Object`_. Thus, vsql finds
its names again each time that it reads the function, in the schema of the
function.

Property Object
---------------

A Property Object (with the prefix ``E``) contains one property of an object. A
property is a value that is not in the definition of the object, such as when
the object was created. ``VSQL.OBJECT_PROPERTY_TYPES`` describes each property,
and ``VSQL.OBJECT_PROPERTIES`` has their values (see :doc:`vsql-schema`). The key
has these parts after the prefix:

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Owner Key Length*
    - u16 (2 bytes)
    - The number of octets in *Owner Key*.

  * - *Owner Key*
    - Octets
    - The key of the object that has the property, such as the key of a
      `Function Object`_.

  * - *Owner TID*
    - u64 (8 bytes)
    - The TID of the object that has the property.

  * - *Name*
    - UTF-8
    - The name of the property, such as ``CREATED``. The owner of a property of
      a column is the table. Its name starts with the name of the column in
      double quotes and a period, such as ``"PRICE".COMMENT``.

The value has these parts:

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Type*
    - u8 (1 byte)
    - The data type of the property.

  * - *Property Value*
    - Octets
    - Different for each *Type*.

These are the types:

.. list-table::
  :header-rows: 1

  * - Type
    - Data Type
    - *Property Value*

  * - 1
    - ``CHARACTER VARYING``
    - UTF-8, without a length.

  * - 2
    - ``TIMESTAMP(6) WITH TIME ZONE``
    - The 10 bytes that a `Row Object`_ has for the same value.

vsql creates the properties of an object with the object (or with ``COMMENT``),
and expires them with the object. Thus, a ``ROLLBACK`` undoes them. A statement
that replaces the version of the object, such as ``ALTER TABLE``, creates the
properties again with the new *Owner TID*.

A new property does not need a new object or a newer version (see
`Compatibility`_), because an older version of vsql ignores a Property Object.
vsql also ignores a property with a *Type* that it does not know. An object from
an older version has no properties. An older version also leaves the properties
when it drops the object. The key has the TID of the object, so vsql never uses
those properties for a new object with the same name.

Cast Object
-----------

A Cast Object (with the prefix ``Y``, and then the source and target data types)
contains a user-defined cast (see :doc:`create-cast`), as a ``CREATE
CAST`` statement:

.. code-block:: sql

  CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH"

The data types do not have a length or precision, because a cast is for all of the
values of its type. For example, ``CHARACTER VARYING(10)`` is ``CHARACTER
VARYING``. ``BINARY VARYING`` has the maximum length, because it needs one. An
interval keeps its qualifier. A distinct type has its name. A cast function that is
an SQL function, or a routine of the ``VSQL`` schema, has the name of the schema.

Procedure Object
----------------

A Procedure Object (with the prefix ``J``, followed by the name of the
procedure, such as ``PUBLIC.ADD_ITEM``) contains an SQL procedure (see
:doc:`create-procedure`), as a ``CREATE PROCEDURE`` statement:

.. code-block:: sql

  CREATE PROCEDURE "PUBLIC"."ADD_ITEM"("X" INTEGER) MODIFIES SQL DATA INSERT INTO items (x) VALUES (x)

It always has the names and types of the parameters and ``MODIFIES SQL DATA``. It
has ``SPECIFIC``, ``DETERMINISTIC`` and ``SQL SECURITY`` only if the statement had
them. The body is the same as it was written, like the query of a `View Object`_. Thus, vsql finds its names in
the schema of the procedure each time that it uses the procedure.

Domain Object
-------------

A Domain Object (with the prefix ``D``, followed by the name of the domain as it
is in a key, such as ``PUBLIC.AGE``) contains a domain (see :doc:`domains`), as a
``CREATE DOMAIN`` statement:

.. code-block:: sql

  CREATE DOMAIN "PUBLIC"."AGE" AS INTEGER DEFAULT 1 NOT NULL CONSTRAINT "POSITIVE" CHECK ("VALUE" > 0)

The ``DEFAULT``, the ``NOT NULL`` and each ``CHECK`` are there only if the domain
has them, in this order. A constraint has a ``CONSTRAINT "<name>"`` only when the
definition gave it a name.

A column that uses the domain has its name (see `Table Object`_). Thus, vsql
reads the domains before the tables. ``ALTER DOMAIN`` replaces the definition of
the domain. It also replaces the definition of each table that has a copy of what
changed. ``ALTER DOMAIN ... DROP DEFAULT`` does not change the tables, because
their columns keep the default.

Distinct Type Object
--------------------

A Distinct Type Object contains a distinct type (see :doc:`distinct-types`), as a
``CREATE TYPE`` statement. It has the ``M`` prefix, and then the name of the type:

.. code-block:: sql

  CREATE TYPE "PUBLIC"."EUROS" AS NUMERIC(10, 2)

A column, a parameter or a result of the type has the name of the type, not its
source type. The name is without a catalog, because the type is always in the same
file.

Index Object
------------

An Index Object (with the prefix ``N``, followed by the table ID and then the
index ID, each as a u64) contains the definition of an index (see
:doc:`create-index`), as a ``CREATE INDEX`` (or ``CREATE UNIQUE INDEX``)
statement:

.. code-block:: sql

  CREATE INDEX "FOO_BAR" ON "PUBLIC"."FOO" ("BAR", "BAZ" DESC)

The index is always in the schema of the table. vsql finds the table from the
table ID in the key, not from the name in the statement. vsql issues the index
ID from the *Index ID* in the `Header`_.

vsql expires the indexes of a table with the table. Each transaction that
changes a row keeps the entries of all of the indexes of the table up to date.
Thus, the entries must always have the rows that a different transaction
cannot see yet:

- ``CREATE INDEX`` waits until the other transactions with changes to the table
  end.
- While a transaction creates or drops an index (and does not commit), other
  transactions cannot change the rows of the table (they get a ``40001``
  error).

A ``UNIQUE`` constraint has its own index. A ``FOREIGN KEY`` uses an index with
its columns (see :doc:`create-index`). vsql keeps these indexes the same as all
other indexes. A table from version 1 gets the index of a ``UNIQUE`` constraint
the first time that vsql needs it. At that time, no other transaction can have
changes to the table (otherwise, it is a ``40001`` error).

A file can have an index that a ``FOREIGN KEY`` made for itself (before vsql stopped doing that). This is a
usual index.

Index Entry Object
------------------

Each row of the table has an Index Entry Object (with the prefix ``X``) in each
index of the table. The key is the index ID as a u64, followed by the value of
each column of the index, in order. Then it has the row ID (the same as the
end of the key of the `Row Object`_). The value is empty.

Each value is a byte that is ``00`` for ``NULL`` (thus, it sorts before all
other values), or ``01`` followed by the value encoded the same as a
`Primary Key`_. vsql flips each byte of a ``DESC`` column (also the first
byte). Thus, it sorts in the opposite direction. The encoding of each value is
self-delimiting, the same as for a ``PRIMARY KEY``. Thus, the entries are in
the order of the values of the columns, and then the row ID. Two rows with the
same values have different entries.

The entries follow the versions of the row. Thus, each transaction finds the
version of the row that it can see:

- When vsql inserts a row, it adds an entry. When vsql deletes a row, it
  expires its entries.

- When vsql updates a row, it expires the old entry and adds a new entry. It
  does this only in the indexes that have a column with a changed value. Otherwise, the entry
  is the same for the two versions of the row.

- vsql deletes and inserts a row that moves (because its ``PRIMARY KEY``
  changed). Thus, its entries have the new row ID.

Snapshot Object
---------------

A ``REPEATABLE READ`` transaction has a snapshot of the transactions that were
committed when it started (see :doc:`mvcc`). vsql publishes the snapshot as a
Snapshot Object (with the prefix ``P``). Thus, when other connections commit,
they do not remove versions of rows that the snapshot can still see. The key is
the ID of the transaction, as a u64. The transaction creates the object. vsql
removes the object when the transaction commits or rolls back (or at recovery,
if the process stopped).

.. list-table::
  :header-rows: 1

  * - Part
    - Format
    - Description

  * - *Transaction ID*
    - u64 (8 bytes)
    - The ID of the transaction. All transactions with a lower ID had committed
      (or rolled back) when the transaction took the snapshot, but not the
      *Active Transactions*.

  * - *Active Transactions*
    - u64 (8 bytes) each
    - The other transactions that were active when the transaction took the
      snapshot. There can be zero.

Retained Version Object
-----------------------

When a transaction commits, it removes the versions of objects that it
expired. But it keeps a version that a snapshot (see `Snapshot Object`_) can
still see, and gives it a Retained Version Object (with the prefix ``G``). The
key is the ID of the transaction that expired the version as a u64, followed by
the key of the version. The value is the TID of the version as a u64.

When a ``REPEATABLE READ`` transaction ends, vsql removes all of the versions
that no snapshot can see, with their Retained Version Objects.

Statistics Object
-----------------

A Statistics Object (with the prefix ``A``, followed by the table ID as a u64)
contains the statistics of a table, from the last ``VACUUM ANALYZE`` of the
table (see :ref:`vacuum:Statistics`). ``VACUUM ANALYZE`` replaces it with a new
version. Thus, a ``ROLLBACK`` undoes it. ``DROP TABLE`` expires it.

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
    - For each column, in the order of their names:

      - The name of the column (its length as an i32, then the name).
      - The number of ``NULL`` values (i64).
      - The estimated number of distinct values (i64).
      - Whether the column has a range (bool).
      - The smallest and largest values (f64 each). They are 0 when the column
        has no range.

  * - *Leaf Pages*
    - i64 (8 bytes)
    - The number of leaf pages of the rows of the table.

  * - *Depth*
    - i32 (4 bytes)
    - The number of pages from the root of the B-tree to a leaf page.

The columns have their names, not their positions. Thus, vsql still finds the
statistics of a column after you drop a different column. The object does not
need a newer version (see `Compatibility`_). An older version of vsql ignores
it, and it does not change how vsql writes rows. vsql never uses a Statistics
Object of a table that an older version dropped, because vsql never uses a
table ID again.

*Leaf Pages* and *Depth* are newer fields. Thus, the statistics that an older
version of vsql collected do not have them. An older version does not read past
the columns. A newer version reads them only when the object has them.

Write-Ahead Log
---------------

The write-ahead log makes each statement that changes the database atomic and
durable. The process can stop (or the power can fail) during the statement.
Then the database contains all of the changes of the statement, or none of
them.

While a statement runs, vsql usually keeps the pages that it changes in
memory. For ``VACUUM FULL``, it writes each new page to the log as soon as
the page is complete. These pages have no effect until the commit frame.

When the statement is complete (and it still has the exclusive lock on the
database file):

1. vsql adds the changed pages that are not yet in the log, then the new
   `Header`_. It syncs the log to the disk (with ``fsync``). At this point,
   the statement is committed.

2. vsql copies the pages and the header into the database file, and truncates
   the file to the number of pages. Usually, vsql does not sync the database
   file, because the log has all of the changes that are not on the disk.
   If the copy or sync fails, the statement still succeeds (it is committed).
   vsql copies the log again before the next read of the file.

3. vsql changes the *State* in the log header to *Checkpointed*, and moves the
   *Tail* to the end of the statement or to 0 (see below). This does not need
   a sync.

A statement in an explicit transaction (after ``START TRANSACTION``) does not
have to stay after a power failure, because vsql rolls back the transaction.
Thus, vsql does not sync the log in step 1 if each page that the statement
changes is one of these:

- In a frame of the log that the connection already synced.
- A page that vsql added to the file after the connection last synced the log.

If the power fails, the copy of the log puts each of those pages back (or
truncates the file to remove them). Thus, the database file is the same as
after the last statement that vsql synced. All other statements (also the
``COMMIT``) sync the log, which also syncs the statements before them.

vsql starts a new log (with a new *Salt*) for ``VACUUM FULL``, because vsql
does not know the number of new pages at the start. It also starts a new log
when a statement does not fit in the limit of 16 MiB and the log is not empty:

#. vsql syncs the database file, because the statements in the log will be
   lost.
#. vsql syncs the new log header before it writes frames. Otherwise, frames
   from the new log can replace some of the old frames while the old header is
   still on the disk. That looks like a log that contains only the oldest
   statements.

A statement larger than 16 MiB gets a log of its own. If the end of the
statement is at 2 GiB or more, vsql cannot read that position as a signed
32-bit *Tail*. After it copies the statement, vsql syncs the database file
before it sets the *Tail* to 0. Recovery uses 64-bit positions to read the
frames.

In these two cases, vsql copies the full log into the database file, syncs the
file, and empties the log (with a *Tail* of 0):

- Before a connection reads or changes the database file, if the *State* is not
  *Checkpointed*. This occurs when a process stopped during a statement.
  Otherwise, vsql kept the file up to date, also if the changes are not on the
  disk yet.

- When the first connection to the database file opens, if the *Tail* is after
  the log header. The power can fail after the last connection. Then some of
  the changes that were not synced can be missing from the database file, also
  if the log header has *Checkpointed*.

To recover the file, vsql reads the log twice. First, it finds the last
commit frame that is valid. Then it copies one page at a time up to that
frame, and writes the header of that frame last. It ignores all later frames.

vsql removes the log when the last connection to the database file closes, the
same as SQLite removes its ``-wal`` file. The connection knows that it is the
last connection when it can get an exclusive lock on the ``.session`` file (see
:doc:`mvcc`). Then, with an exclusive lock on the database file, it:

#. Copies the log into the database file, if the *State* is not
   *Checkpointed*.
#. Syncs the database file, if the *Tail* is after the log header.
#. Deletes the log.

If the process stops before vsql deletes the log, the next connection copies it
again, as above. A connection that is not the last connection does not change
the log, because the other connections still use it. vsql also deletes the lock
files, but not on Windows (see `Overview`_).

A read of the log stops at the first frame that is not valid. Thus, vsql
ignores a statement without a valid *Commit* frame, because that statement did
not change the database file. A copy of statements that are already in the
database file does not change it. The log has all of the changes after the
last sync of the file.

The log is a part of its database file while it has statements. When you move
or copy a database file, also move or copy the log. If you replace a database
file with an older copy (such as a backup), delete the log. If you do not,
vsql copies the log over the file.

This is about the order in which vsql makes a statement permanent. MVCC still
makes transactions (which can contain many statements) atomic (see
:doc:`mvcc`). The next connection rolls back a transaction that a stopped
process did not complete.

A statement (such as a ``COMMIT``) that changes more than one database file
(catalog) uses the log of each file. vsql adds the pages to all of the logs
first. Only then does it add the *Commit* frame to each log in turn. Thus, if
vsql cannot write the pages of a file, all of the files stay the same.

vsql recovers each log separately. A *Commit* frame can fail (or the process can
stop) after a different file was committed. Then, that file keeps the changes,
and the other files do not.

On macOS, ``fsync`` does not wait until the drive writes its cache. Thus, if
the power fails, the steps above can get to the disk in a different order. To
prevent this, use the ``full_fsync`` connection option (see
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
    - The version of the log format, which is 2.

  * - 10
    - *State*
    - u8 (1 byte)
    - 0 (*Committed*) while vsql writes a statement, and 1 (*Checkpointed*)
      when vsql copied it into the database file.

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
    - A random number that starts the chain of checksums. Each log uses a new
      salt. Thus, frames from an earlier log are never valid.

  * - 20
    - *Tail*
    - u32 (4 bytes)
    - The position of the next statement. 0 means that the log is empty, and
      the next statement starts a new log. vsql uses it only to add to the
      log. At recovery, vsql always reads the log from the start.

  * - 24
    - *Tail Checksum*
    - u32 (4 bytes)
    - The checksum of the frame before *Tail*, or the *Salt* if there is no
      frame.

  * - 28
    - *Checksum*
    - u32 (4 bytes)
    - The CRC-32 of the first 28 bytes, with the *State*, *Tail* and *Tail
      Checksum* as 0.

Frames follow the header. Each frame has a 16 byte header and then its data:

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
    - The length of the data. A *Page* frame contains a full page. A *Commit*
      frame contains the full `Header`_.

  * - 12
    - *Checksum*
    - u32 (4 bytes)
    - The CRC-32 of the checksum before it (the *Salt* for the first frame),
      the first 12 bytes of this frame, and its data.

vsql reads frames until a frame is not complete or has an incorrect checksum.
At that position, a process stopped while it wrote the log. vsql uses only the
pages up to the last *Commit* frame.

Notes
-----

.. [1] See ``default_connection_options()`` in
   https://github.com/elliotchance/vsql/blob/main/vsql/connection.v.

.. [2] vsql uses this for the visibility of transactions. See :doc:`mvcc`.
