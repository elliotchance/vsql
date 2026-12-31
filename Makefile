.PHONY: calibrate-costs all-test autofree-test autofree-unit-test leak-test amalgamation amalgamation-test app-test libvsql libvsql-example zig-example libvsql-test libvsql-c-test libvsql-coverage libvsql-coverage-uncovered module-example module-test embed-example embed-test release bench bench-on-disk bench-memory fmt fmt-verify c-fmt c-fmt-verify check-standard-index check-function-index check-docs-links check-vernacular test unit-test unit-test-uncovered big-test coverage coverage-uncovered btree-test cli-test concurrency-test examples-test sql-test sql-test-uncovered vorm-test vorm-test-uncovered docs clean-docs oldv

# The built-in rules of make aren't used.
.SUFFIXES:

# Is not used at the moment. It is useful for testing options like different
# `-gc` values.
BUILD_OPTIONS =

# The binaries are optimized: V generates their C (the amalgamation) with -prod,
# and it's compiled with CFLAGS (-O2 by default). -prod can be turned off with
# "PROD=".
#
# -prod also removes every assert, even in a test, so the V tests in vsql/
# (all-test, sql-test, unit-test and btree-test) are built without it, with the
# same C compiler (V_CC) and CFLAGS instead, TEST_OPTIMIZE. That makes the SQL
# tests run 2 to 3 times quicker, but they take minutes rather than seconds to
# build, so "TEST_OPTIMIZE=" builds them with V's default C compiler (tcc, which
# doesn't optimize) instead. Which is quicker overall depends on the machine
# (see docs/contributing.rst), CI picks one for each runner.
#
# Every other test (vorm-test and the examples) runs for about a second, so they
# are always built with V's default C compiler.
PROD = -prod
CFLAGS ?= -O2
ifeq ($(OS),Windows_NT)
V_CC ?= gcc
else
V_CC ?= cc
endif
TEST_OPTIMIZE ?= -cc $(V_CC) -cflags '$(CFLAGS)'

# OLDV let's you specify a differnt V version rather than the default one. This
# is important for testing V language changes or legacy performance tests. It is
# documented in testing.rst.
ifdef OLDV
V_DIR := $(shell dirname `which v`)
V := "/tmp/oldv/v_at_$(OLDV)/v"
else
V := $(shell which v)

# -n hides the notices, which are thousands of lines. V3's module cache makes it
# compile vsql three times (55s rather than 17s), so it's turned off.
V3_OPTIONS = -n -nocache
endif

# Ready is a some quick tasks that can easily be forgotten when preparing a
# diff.

ready: fmt snippets

# Binaries

