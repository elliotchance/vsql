# Working on vsql

This is the guide for everyone who changes vsql, and it is written so that a
coding agent can follow it. Read "Before you start" and "Rules for every
change", then the checklist for your type of change. Do "Before you push" each
time that you push.

It has what reviews find most often. The details are in the docs, so read the
page when the guide names one:

| Topic | Page |
| --- | --- |
| Building, code comments, writing docs, how the parser decides | `docs/contributing.rst` |
| Test suites, test file names, all of the `/* directives */` | `docs/testing.rst` |
| Editions of the standard, index rows, citations | `docs/standard-index.rst` |
| Feature IDs of vsql extensions (`VXXX-YY`) | `docs/sql-flagging.rst` |
| File layout, versions and compatibility | `docs/file-format.rst` |
| Optimization codes (`QXXX-YY`) | `docs/query-optimizations.rst` |

**Improve this guide when you can.** If it is wrong, not clear or out of date, or
if a review or CI finds a problem that it could have prevented, change it. A small
change can be in the same pull request as your work, and a larger one gets its
own. Say in the description what you changed in the guide and why. Write the
general rule, not the story of one pull request, and remove a rule when it is no
longer true. Do not weaken a rule only because your change does not follow it.

## Before you start

1. **Start from the newest main.** It changes many times a day. Run
   `git fetch origin main` first, not only when there is a conflict.
2. **Make sure that nobody did it already.** Search main and the open pull
   requests for the feature ID, the statement and the issue number
   (`gh pr list --search "T321"`). If your change needs an open pull request,
   base your branch on that branch and say so in the description.
3. **Read the whole issue.** Each thing that it asks for (an overload, a
   compatibility page, an example) is part of the work.
4. **Check the claim against the standard.** An issue or a review comment can be
   wrong. The Syntax Rules give the declared type, but the General Rules give
   the value, so read both. If the issue is wrong, say so there and do not write
   the code.
5. **For a bug, see it fail on main first.** A test that already passes on main
   does not show a fix. That change is a refactor or a new test, so call it that.
6. **Keep it small.** One feature or fix for each pull request. Do not mix
   changes to `app/` with changes to `vsql/`. Do not add an abstraction, header or
   option that the change does not need.

## Rules for every change

### The standard

- The pinned editions are in `docs/standard/editions.txt` (Part 2 is SQL:2023).
  Rule numbers and features are different in other editions, and in what a model
  remembers. Never cite a rule from memory.
- The PDFs are not in git, and the index has only titles and numbers. If you
  cannot read the text of a rule, say that in the pull request. Do not guess.
  Never copy the text of the standard into the repository.
- A citation has exactly this form, and it goes on the code that does the rule:
  `// ISO/IEC 9075-2:2023, 8.8, <null predicate>, General Rules, 2.a`
- vsql follows the syntax of the standard, not of PostgreSQL. Do not add an
  extension to make a standard feature easier to implement. Implement a smaller
  part of the standard instead.
- **All syntax or behavior that is not in the standard is an extension**, and
  needs a `VXXX-YY` flag. This includes an optional word that the standard does
  not have, and a standard clause in a location where it is not permitted.
- Do not accept a clause and then ignore it. Return an error.

### Tests

- Put tests in SQL files in `tests/`. Use a V test only for something that SQL
  cannot show.
- The prefix of the file name is important: `std_PART_SUBCLAUSE_` for the
  standard, `vNNN_` for an extension, `qNNN_` for an optimization and
  `impl_AREA_` for the implementation. Do not add tests of an extension to a
  `std_` file.
- Examine the edge cases, not only the usual case:
  - `NULL`, an empty table, zero rows, and a subquery with more than one row;
  - `CHAR` padding, characters that are not ASCII, and a zero-length string;
  - the largest and smallest values, overflow, and `DECFLOAT`;
  - a dynamic parameter (`/* params */`) and a prepared statement;
  - a view, `CHECK`, `DEFAULT`, generated column and function body that uses it;
  - each error that the code can return, with its SQLSTATE.
- Test each claim that you make in the docs or in the description, such as "it
  cannot have `WITH TIME ZONE`".
- Tests must cover every line of `vsql/`, `vorm/` and `libvsql/`. Do not leave a
  branch that nothing can get to. Change the code so that it does not exist.
- A `-- #` comment explains why a case is there. Make sure that it agrees with the
  output below it. Keep the comments that exist when you change a file.
- In a block, `/* extensions ... */` goes before `/* flags */`.
- `SELECT` from `vsql.last_explain` replaces the last plan. To see two steps, read
  them in one query.

### Documentation

Change the docs in the same pull request. Then find the text that your change
makes wrong, because reviews find this most often:

```sh
grep -rniE 'the_name|TXXX' docs vsql libvsql tests README.md
```

