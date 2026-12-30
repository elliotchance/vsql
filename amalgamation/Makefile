# Builds vsql (the command line program) and libvsql (the SQL/CLI shared
# library, see libvsql.h) from C, so V isn't needed. It works on Linux, macOS,
# Windows (with MinGW) and the BSDs. CC, CFLAGS and LDFLAGS can be set as
# usual.
#
#   make            Builds bin/vsql and the library (bin/libvsql.so, .dylib or
#                   .dll).
#   make vsql       Builds bin/vsql.
#   make libvsql    Builds the library.
#   make example    Builds and runs example.c with the library.
#   make vsql EXTENSIONS=greeting.c
#                   Builds bin/vsql with the extension greeting.c compiled
#                   into it (also for libvsql, see libvsql.h).
#   make extension EXTENSIONS=greeting.c
#                   Builds the extension greeting.c as a shared library
#                   (bin/greeting.so, .dylib or .dll) that
#                   "bin/vsql cli -extension" and VSQLLoadExtension load.
#   make clean      Removes bin/.
#
# vsql.c and libvsql.c have the C in one file each (see
# scripts/amalgamation-merge.py), so they can also be built without this
# Makefile, such as with "cc -std=gnu11 -fwrapv -w -O2 vsql.c -o vsql" and the
# options for the OS and architecture in vsql.mk, which has the libraries and
# linker options that V uses on each OS and architecture.
#
# In the release (vsql-VERSION-amalgamation.zip) they have the C for every OS
# and architecture that the release is built on (not the BSDs). In vsql's
# source, "make amalgamation" puts the rest of the files next to this Makefile
# (in amalgamation/), with the C for just the current one, and vsql's Makefile
# builds its binaries with it.

ifeq ($(OS),Windows_NT)
VSQL_OS = windows
VSQL = bin/vsql.exe
LIBVSQL = bin/libvsql.dll
EXAMPLE = bin/example.exe
# The library is built with MinGW, so cc may not exist. libgcc is linked
# statically, so that the DLL doesn't need the MinGW runtime, and libvsql.def
# gives the DLL its name. Windows has no rpath, a program finds the DLL in its
# own folder or on the PATH. Programs link against the import library
# (bin/libvsql.dll.a, which -lvsql finds before the DLL).
ifeq ($(origin CC),default)
CC = gcc
endif
LIBVSQL_SHARED = -shared -static-libgcc -Wl,--export-all-symbols -Wl,--out-implib,bin/libvsql.dll.a libvsql.def
# A dynamic extension (see VSQLLoadExtension in libvsql.h) links against the
# DLL, so only a program that uses the DLL can load it.
EXTENSION_SUFFIX = .dll
EXTENSION_SHARED = -shared -static-libgcc
EXTENSION_LINK = -Lbin -lvsql
EXTENSION_NEEDS = $(LIBVSQL)
else ifeq ($(shell uname -s),Darwin)
VSQL_OS = macos
VSQL = bin/vsql
LIBVSQL = bin/libvsql.dylib
EXAMPLE = bin/example
# Only the SQL/CLI routines are exported. The install name lets programs find
# the library by rpath.
LIBVSQL_SHARED = -shared -fPIC -Wl,-install_name,@rpath/libvsql.dylib -Wl,-exported_symbols_list,libvsql.exports
RPATH = -Wl,-rpath,$(CURDIR)/bin
# A dynamic extension gets the routines of libvsql.h from the program that
# loads it (vsql or a program that uses the library).
EXTENSION_SUFFIX = .dylib
EXTENSION_SHARED = -shared -fPIC -undefined dynamic_lookup
else
# The BSDs have the same options as Linux, with the C generated on each of them.
ifneq ($(filter FreeBSD OpenBSD NetBSD DragonFly,$(shell uname -s)),)
VSQL_OS = $(shell uname -s | tr A-Z a-z)
else
VSQL_OS = linux
endif
VSQL = bin/vsql
LIBVSQL = bin/libvsql.so
EXAMPLE = bin/example
# Only the SQL/CLI routines are exported.
LIBVSQL_SHARED = -shared -fPIC -Wl,-soname,libvsql.so -Wl,--version-script,libvsql.map
RPATH = -Wl,-rpath,$(CURDIR)/bin
# A dynamic extension gets the routines of libvsql.h from the program that
# loads it. Thus, vsql must export them like the library does.
EXTENSION_SUFFIX = .so
EXTENSION_SHARED = -shared -fPIC
VSQL_EXPORT = -rdynamic
endif

# The architecture is the one that the C compiler builds for.
VSQL_MACHINE := $(shell $(CC) -dumpmachine)
ifneq ($(filter x86_64% amd64%,$(VSQL_MACHINE)),)
VSQL_ARCH = amd64
else ifneq ($(filter aarch64% arm64%,$(VSQL_MACHINE)),)
VSQL_ARCH = arm64
else
$(error There is no generated C for $(VSQL_MACHINE).)
endif

include vsql.mk

CFLAGS ?= -O2

# V generates C that relies on wrapping signed overflow and causes many
# warnings.
VSQL_CFLAGS = -std=gnu11 -fwrapv -w

# EXTENSIONS are the C files of the extensions to compile into vsql and the
# library (see libvsql.h), separated by spaces, such as "greeting.c geo.c". An
# extension can have more than one file, and one of its files has its
# VSQL_EXTENSION. There are none by default. A build with different EXTENSIONS
# needs "make clean" first.
EXTENSIONS ?=

# pg.c is the extension with the functions of PostgreSQL clients. Only vsql has
# it, for "vsql server".
VSQL_EXTENSIONS = pg.c $(EXTENSIONS)

.PHONY: all vsql libvsql example extension clean

all: vsql libvsql

vsql: $(VSQL)

libvsql: $(LIBVSQL)

$(VSQL): vsql.c $(VSQL_EXTENSIONS)
	mkdir -p bin
	$(CC) $(VSQL_CFLAGS) $(CFLAGS) -I. vsql.c $(VSQL_EXTENSIONS) -o $@ $(LDFLAGS) $(VSQL_FLAGS) $(VSQL_EXPORT)

$(LIBVSQL): libvsql.c $(EXTENSIONS)
	mkdir -p bin
	$(CC) $(VSQL_CFLAGS) $(CFLAGS) $(LIBVSQL_SHARED) -I. libvsql.c $(EXTENSIONS) -o $@ $(LDFLAGS) $(LIBVSQL_FLAGS)

example: $(LIBVSQL)
	$(CC) $(CFLAGS) example.c -I. -Lbin -lvsql $(RPATH) -o $(EXAMPLE)
	$(EXAMPLE)

# The shared library has the name of the first file of EXTENSIONS.
extension: $(EXTENSIONS) $(EXTENSION_NEEDS)
	mkdir -p bin
	$(CC) $(CFLAGS) $(EXTENSION_SHARED) -I. $(EXTENSIONS) $(EXTENSION_LINK) -o bin/$(basename $(notdir $(firstword $(EXTENSIONS))))$(EXTENSION_SUFFIX) $(LDFLAGS)

clean:
	rm -rf bin