# The binaries are rebuilt when any of the source files change. vsql/all_test.v
# is made by all-test, and isn't one of them, otherwise "make test" would build
# the binaries again after all-test.
SOURCES = $(filter-out vsql/all_test.v,$(wildcard vsql/*.v vsql/*.c cmd/vsql-cli/*.v app/*.v app/*.css app/*.js))

# The amalgamation is the C for vsql and libvsql, in one file for each (see
# scripts/amalgamation.sh). V only generates the C, the binaries are built from
# the amalgamation with amalgamation/Makefile, so what's tested locally and on
# CI is what's released. amalgamation/ has everything that's needed to build
# them without V, and amalgamation/generated/ has the C that V generated, which
# CI merges with the C from each OS and architecture for the release. Only
# AMALGAMATION_FILES are source, the rest of amalgamation/ is made by "make
# amalgamation" (and ignored by git).
#
# The C is compiled with CFLAGS, which is -O2 by default. "make bin/vsql
# CFLAGS=-O0" compiles it in seconds rather than a minute, but vsql runs about
# half as fast. make doesn't build a binary again when only CFLAGS is changed.
#
# amalgamation/stamp is newer than the C. Files in amalgamation/ are only
# replaced when they're different, so changing libvsql doesn't build vsql
# again.
AMALGAMATION_FILES = amalgamation/Makefile amalgamation/gc.h amalgamation/libvsql.exports amalgamation/libvsql.map
AMALGAMATION_SOURCES = $(SOURCES) $(wildcard libvsql/*.v libvsql/lib/*.v) libvsql/greeting.c libvsql/libvsql.h libvsql/libvsql.def libvsql/example.c scripts/amalgamation.sh scripts/amalgamation-merge.py $(AMALGAMATION_FILES)

# TARGET_ARCH (arm64 or amd64) builds the binaries for the other architecture
# on macOS, where the C compiler can build for both: V generates the C for that
# architecture, and "-arch" makes the C compiler build it. The other
# architecture can't run the tests (only Apple silicon runs both), so CI uses
# it just for a release zip to use when the job of that architecture got no
# runner (see ci.yml). Remove amalgamation/stamp and bin/ before the
# architecture changes.
TARGET_ARCH =
ifneq ($(TARGET_ARCH),)
export VSQL_TARGET_ARCH = $(TARGET_ARCH)
export CC = cc -arch $(if $(filter amd64,$(TARGET_ARCH)),x86_64,arm64)
endif

amalgamation: amalgamation/stamp

# A build from a git checkout has the version from "git describe" (such as
# v1.8.5-12-g1a2b3c4) and the commit (see build_version in vsql/version.v). The
# tests aren't given them. amalgamation/version has them, and only changes when
# they do, so that the amalgamation is generated again for another commit. With
# no AMALGAMATION_SOURCES (where there's no V, see ci.yml), amalgamation/ is
# taken as it is, so the version doesn't matter either.
GIT_VERSION := $(shell git describe --tags --dirty 2>/dev/null)
GIT_COMMIT := $(shell git rev-parse HEAD 2>/dev/null)
VERSION_OPTIONS = $(if $(GIT_VERSION),-d vsql_build_version=$(GIT_VERSION)) $(if $(GIT_COMMIT),-d vsql_build_commit=$(GIT_COMMIT))

amalgamation/version: FORCE
	@mkdir -p amalgamation
	@echo '$(VERSION_OPTIONS)' | cmp -s - $@ || echo '$(VERSION_OPTIONS)' > $@

FORCE:

amalgamation/stamp: $(AMALGAMATION_SOURCES) $(if $(AMALGAMATION_SOURCES),amalgamation/version)
	V_OPTIONS="$(V3_OPTIONS) $(BUILD_OPTIONS) $(VERSION_OPTIONS) $(PROD)" scripts/amalgamation.sh generate amalgamation/generated
	scripts/amalgamation.sh assemble amalgamation amalgamation/generated
	touch $@

bin/vsql bin/vsql.exe: amalgamation/stamp
	$(MAKE) -C amalgamation vsql
	mkdir -p bin
	cp amalgamation/$@ $@

# libvsql is the SQL/CLI (ISO/IEC 9075-3) shared library, see
# libvsql/libvsql.h. It's built by amalgamation/Makefile, which has how it's
# built on each OS. Windows has no rpath (a program finds the DLL in its own
# folder or on the PATH), and it's built with MinGW, since that's what CI has.
# Programs link against an import library (bin/libvsql.dll.a, which -lvsql
# finds before the DLL).
ifeq ($(OS),Windows_NT)
LIBVSQL = bin/libvsql.dll
LIBVSQL_C = gcc
LIBVSQL_CPP = g++
else ifeq ($(shell uname),Darwin)
LIBVSQL = bin/libvsql.dylib
LIBVSQL_RPATH = -Wl,-rpath,$(CURDIR)/bin
else
LIBVSQL = bin/libvsql.so
LIBVSQL_RPATH = -Wl,-rpath,$(CURDIR)/bin
endif
LIBVSQL_C ?= cc
LIBVSQL_CPP ?= c++
# VSQL_BIN is the vsql binary that the CLI tests run and that compiles the
# modules. On Windows it's bin/vsql.exe, which is built with MinGW, the same as
# libvsql.dll.
ifeq ($(OS),Windows_NT)
VSQL_BIN ?= bin/vsql.exe
else
VSQL_BIN ?= bin/vsql
endif

# The tests use POSIX threads, except on Windows. libvsql/load_thread.c loads
# the library with dlopen, which older versions of glibc have in libdl.
ifneq ($(OS),Windows_NT)
LIBVSQL_PTHREAD = -pthread
endif
ifeq ($(shell uname),Linux)
LIBVSQL_DL = -ldl
endif

# LIBVSQL_EXTENSION builds a C file as a shared library with a dynamic
# extension (see VSQLLoadExtension in libvsql.h), in a folder that has libvsql.
# The extension gets the routines from the program that loads it. But on
# Windows it must link against the DLL.
ifeq ($(OS),Windows_NT)
LIBVSQL_EXTENSION_OPTIONS = -shared
LIBVSQL_EXTENSION_SUFFIX = .dll
LIBVSQL_EXTENSION_LINK = -L$(2) -lvsql
else ifeq ($(shell uname),Darwin)
LIBVSQL_EXTENSION_OPTIONS = -shared -fPIC -undefined dynamic_lookup
LIBVSQL_EXTENSION_SUFFIX = .dylib
else
LIBVSQL_EXTENSION_OPTIONS = -shared -fPIC
LIBVSQL_EXTENSION_SUFFIX = .so
endif
LIBVSQL_EXTENSION = $(LIBVSQL_CC) $(LIBVSQL_EXTENSION_OPTIONS) $(1) $(LIBVSQL_EXTENSION_LINK) -o $(2)/$(basename $(notdir $(1)))$(LIBVSQL_EXTENSION_SUFFIX)

# LIBVSQL_TEST_EXTENSIONS builds the dynamic extensions of
# libvsql/extension_dynamic_test.c in a folder.
define LIBVSQL_TEST_EXTENSIONS
	$(call LIBVSQL_EXTENSION,libvsql/greeting.c,$(1))
	$(call LIBVSQL_EXTENSION,libvsql/failing_extension.c,$(1))
endef

libvsql: $(LIBVSQL)

$(LIBVSQL): amalgamation/stamp
	$(MAKE) -C amalgamation libvsql
	mkdir -p bin
	cp amalgamation/$(LIBVSQL) $(LIBVSQL)
ifeq ($(OS),Windows_NT)
	cp amalgamation/bin/libvsql.dll.a bin/
endif

# amalgamation-test is the amalgamation test suite (see docs/testing.rst). It
# runs the tests that only need the binaries and libvsql, which are built from
# amalgamation/ (see "make amalgamation") with its own Makefile. It isn't part
# of "make test": CI runs it at the end, after the amalgamation of every OS and
# architecture is merged into amalgamation/, which is what's released.
amalgamation-test: amalgamation $(VSQL_BIN) $(LIBVSQL)
	.github/workflows/hello-test.sh $(VSQL_BIN)
	$(MAKE) cli-test libvsql-c-test libvsql-example module-test embed-test
	$(MAKE) -C amalgamation example

# The release is a zip of a folder named after the release (VERSION, such as
# v0.34.0), OS and architecture, so that versions can be unzipped side by side:
#
#   vsql-v0.34.0-macos-arm64/bin/vsql
#   vsql-v0.34.0-macos-arm64/include/libvsql.h
#   vsql-v0.34.0-macos-arm64/lib/libvsql.dylib (libvsql.so on Linux)
#   vsql-v0.34.0-macos-arm64/example.c
#
# bin/, include/ and lib/ are the usual layout of an install prefix (such as
# /usr/local), so the folder can be used as one.
VERSION ?= dev
RELEASE = vsql-$(VERSION)-$(if $(filter Darwin,$(shell uname)),macos,linux)-$(if $(filter arm64 aarch64,$(or $(TARGET_ARCH),$(shell uname -m))),arm64,x86-64)

release: bin/vsql $(LIBVSQL)
	rm -rf $(RELEASE) $(RELEASE).zip
	mkdir -p $(RELEASE)/bin $(RELEASE)/include $(RELEASE)/lib
	cp bin/vsql $(RELEASE)/bin/
	cp libvsql/libvsql.h $(RELEASE)/include/
	cp $(LIBVSQL) $(RELEASE)/lib/
	cp libvsql/example.c $(RELEASE)/
	zip -r $(RELEASE).zip $(RELEASE)
	rm -rf $(RELEASE)

oldv:
ifdef OLDV
	@mkdir -p /tmp/oldv/
	@# VJOBS and VFLAGS needs to be provided for macOS. I'm not sure if they also
	@# have to be removed for linux.
	cd $(V_DIR) && VJOBS=1 VFLAGS='-no-parallel' cmd/tools/oldv $(OLDV) -w /tmp/oldv/
	@# Print out the version to make sure the V build was successful.
	$(V) version
endif

# Documentation

snippets:
	v -path '$(shell dirname `realpath $(V)`)/cmd/tools/vdoc|@vlib|@vmodules' run scripts/generate-v-client-library-docs.vsh > docs/v-api.rst
	v run scripts/generate-keywords-docs.vsh
	v run scripts/generate-function-docs.vsh
	v run scripts/generate-libvsql-docs.vsh > docs/libvsql.h.rst

docs: snippets
	mkdir -p docs/_static
	cd docs && make html SPHINXOPTS="-W --keep-going -n"

clean-docs:
	cd docs && make clean

# Formatting

fmt:
	v fmt -w app cmd examples libvsql scripts vsql

fmt-verify:
	v fmt -verify app cmd examples libvsql scripts vsql

# c-fmt formats the C files with clang-format (see .clang-format). The files in
# .clang-format-ignore are left out. CI uses clang-format 21.1.8 (see
# .github/workflows/ci.yml). Other versions can format a file differently.
CLANG_FORMAT ?= clang-format

c-fmt:
	git ls-files '*.c' '*.h' | xargs $(CLANG_FORMAT) -i

c-fmt-verify:
	git ls-files '*.c' '*.h' | xargs $(CLANG_FORMAT) --dry-run -Werror

# check-standard-index checks docs/standard/ and every citation of the SQL
# standard in the code (see docs/standard-index.rst).
check-standard-index:
	v run scripts/check-standard-index.vsh

# check-function-index checks that the table of every function in
# docs/functions-index.rst matches the functions of docs/functions-*.rst.
check-function-index:
	v run scripts/check-function-index.vsh

# check-docs-links checks that every link to the docs (such as in app/ or a
# README) goes to a page and heading (or label) that's in docs/.
check-docs-links:
	v run scripts/check-docs-links.vsh

# check-vernacular checks that the comments of the code follow Simplified
# Technical English (see docs/contributing.rst). VERNACULAR is the vernacular
# binary.
VERNACULAR ?= vernacular
check-vernacular:
	scripts/check-vernacular.sh $(VERNACULAR)

# Tests

# test runs every test suite. Each one can also be run on its own. Building vsql
# takes up to a few minutes when it's optimized, so test builds it as few times
# as it can:
# all-test runs the SQL, unit and B-tree tests (sql-test, unit-test and
# btree-test) from one build, and examples-test builds all of the examples as
# one program.
test: all-test vorm-test big-test examples-test cli-test concurrency-test libvsql-test module-test embed-test

# all-test runs all of the V tests in vsql/ (vsql/*_test.v: the SQL, unit and
# B-tree tests) as one program, vsql/all_test.v (see scripts/all-tests.sh), so
# vsql is only built once for them. Like coverage, it checks that they cover
# every line of vsql/, unless COVERAGE=0.
all-test: oldv
	scripts/all-tests.sh
ifeq ($(COVERAGE),0)
	$(V) $(V3_OPTIONS) -stats $(VSQL_TEST_OPTIONS) $(BUILD_OPTIONS) $(TEST_OPTIMIZE) vsql/all_test.v
else
	rm -rf coverage/all-data
	$(V) $(V3_OPTIONS) -stats $(VSQL_TEST_OPTIONS) $(call COVERAGE_OPTIONS,coverage/all-data) $(BUILD_OPTIONS) $(TEST_OPTIMIZE) vsql/all_test.v
	$(call vsql_lcov,coverage/all-data,coverage/vsql.lcov)
	$(call coverage_summary,coverage/vsql.lcov,V test,coverage-uncovered)
ifeq ($(TEST)$(filter 0,$(MEMORY) $(FILE) $(SERVER)),)
	$(call verify_full_coverage,coverage/vsql.lcov)
endif
endif

# VSQL_TEST_OPTIONS build the SQL tests and the V tests in vsql/ with the
# helpers that they share (vsql/testing_d_vsqltest.v).
VSQL_TEST_OPTIONS = -d vsqltest

# COVERAGE_OPTIONS build a test that records which lines it runs into the
# folder $(1). -no-skip-unused keeps functions that are never called, otherwise
# they wouldn't be counted at all. -d coverage lets the code know it's a
# coverage build (see crash_point).
COVERAGE_OPTIONS = -no-skip-unused -coverage $(1) -d coverage

# UNIT_TESTS are the V tests in vsql/, except for the SQL and B-tree tests that
# have their own targets.
UNIT_TESTS = $(filter-out vsql/btree_test.v vsql/sql_test.v,$(wildcard vsql/*_test.v))

# unit-test runs the V tests in vsql/ (UNIT_TESTS). They test what the SQL tests
# can't reach, such as the V API, the server and the module compiler. It also
# prints how much of vsql/ they cover, unless COVERAGE=0.
unit-test: oldv
ifeq ($(COVERAGE),0)
	$(V) $(V3_OPTIONS) -stats $(VSQL_TEST_OPTIONS) $(BUILD_OPTIONS) $(TEST_OPTIMIZE) test $(UNIT_TESTS)
else
	rm -rf coverage/unit-data
	$(V) $(V3_OPTIONS) -stats $(VSQL_TEST_OPTIONS) $(call COVERAGE_OPTIONS,coverage/unit-data) $(BUILD_OPTIONS) $(TEST_OPTIMIZE) test $(UNIT_TESTS)
	$(call vsql_lcov,coverage/unit-data,coverage/unit.lcov)
	$(call coverage_summary,coverage/unit.lcov,Unit test,unit-test-uncovered)
endif

# unit-test-uncovered prints each line that the last "make unit-test" didn't
# cover.
unit-test-uncovered:
	$(call coverage_uncovered,coverage/unit.lcov,unit-test)

btree-test: oldv
	$(V) $(V3_OPTIONS) -stats $(BUILD_OPTIONS) $(TEST_OPTIMIZE) vsql/btree_test.v

# AUTOFREE_OPTIONS build vsql without a garbage collector (-autofree), and with
# AddressSanitizer (which has LeakSanitizer on Linux). They need clang, and a V
# with the patches in .github/workflows/v-patches/ (see the autofree job in
# ci.yml). They use -O0, because clang needs more than 17 GB of memory for the C
# of vsql with -O1. -nocache builds vsql again each time, because V can use its
# cache of vsql after only V changed.
AUTOFREE_OPTIONS = -nocache -autofree -gc none -cc clang -cflags "-O0 -fsanitize=address -fno-omit-frame-pointer -include sanitizer/common_interface_defs.h" -g

# leak-test runs scripts/leak-test.v with AUTOFREE_OPTIONS, and fails if
# LeakSanitizer finds memory that wasn't freed when it exits. What V's runtime
# keeps is suppressed (see scripts/leak-test.supp). LeakSanitizer only runs on
# Linux.
leak-test:
	$(V) $(V3_OPTIONS) $(AUTOFREE_OPTIONS) -o bin/leak-test scripts/leak-test.v
	ASAN_OPTIONS=detect_leaks=1 LSAN_OPTIONS=suppressions=$(CURDIR)/scripts/leak-test.supp:print_suppressions=0 ./bin/leak-test

# autofree-test runs the SQL tests with AUTOFREE_OPTIONS. AddressSanitizer
# fails on memory that's used after it's freed. On Linux, LeakSanitizer also
# fails on memory that isn't freed. They run as AUTOFREE_SHARDS processes,
# AUTOFREE_JOBS at a time (see scripts/autofree-test.sh).
AUTOFREE_SHARDS = 300
AUTOFREE_JOBS = 4
autofree-test: oldv
	$(V) $(V3_OPTIONS) $(AUTOFREE_OPTIONS) $(VSQL_TEST_OPTIONS) -o bin/autofree-sql-test vsql/sql_test.v
	scripts/autofree-test.sh bin/autofree-sql-test $(AUTOFREE_SHARDS) $(AUTOFREE_JOBS)

# autofree-unit-test runs the other V tests in vsql/ with AUTOFREE_OPTIONS, as
# one program. It fails on memory that's used after it's freed. It doesn't look
# for leaks, because many of the tests don't free their results or close their
# connections.
#
# AUTOFREE_SKIP_TESTS are the test files that it doesn't run. sql is in
# autofree-test, and btree is slow. The C of module doesn't compile, because V
# frees a variable of precompile_c where it isn't declared.
AUTOFREE_SKIP_TESTS = sql btree module
autofree-unit-test: oldv
	SKIP_TESTS="$(AUTOFREE_SKIP_TESTS)" scripts/all-tests.sh
	$(V) $(V3_OPTIONS) $(AUTOFREE_OPTIONS) $(VSQL_TEST_OPTIONS) -o bin/autofree-unit-test vsql/all_test.v
	rm -f vsql/all_test.v
	ASAN_OPTIONS=detect_leaks=0 ./bin/autofree-unit-test

# big-test runs the big suite of "vsql bench" (see docs/benchmark.rst) in memory
# and in a file, with 1,000 MiB of values of 1 to 10 MiB. It fails unless every
# value is read back exactly as it was inserted. It prints how long it took to
# write and read the values. With MAX_RUN_TIME (in seconds), such as
# "MAX_RUN_TIME=60 make big-test", it also fails unless each run takes less than
# that.
big-test: bin/vsql
	$(call big_test_run,)
	rm -f big-test.vsql big-test.vsql.*
	$(call big_test_run,-file big-test.vsql)
	rm -f big-test.vsql big-test.vsql.*

# big_test_run runs the big suite with the options $(1), and prints how long the
# whole run took. With MAX_RUN_TIME, it fails unless that's less than
# MAX_RUN_TIME seconds.
big_test_run = start=$$(date +%s) \
	&& ./bin/vsql bench -suite big -size 1000 $(1) \
	&& seconds=$$(($$(date +%s) - start)) \
	&& echo "big-test took $$seconds seconds" \
	&& if [ -n "$(MAX_RUN_TIME)" ] && [ $$seconds -ge $(MAX_RUN_TIME) ]; then \
		echo "big-test must take less than $(MAX_RUN_TIME) seconds (MAX_RUN_TIME)"; exit 1; fi

# sql-test runs the SQL tests in tests/, and prints how much of vsql/ they
# cover, unless COVERAGE=0. The LCOV file can be used for a line by line report.
# On GitHub Actions the coverage is also added to the job summary.
sql-test: oldv
ifeq ($(COVERAGE),0)
	$(V) $(V3_OPTIONS) -stats $(VSQL_TEST_OPTIONS) $(BUILD_OPTIONS) $(TEST_OPTIMIZE) vsql/sql_test.v
else
	rm -rf coverage/sql-data
	$(V) $(V3_OPTIONS) -stats $(VSQL_TEST_OPTIONS) $(call COVERAGE_OPTIONS,coverage/sql-data) $(BUILD_OPTIONS) $(TEST_OPTIMIZE) vsql/sql_test.v
	$(call vsql_lcov,coverage/sql-data,coverage/sql.lcov)
	$(call coverage_summary,coverage/sql.lcov,SQL test,sql-test-uncovered)
endif

# sql-test-uncovered prints each line that the last "make sql-test" didn't
# cover, such as "vsql/table.v:218: return error(...)".
sql-test-uncovered:
	$(call coverage_uncovered,coverage/sql.lcov,sql-test)

# coverage runs sql-test and unit-test, and fails unless they cover every line
# of vsql/ between them. It's skipped with COVERAGE=0, or when only some of the
# SQL tests run ($$TEST, or $$MEMORY, $$FILE or $$SERVER set to 0).
coverage: sql-test unit-test
ifneq ($(COVERAGE),0)
	$(call vsql_lcov,coverage/sql-data coverage/unit-data,coverage/vsql.lcov)
	$(call coverage_summary,coverage/vsql.lcov,SQL and unit test,coverage-uncovered)
ifeq ($(TEST)$(filter 0,$(MEMORY) $(FILE) $(SERVER)),)
	$(call verify_full_coverage,coverage/vsql.lcov)
endif
endif

# coverage-uncovered prints each line that the last "make coverage" didn't
# cover.
coverage-uncovered:
	$(call coverage_uncovered,coverage/vsql.lcov,coverage)

# vsql_lcov makes the LCOV file $(2) for vsql/ from the coverage in the folders
# $(1). The helpers that only the tests use (vsql/testing_d_vsqltest.v) aren't
# counted.
vsql_lcov = $(V) cover $(1) --filter "$(CURDIR)/vsql/" --lcov $(2).tmp > /dev/null \
	&& awk '/^SF:.*_d_vsqltest\.v$$/ { skip = 1 } !skip { print } /^end_of_record/ { skip = 0 }' $(2).tmp > $(2) \
	&& rm $(2).tmp

# vorm-test runs the unit tests of the ORM driver (vorm/), and prints how much of
# vorm/ they cover, unless COVERAGE=0. See sql-test. It fails unless they cover
# every line of vorm/.
vorm-test: oldv
ifeq ($(COVERAGE),0)
	$(V) $(V3_OPTIONS) -stats $(BUILD_OPTIONS) vorm/vorm_test.v
else
	rm -rf coverage/vorm-data
	$(V) $(V3_OPTIONS) -stats -no-skip-unused -coverage coverage/vorm-data $(BUILD_OPTIONS) vorm/vorm_test.v
	$(V) cover coverage/vorm-data --filter "$(CURDIR)/vorm/" --lcov coverage/vorm.lcov > /dev/null
	$(call coverage_summary,coverage/vorm.lcov,vorm test,vorm-test-uncovered)
	$(call verify_full_coverage,coverage/vorm.lcov)
endif

# vorm-test-uncovered prints each line that the last "make vorm-test" didn't
# cover.
vorm-test-uncovered:
	$(call coverage_uncovered,coverage/vorm.lcov,vorm-test)

# coverage_summary prints the lines covered in the LCOV file $(1), such as
# "SQL test coverage: 92.71% (3509 of 3785 lines, ...)" for $(2) "SQL test".
# $(3) is the target that shows the lines that aren't covered. On GitHub Actions
# it's also added to the job summary.
coverage_summary = @awk -F: '/^LF:/ { total += $$2 } /^LH:/ { hit += $$2 } END { printf "$(2) coverage: %.2f%% (%d of %d lines, run \"make $(3)\" to see the rest)\n", 100 * hit / total, hit, total }' $(1) \
	| tee -a "$${GITHUB_STEP_SUMMARY:-/dev/null}"

# coverage_uncovered prints each line that isn't covered in the LCOV file $(1),
# which is created by the target $(2).
coverage_uncovered = @test -f $(1) || { echo 'Run "make $(2)" first.'; exit 1; }; \
	$(call uncovered_lines,$(1))

# verify_full_coverage fails unless every line in the LCOV file $(1) is covered,
# and prints the lines that aren't.
verify_full_coverage = @awk -F: '/^LF:/ { total += $$2 } /^LH:/ { hit += $$2 } END { exit hit == total ? 0 : 1 }' $(1) \
		|| { echo '$(1) must have 100% coverage. These lines are not covered:'; \
			$(call uncovered_lines,$(1)); exit 1; }

# uncovered_lines prints each line that isn't covered in the LCOV file $(1),
# such as "vsql/table.v:218: return error(...)".
uncovered_lines = awk -v root="$(CURDIR)/" ' \
		/^SF:/ { path = substr($$0, 4); file = path; sub(root, "", file); split("", src); n = 0; \
			while ((getline line < path) > 0) src[++n] = line; close(path) } \
		/^DA:/ { split(substr($$0, 4), da, ","); if (da[2] == 0) { code = src[da[1]]; \
			gsub(/^[ \t]+/, "", code); print file ":" da[1] ": " code } }' $(1)

# CLI Tests

# On Windows the tests run in an MSYS shell (such as Git Bash), where mktemp
# makes paths such as /tmp/tmp.1234 that vsql.exe can't open. TMPDIR is changed
# to the same folder as a Windows path (such as C:/Users/.../Temp), which both
# understand.
ifeq ($(OS),Windows_NT)
CLI_TEST_ENV = TMPDIR="$$(cygpath -m "$${TMPDIR:-/tmp}")"
endif

# cli-test runs the V tests in cmd/vsql-cli/ and then each test in cmd/tests/.
cli-test: $(VSQL_BIN)
	$(V) $(V3_OPTIONS) -enable-globals $(BUILD_OPTIONS) test cmd/vsql-cli/
	for f in `ls cmd/tests/*.sh`; do \
		echo $$f; $(CLI_TEST_ENV) VSQL=$(VSQL_BIN) ./$$f || exit 1; \
	done

concurrency-test: $(VSQL_BIN)
	$(CLI_TEST_ENV) VSQL=$(VSQL_BIN) CONNECTIONS=$(CONNECTIONS) DURATION=$(DURATION) MAX_FAILURE_PERCENT=$(MAX_FAILURE_PERCENT) scripts/concurrency-test.sh

cmd/tests/%: $(VSQL_BIN)
	$(CLI_TEST_ENV) VSQL=$(VSQL_BIN) ./cmd/tests/$*.sh

# App Tests

# The tests for "vsql app" in a headless browser, see docs/testing.rst. They
# aren't part of "make test", since they need Python and Playwright.
app-test: bin/vsql
	VSQL=bin/vsql python3 -m pytest app/tests $(PYTEST)

# Examples

# examples-test runs every example in examples/, built as one program (see
# scripts/all-examples.sh), so vsql is only built once for them.
examples-test:
	scripts/all-examples.sh
	v $(V3_OPTIONS) run examples/all/main.v
	$(MAKE) libvsql-example module-example embed-example

# The C programs that use libvsql must be C99.
LIBVSQL_CC = $(LIBVSQL_C) -std=c99 -pedantic-errors -Wall -Wextra -Werror -Ilibvsql

# libvsql.h and example.c must also work with C++.
LIBVSQL_CXX = $(LIBVSQL_CPP) -x c++ -std=c++11 -pedantic-errors -Wall -Wextra -Werror -Ilibvsql

libvsql-example: $(LIBVSQL)
	$(LIBVSQL_CC) libvsql/example.c -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/libvsql-example
	bin/libvsql-example
	$(LIBVSQL_CXX) libvsql/example.c -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/libvsql-example-cpp
	bin/libvsql-example-cpp

# zig-example runs libvsql/example.zig (see docs/language-zig.rst), with
# libvsql.zig made from libvsql.h by "zig translate-c". It isn't part of "make
# test", since it needs Zig (ZIG).
ZIG ?= zig

zig-example: $(LIBVSQL)
	mkdir -p bin/zig-example
	$(ZIG) translate-c -lc libvsql/libvsql.h > bin/zig-example/libvsql.zig
	cp libvsql/example.zig bin/zig-example/
	cd bin/zig-example && $(ZIG) run example.zig -L$(CURDIR)/bin -lvsql -lc -rpath $(CURDIR)/bin

# module-example compiles libvsql/module/example.mod (see
# docs/sql-client-modules.rst) and runs example_main.c with it. The generated C
# must also be C99 and C++11.
module-example: $(LIBVSQL) $(VSQL_BIN)
	$(call module_program,example)

# module-test is like module-example, for the tests of the generated C in
# libvsql/module/test_main.c. It's linked with a second module,
# test_other.mod (Feature F181, "Multiple module support").
module-test: $(LIBVSQL) $(VSQL_BIN)
	$(VSQL_BIN) module libvsql/module/test_other.mod
	$(call module_program,test,libvsql/module/test_other.c)
	$(call module_program,test_returned_length)
	$(call module_program,test_decfloat)
	$(call module_program,test_binary)
	$(call module_program,test_lob)
	$(call module_program,test_interval)
	$(call module_program,test_more)
	$(call module_program,test_updatability)

# module_program compiles libvsql/module/$(1).mod and runs $(1)_main.c with it
# (and the C files in $(2)).
module_program = $(VSQL_BIN) module libvsql/module/$(1).mod \
	&& $(LIBVSQL_CC) libvsql/module/$(1).c $(2) libvsql/module/$(1)_main.c -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/module-$(1) \
	&& bin/module-$(1) \
	&& $(LIBVSQL_CXX) libvsql/module/$(1).c $(2) libvsql/module/$(1)_main.c -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/module-$(1)-cpp \
	&& bin/module-$(1)-cpp

# embed-example precompiles libvsql/embed/example.sqc (see
# docs/embedded-sql-c.rst) and runs it. The generated C must also be C99 and C++11.
embed-example: $(LIBVSQL) $(VSQL_BIN)
	$(VSQL_BIN) precompile libvsql/embed/example.sqc
	$(LIBVSQL_CC) libvsql/embed/example.c -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/embed-example
	bin/embed-example
	$(LIBVSQL_CXX) libvsql/embed/example.c -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/embed-example-cpp
	bin/embed-example-cpp

# embed-test is like embed-example, for the tests of the C generated from
# libvsql/embed/test.sqc.
embed-test: $(LIBVSQL) $(VSQL_BIN)
	$(VSQL_BIN) precompile libvsql/embed/test.sqc
	$(LIBVSQL_CC) libvsql/embed/test.c -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/embed-test
	bin/embed-test
	$(LIBVSQL_CXX) libvsql/embed/test.c -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/embed-test-cpp
	bin/embed-test-cpp

# libvsql-test is libvsql-c-test, the check of libvsql.h's constants and
# libvsql-coverage, which need V. libvsql-c-test is only the C tests, so
# amalgamation-test can run it without V.
libvsql-test: libvsql-c-test libvsql-coverage
	v run scripts/check-libvsql-constants.vsh

# GREETING_TESTS are the tests of the greeting extension, which need a libvsql
# that has it compiled in. The Release job runs them (see
# .github/workflows/greeting-test.sh).
GREETING_TESTS = libvsql/greeting_test.c
LIBVSQL_TESTS = $(filter-out $(GREETING_TESTS),$(wildcard libvsql/*_test.c))

# libvsql-coverage builds libvsql with V's coverage (in bin/coverage/), runs the
# C tests and programs of libvsql-c-test with it, and fails unless they cover
# every line of libvsql/. It's skipped with COVERAGE=0, and on Windows, where
# the release build of the DLL is the only one.
#
# This build isn't a release, so it has no BUILD VERSION. The C tests expect
# the tag as the BUILD VERSION when GITHUB_REF is a tag (see
# std_3_6_38_get_info_test.c), so they run with an empty GITHUB_REF here.
LIBVSQL_COVERAGE = bin/coverage/$(notdir $(LIBVSQL))
LIBVSQL_COVERAGE_LINK = -Lbin/coverage -lvsql -Wl,-rpath,$(CURDIR)/bin/coverage
LIBVSQL_COVERAGE_SKIP = $(filter 0,$(COVERAGE))$(filter Windows_NT,$(OS))

libvsql-coverage:
ifeq ($(LIBVSQL_COVERAGE_SKIP),)
	rm -rf coverage/libvsql-data bin/coverage
	mkdir -p bin/coverage
	$(V) $(V3_OPTIONS) -enable-globals -shared $(call COVERAGE_OPTIONS,coverage/libvsql-data) $(BUILD_OPTIONS) -o bin/coverage/libvsql libvsql/lib
ifeq ($(shell uname),Darwin)
	install_name_tool -id @rpath/libvsql.dylib $(LIBVSQL_COVERAGE)
endif
	$(call LIBVSQL_TEST_EXTENSIONS,bin/coverage)
	$(LIBVSQL_CC) -DEXTENSION_DIR='"bin/coverage"' libvsql/test.c $(LIBVSQL_TESTS) $(LIBVSQL_PTHREAD) $(LIBVSQL_COVERAGE_LINK) -o bin/coverage/libvsql-test
	GITHUB_REF= bin/coverage/libvsql-test
	$(LIBVSQL_CC) libvsql/first_call.c $(LIBVSQL_PTHREAD) $(LIBVSQL_COVERAGE_LINK) -o bin/coverage/libvsql-first-call
	bin/coverage/libvsql-first-call
	$(LIBVSQL_CC) libvsql/load_thread.c $(LIBVSQL_PTHREAD) $(LIBVSQL_DL) -o bin/coverage/libvsql-load-thread
	bin/coverage/libvsql-load-thread $(LIBVSQL_COVERAGE)
	$(V) $(V3_OPTIONS) -enable-globals $(call COVERAGE_OPTIONS,coverage/libvsql-data) $(BUILD_OPTIONS) test libvsql/extension_loader_test.v
	$(V) cover coverage/libvsql-data --filter "$(CURDIR)/libvsql/" --lcov coverage/libvsql.lcov > /dev/null
	$(call coverage_summary,coverage/libvsql.lcov,libvsql test,libvsql-coverage-uncovered)
	$(call verify_full_coverage,coverage/libvsql.lcov)
endif

# libvsql-coverage-uncovered prints each line that the last "make
# libvsql-coverage" didn't cover.
libvsql-coverage-uncovered:
	$(call coverage_uncovered,coverage/libvsql.lcov,libvsql-coverage)

libvsql-c-test: $(LIBVSQL)
	$(call LIBVSQL_TEST_EXTENSIONS,bin)
	$(LIBVSQL_CC) -DEXTENSION_DIR='"bin"' libvsql/test.c $(LIBVSQL_TESTS) $(LIBVSQL_PTHREAD) -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/libvsql-test
	bin/libvsql-test
	$(LIBVSQL_CC) libvsql/first_call.c $(LIBVSQL_PTHREAD) -Lbin -lvsql $(LIBVSQL_RPATH) -o bin/libvsql-first-call
	i=0; while [ $$i -lt 20 ]; do bin/libvsql-first-call || exit 1; i=$$((i+1)); done
	$(LIBVSQL_CC) libvsql/load_thread.c $(LIBVSQL_PTHREAD) $(LIBVSQL_DL) -o bin/libvsql-load-thread
	bin/libvsql-load-thread $(LIBVSQL)

examples/%:
	v $(V3_OPTIONS) run examples/$*.v

# Benchmarking

# calibrate-costs prints the weights of the work of a step for ACTUAL_COST, and
# the steps whose time the weights fit worst. WRITE=1 also writes them to
# vsql/cost_weights.v (see scripts/calibrate-costs.v).
calibrate-costs:
	$(V) $(V3_OPTIONS) -prod -o bin/calibrate-costs scripts/calibrate-costs.v
	WRITE=$(WRITE) ./bin/calibrate-costs
ifneq ($(WRITE),)
	$(V) fmt -w vsql/cost_weights.v
endif

bench: bench-on-disk bench-memory

bench-on-disk: bin/vsql
	rm -f bench.vsql bench.vsql.wal bench.vsql.session bench.vsql.isolation
	./bin/vsql bench -file bench.vsql

bench-memory: bin/vsql
	./bin/vsql bench -memory