- Search for the name, the feature ID, the related syntax, and for "not
  supported", "No equivalent", "only" and "always" near them. Search the comments
  of the code too.
- `docs/compatibility-*.rst` tell users what to write instead of a feature of
  PostgreSQL, MySQL, SQLite or a spreadsheet. A new function, type or operator
  usually changes one or more of them.
- Pages that are generated are listed in `docs/contributing.rst`. Change their
  source, and run `make snippets`.
- Each statement has its own page, which `docs/sql-reference.rst` lists. Do not put
  `DROP X` or `ALTER X` on the page of `CREATE X`.
- Docs say what vsql does now. Do not describe an earlier version of the change,
  or something in a different open pull request.

### Comments and text

- Comments, the pages of `docs/` and the README are in Simplified Technical
  English. CI checks them. Write short sentences, with no
  contractions and no Latin abbreviations ("e.g.", "i.e."). Write "lets" or
  "permits", not "allows".
- `vernacular.baseline` is only for bugs of vernacular. Do not add your own errors
  to it. Change the sentence.
- A comment tells why, and it must stay true. If you change the code, read the
  comment above it again.

### V

- vsql uses V master (`v up`), the same as CI. `bin/vsql` also needs the `cli`
  module, which is not in V (`v install cli`).
- `pub` items and all fields of a `pub struct` (also private fields) are in
  `docs/v-api.rst`. Run `make snippets` after you change one.
- Do not put a large sum type such as a `Stmt` in a string (`'${stmt}'`). It adds
  a very large stack frame. Use `stmt.type_name()`.
- V does not free closures. Work that registers functions or virtual tables on a
  connection goes through `Connection.keep`.
- `-prod` rejects some code that the tests accept. This check takes less than a
  minute: `v -n -nocache -enable-globals -prod -check cmd/vsql-cli`.
- Top-level names in `vsql/*_test.v` must be different in all of the files,
  because `make all-test` puts them in one program. This is also true for
  `examples/`.

### Memory and owners

vsql uses the garbage collector of V now. But the goal is to build it without
one (#1925), and that is possible only when each value has one clear owner.
These rules also make the code easier to read, so follow them in new code:

- **One owner.** One struct or function owns each value. All other code borrows
  it (a `&T`) and does not keep it for longer than the owner. Say in the comment
  of a field who owns the value, if the field only borrows it.
- **The statement owns what the planner makes.** Do not keep a plan in more than
  one place. Make it with `conn.new_plan()`, and give its id to other functions
  (see `PlanMemory`).
- **Copy, and then change the copy in place.** Do not make a new struct from
  parts of an old one (`T{...old, field: x}`) when the two live at the same time.
  They share each list and map that you did not replace.
- **Do not copy a list only to put it back later.** Use a flag or a number for
  the state that changes. If you must save some fields, put them in one struct.
  Give it a begin function and an end function, and call the end in a `defer`.
- **Data, not closures.** If a wrapper only needs some values, put the values in
  a struct and call one function with it.
- **Short functions.** A value ends with the function that owns it. Thus, a long
  function keeps all of its values until its end.
- Do not free memory by hand. If V does not free a value that has one owner, that
  is a bug of V, so report it there.

## Checklists

Each checklist is in addition to the rules above. A good start is a merged pull
request of the same type: `git log --oneline -- tests/v414_typeof.sql`, and then
`git show --stat`.

### A feature or rule of the standard

- [ ] `docs/standard/partN/*.txt`: set each row that the change affects, not only
      the main rule. Look at all rows of the Subclause, and at the rows that say
      `n/a` or `missing` because of this feature (`grep -rn 'TXXX' docs/standard`).
- [ ] Each code file in a row cites that Subclause and rule. Each test in a row
      really tests that rule. `implemented` is only for a rule that the code does.
- [ ] The parser flags the feature (`p.flag('TXXX')`), as its Conformance Rules
      say. Use `Connection.resolved_features` if this depends on what a name is.
      A test with `/* flags */` shows the flag, and also shows that the
      Core form does not have it.
- [ ] `docs/sql-compliance-9075-N.rst`: ✅ only if all of the feature works, with
      the features that it implies. If not, ⭕ or ❌, with what is missing.
- [ ] Do not write the number of ✅ in the docs. The `:features:` role counts them
      (see `docs/compliance_counts.py`).
- [ ] The page of the statement, type or expression has the syntax, a description,
      the errors and an example.

### An extension (`VXXX-YY`)

- [ ] Use the group for the thing that you extend (see `docs/sql-flagging.rst`),
      not the next free number. Add a code for each separate extension.
- [ ] `vsql/std_1_9_6_sql_flagger.v`: the list of codes. Use the same group title as
      the docs.
- [ ] `docs/sql-flagging-vNxx.rst`: the table, and a Conformance Rule.
- [ ] The parser or planner flags it, in all of the locations that accept it.
- [ ] `tests/vNNN_*.sql`, with `/* extensions */`, and one or more `/* flags */`.
- [ ] The page of the statement or function says that it is an extension.

### A key word

- [ ] `vsql/tokens.v`: the token, with the next free number, and its label at the
      same position at the end of `token_labels`. Different open pull requests
      frequently use the same number.
- [ ] A reserved word of the standard (5.2) stays reserved, also if an extension
      uses it. A different word must be in `non_reserved_word_names`, so that
      the names that people use now still work. Test it as a column name.
- [ ] A word that only an extension uses is also in `extension_keywords()`
      (`vsql/lexer.v`).
- [ ] `make snippets` writes `docs/keywords.rst`.

### A function

- [ ] Register it with its Feature IDs, for each type that similar functions
      have. For example, a function like `LOG10` also has a `DECFLOAT` version
      (`vsql/decfloat.v`).
- [ ] `vsql/v601_function_docs.v`: its `FunctionDoc`. Then add its heading and
      types to `docs/functions-<category>.rst`, and run `make snippets`.
- [ ] An extension that is called like an ordinary function also works as
      `VSQL.NAME(...)`, and `VSQL.FUNCTIONS` shows its schema and result type.
- [ ] The compatibility pages, and `docs/sqlstate.rst` if it returns an error that
      the page describes by function.

### A statement

- [ ] Its type is in `Stmt` and in the `match` statements of `vsql/prepare.v`, and
      the parser gets to it from `vsql/parser.v`.
- [ ] `command_function()` returns its name and code from Table 39 of Part 2 (a
      negative code for an extension), with a case in `test_command_function`
      (`vsql/api_test.v`).
- [ ] If it writes, it is in `vsql/std_2_17_3_transaction_characteristics.v`, so
      that it fails in a `READ ONLY` transaction.
- [ ] A statement that fails changes nothing. Zero rows is a `02000` warning when
      the standard says so.
- [ ] A new docs page is in `docs/sql-reference.rst`.

### A schema object

An object that vsql stores (such as a table, collation or function) has the most
locations to change. In addition to the checklist for a statement:

- [ ] A key prefix that is free on main *and* in the open pull requests, in the
      table of `docs/file-format.rst`, with a section for the object. See "The
      file format" below.
- [ ] `ROLLBACK` and `ROLLBACK TO SAVEPOINT` remove it, in `:memory:` *and* in a
      file. If a connection keeps the object in memory, add its prefix to the
      lists in `vsql/page.v`, `vsql/std_2_17_8_rollback_statement.v` and
      `vsql/std_2_17_5_savepoint_statement.v`. Use the name after the rollback,
      and read its `INFORMATION_SCHEMA` view.
- [ ] A different connection sees a change. A cache must use the `schema_version`
      of the header, or it stays old after a rollback too.
- [ ] `DROP ... RESTRICT` fails when something uses it: a view, `CHECK`, `DEFAULT`,
      column, or the body of an SQL function. `CASCADE` drops what the standard
      says. Use the code that finds dependents now, and do not copy it.
- [ ] `DROP SCHEMA` and `CREATE SCHEMA` with elements include it.
- [ ] `vsql out` writes it before the objects that need it, and `vsql in` gives the
      same database. Compare the constraints and the definitions, not only the
      rows, and do it two times. A second dump must be the same as the first.
- [ ] The `INFORMATION_SCHEMA` or `VSQL` views show it, with their docs
      (`docs/information-schema.rst`, `docs/vsql-schema.rst`). The tests that list
      all of the views change too.
- [ ] A name of the object is accepted only where the standard permits it. A
      `<data type>` is not a `<data type or domain name>`.

### The file format

Read "Compatibility" in `docs/file-format.rst` first. A mistake here can lose the
data of a user.

- [ ] New syntax in a definition that vsql stores as SQL does **not** need a new
      version. An older vsql cannot parse it, so it does not open the file.
- [ ] A new type of object, or a write that an older vsql would do incorrectly,
      increases the *Write Version*, on first use only.
- [ ] A new encoding of a value also increases the *Read Version*, on first use.
- [ ] For a new version, use the next number after main. Change
      `file_format_version` and its comment in `vsql/header.v`, add a row to the
      version table, change the sentence above the table, and change
      `tests/impl_storage_faults.sql`. Never change the row of an older version.
- [ ] If two open pull requests use the same number, the second one to merge takes
      the next number, in the code, docs, tests and description.
- [ ] Open a file from the last release with your build, and a file from your build
      with the last release.

### An optimization or a planner change

- [ ] The results are the same with it on and off. Compare them, for example with
      `NULL`, `CHAR` padding, mixed numeric types, `LEFT JOIN` rows with no match,
      `OR`, and a filter that keeps few rows.
- [ ] Each new decision has a `QXXX-YY` code: a constant and a description in
      `vsql/query_optimizations.v`, in sequence, and a check of
      `conn.optimization_enabled(...)`, so that `SET OPTIMIZATIONS` can stop it.
- [ ] `docs/query-optimizations-qNxx.rst`: the table, a `**QXXX-YY**:` paragraph with
      the rules, and each step that shows the code. Change the rules of the other
      codes that it affects.
- [ ] Tests in **all** of these: its own `tests/qNNN_*.sql` (on, and then off),
      `tests/impl_query_optimizations_explain.sql`,
      `tests/v016_show_optimizations.sql` and `tests/v017_set_optimizations.sql`.
- [ ] It is not slower when it does not help. Measure the worst case, on main and on
      your branch.
- [ ] If it uses the statistics, change `docs/vacuum.rst`. A value outside the
      smallest and largest values is an estimate of 0 rows.
- [ ] If the work that a cost counts changes, see `make calibrate-costs` in
      `docs/testing.rst`.

### libvsql and the C API

- [ ] Each public function and constant is in `libvsql/libvsql.h`, and a constant has
      the same value in `libvsql/*.v`. Exported names start with `SQL`, `VSQL` or
      `vsql_`.
- [ ] Tests are in the `_test.c` file next to the V file. The C is C99, and
      `libvsql.h` also compiles as C++.
- [ ] Run `make libvsql-test`, `make c-fmt` and `make snippets`.

### The command line, server and app

- [ ] A command or option has its docs in `docs/cli-*.rst`, and a test in
      `cmd/tests/*.sh`.
- [ ] A change to `app/` has a test in `app/tests/`, which uses `pages.py`.

## Before you push

Do this for each push, also for a rebase.

1. **Make sure that your branch has all of your last work.** A force push of an old
   local copy has removed reviewed fixes many times. Fetch, and compare:

   ```sh
   git fetch origin
   git range-diff origin/main origin/<branch> HEAD
   ```

   If a commit or a fix is missing, stop. Then push with
   `git push --force-with-lease`, never with `--force`.

2. **After a rebase, read each conflict again.** Look for lines that are there two
   times, for calls that main moved, and for numbers that main uses now: the file
   format version, key prefix, token, `VXXX-YY` code and mandatory count. If a
   feature that merged since can use your feature (such as SQL functions with a
   new type), support that and test it too.

3. **Run the checks.** CI stops at the first check that fails, so one failure hides
   the next:

   ```sh
   make fmt snippets
   make check-standard-index check-function-index check-docs-links
   make check-vernacular VERNACULAR=path/to/vernacular
   v -n -nocache -enable-globals -prod -check cmd/vsql-cli
   TEST=std_2_8_7_ make sql-test   # the tests of your change
   make all-test                   # all tests of vsql/, with the coverage
   ```

   - Build vernacular from the commit in `.github/workflows/ci.yml`
     (`VERNACULAR_COMMIT`), because other versions report different problems.
     The check reads only the files that git tracks, so `git add` a new file
     first. If not, it passes and CI fails.
   - Run `make docs` if you changed a page. **CI does not run at all for a pull
     request that changes only `.rst` and `.md` files**, so nobody else finds the
     error until the next pull request fails.
   - If you changed C files, also run `make c-fmt`.
   - If you cannot run a check, say which one in the description.

4. **Look at the diff.** `git status` and `git diff origin/main...HEAD` must have
   only your change: no binaries, database files or debug output, and no comments
   or last newlines that you removed by accident. Add files by name, not with
   `git add -A`.

5. **Make the title and description agree with the code that you push.** They
   become the commit message, because pull requests are squashed.

## The pull request

- **Title:** `area: What changes`, such as `functions: Add LOG2`. The commit has
  the same title.
- **Description:** what changes and why, in a few sentences. Include what does not
  work yet and what users can notice. If the file format changes, say that an
  older vsql cannot write (or read) the file. Do not include a claim that you did
  not test, or a file that is not in the change.
- **Issue:** `Fixes #N` only if the change does everything that the issue asks. If
  not, write `References #N` and what is left. The issue must be open and must
  describe this change.
- **Labels and milestone:** the same as the issue. A maintainer sets them if you
  cannot.

### Review

- Answer each point: fixed (with the commit), or why not. If you do only some of
  them, say which ones are left.
- Read all of the review comments again before you push, also from earlier
  reviews. A point stays open until it is fixed.
- A review can be wrong. If a comment does not agree with the standard, cite the
  rule in your answer.
- When you fix one case, look for the same problem in similar code.
- "Ready for landing" is for that commit. If you change more than a rebase needs,
  say what changed.
