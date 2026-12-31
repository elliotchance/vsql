# The V patch of the autofree build

`autofree.patch` has the fixes to V that vsql needs to build with `-autofree -gc none`. The Autofree job in `ci.yml` pins V to `V_COMMIT` (ddfe5180, 2026-12-21) and applies the patch to it. This page lists the pull requests and issues in [vlang/v](https://github.com/vlang/v) to follow up on, as of 2026-12-31.

| What | Count | What to do |
| --- | --- | --- |
| [Open PRs in the patch](#open-prs-in-the-patch) | 14 | Get them merged |
| [Closed PRs in the patch](#closed-prs-in-the-patch) | 19 | Check that V master has another fix |
| [Open PRs that are not in the patch](#open-prs-that-are-not-in-the-patch) | 100 | Get them merged before `V_COMMIT` moves |
| [Open issues without a PR](#open-issues-without-a-pr) | 26 | Fix them |
| [Merged PRs in the patch](#merged-prs-in-the-patch) | 80 | Remove them from the patch when `V_COMMIT` moves |

The patch is one diff that does not name its PRs. The lists come from a comparison of the lines that each PR adds with the lines of the patch. A PR is in the patch if at least half of its lines are there. Approximately 45% of the lines of the patch match none of these PRs. They are earlier versions of fixes that changed in review, or fixes without a PR.

## Open PRs in the patch

| PR | What it does | Issue |
| --- | --- | --- |
| [#36432](https://github.com/vlang/v/pull/36432) | autofree: Free more new strings that only one expression reads | [#36387](https://github.com/vlang/v/issues/36387), [#36388](https://github.com/vlang/v/issues/36388), [#36389](https://github.com/vlang/v/issues/36389), [#36390](https://github.com/vlang/v/issues/36390), [#36391](https://github.com/vlang/v/issues/36391), [#36392](https://github.com/vlang/v/issues/36392) |
| [#36433](https://github.com/vlang/v/pull/36433) | autofree: Free an unused `f()!` result that is a sum type or an interface | [#36414](https://github.com/vlang/v/issues/36414) |
| [#37559](https://github.com/vlang/v/pull/37559) | autofree: Free a returned array literal that has a field of a parameter | [#36062](https://github.com/vlang/v/issues/36062), [#36071](https://github.com/vlang/v/issues/36071) |
| [#37567](https://github.com/vlang/v/pull/37567) | autofree: Fix the cleanup of a defer after a failed assert | [#36145](https://github.com/vlang/v/issues/36145) |
| [#37568](https://github.com/vlang/v/pull/37568) | transform: Keep the alias type of a value that is stored before a call | [#37555](https://github.com/vlang/v/issues/37555) |
| [#37569](https://github.com/vlang/v/pull/37569) | transform: Evaluate the receiver of contains only one time | [#37560](https://github.com/vlang/v/issues/37560) |
| [#37571](https://github.com/vlang/v/pull/37571) | autofree: Free the values of a custom iterator in a for loop | [#37558](https://github.com/vlang/v/issues/37558) |
| [#37739](https://github.com/vlang/v/pull/37739) | autofree: Copy a borrowed `if` or `match` branch into a struct field | [#37652](https://github.com/vlang/v/issues/37652) |
| [#37798](https://github.com/vlang/v/pull/37798) | autofree: Copy an element of a borrowed array when it is stored | [#37664](https://github.com/vlang/v/issues/37664) |
| [#37927](https://github.com/vlang/v/pull/37927) | autofree: Free a struct literal that is a sum type argument | [#35968](https://github.com/vlang/v/issues/35968) |
| [#37928](https://github.com/vlang/v/pull/37928) | autofree: Free a returned array of returned struct literals | [#37681](https://github.com/vlang/v/issues/37681) |
| [#39255](https://github.com/vlang/v/pull/39255) | autofree: Copy the base of a struct update in a branch (fix #34960) | [#34960](https://github.com/vlang/v/issues/34960) |
| [#39632](https://github.com/vlang/v/pull/39632) | autofree: Free a local that a defer block assigns to a field, at every return of the function | none |
| [#39633](https://github.com/vlang/v/pull/39633) | autofree: Free the error of a call if the or block gives several values | none |

The patch has an earlier version of #37739 and #37798.

## Closed PRs in the patch

These PRs were closed without a merge. If the issue is open, the problem still needs a new PR. If it is closed, V has a different fix.

| PR | What it does | Issue |
| --- | --- | --- |
| [#35436](https://github.com/vlang/v/pull/35436) | compress.deflate: Copy the output before BitWriter replaces its buffer | [#35435](https://github.com/vlang/v/issues/35435) (closed) |
| [#35471](https://github.com/vlang/v/pull/35471) | transform: Do not free the message of error_with_code() under -autofree | [#35468](https://github.com/vlang/v/issues/35468) (closed) |
| [#35564](https://github.com/vlang/v/pull/35564) | transform: Call the clone() of a mapped element once | [#35561](https://github.com/vlang/v/issues/35561) (closed) |
| [#35676](https://github.com/vlang/v/pull/35676) | checker: Count a noescape C argument as a read of a parameter | [#35674](https://github.com/vlang/v/issues/35674) (closed) |
| [#35712](https://github.com/vlang/v/pull/35712) | autofree: Free a struct literal receiver that has a local in a field | [#35708](https://github.com/vlang/v/issues/35708) (closed) |
| [#35767](https://github.com/vlang/v/pull/35767) | ownership: Do not copy a parameter by calling the clone method it is in | [#35765](https://github.com/vlang/v/issues/35765) (closed) |
| [#35873](https://github.com/vlang/v/pull/35873) | ownership: Settle return summaries before checking bodies with -autofree | [#35870](https://github.com/vlang/v/issues/35870) (closed) |
| [#35994](https://github.com/vlang/v/pull/35994) | os: Mark C functions that only read a path as noescape | [#35735](https://github.com/vlang/v/issues/35735) (open), [#36045](https://github.com/vlang/v/issues/36045) (open) |
| [#36008](https://github.com/vlang/v/pull/36008) | checker: Free a returned array when each return gives a new array | [#35903](https://github.com/vlang/v/issues/35903) (closed) |
| [#36010](https://github.com/vlang/v/pull/36010) | checker: Free the buffer of a clone() that is appended to an array | [#35969](https://github.com/vlang/v/issues/35969) (open) |
| [#36047](https://github.com/vlang/v/pull/36047) | checker: Skip the code after a block that always returns for a parameter | [#36013](https://github.com/vlang/v/issues/36013) (closed) |
| [#36060](https://github.com/vlang/v/pull/36060) | checker: Free the replaced field when a struct update reads it | [#36042](https://github.com/vlang/v/issues/36042) (closed) |
| [#36061](https://github.com/vlang/v/pull/36061) | checker: Free the string that an interface method returns | [#36043](https://github.com/vlang/v/issues/36043) (closed) |
| [#36094](https://github.com/vlang/v/pull/36094) | autofree: Copy a value that is appended to an array with an alias type | [#36066](https://github.com/vlang/v/issues/36066) (closed) |
| [#36096](https://github.com/vlang/v/pull/36096) | autofree: Free an appended array that a function returns as a slice of a local | [#36077](https://github.com/vlang/v/issues/36077) (closed) |
| [#36110](https://github.com/vlang/v/pull/36110) | autofree: Do not copy a slice in a struct literal argument that a call only reads | [#36099](https://github.com/vlang/v/issues/36099) (closed) |
| [#36115](https://github.com/vlang/v/pull/36115) | autofree: Free an error that only some paths of an or block keep | [#36103](https://github.com/vlang/v/issues/36103) (closed) |
| [#36511](https://github.com/vlang/v/pull/36511) | transform: Give each parallel worker its own ownership state | [#36498](https://github.com/vlang/v/issues/36498) |
| [#38171](https://github.com/vlang/v/pull/38171) | autofree: Copy an updated parameter that has a pointer or option field | [#35768](https://github.com/vlang/v/issues/35768) |

## Open PRs that are not in the patch

These PRs fix problems that vsql has with a newer V, or that the rebase of the branch found. `V_COMMIT` must not move before [#36480](https://github.com/vlang/v/pull/36480) is merged.

| PR | What it does | Issue |
| --- | --- | --- |
| [#36439](https://github.com/vlang/v/pull/36439) | tests: Expect autofree to drop a result that has a copy of a global string | none |
| [#36480](https://github.com/vlang/v/pull/36480) | ownership: Do not use the summary of a function for a local with the same name | [#36435](https://github.com/vlang/v/issues/36435) |
| [#37019](https://github.com/vlang/v/pull/37019) | autofree: Fix map() on a receiver with a captured parameter | [#36148](https://github.com/vlang/v/issues/36148), [#36919](https://github.com/vlang/v/issues/36919) |
| [#37023](https://github.com/vlang/v/pull/37023) | autofree: Free the result of a method that returns a method call | [#36950](https://github.com/vlang/v/issues/36950), [#37551](https://github.com/vlang/v/issues/37551) |
| [#37266](https://github.com/vlang/v/pull/37266) | autofree: Free an appended slice of a local dynamic array | [#36956](https://github.com/vlang/v/issues/36956) |
| [#37279](https://github.com/vlang/v/pull/37279) | autofree: Free a result that has a local of the callee | [#36925](https://github.com/vlang/v/issues/36925), [#37590](https://github.com/vlang/v/issues/37590) |
| [#37542](https://github.com/vlang/v/pull/37542) | autofree: Keep the noescape promise of a C function that is declared again | none |
| [#37543](https://github.com/vlang/v/pull/37543) | autofree: Free the argument of a function with the name of a C function | [#37267](https://github.com/vlang/v/issues/37267) |
| [#37544](https://github.com/vlang/v/pull/37544) | autofree: Free the string of a sum type method that matches its variants | [#37268](https://github.com/vlang/v/issues/37268) |
| [#37547](https://github.com/vlang/v/pull/37547) | autofree: Free the error of a failed if guard | [#37165](https://github.com/vlang/v/issues/37165) |
| [#37550](https://github.com/vlang/v/pull/37550) | autofree: Free a builtin method's new string that a variant returns | [#37545](https://github.com/vlang/v/issues/37545) |
| [#37557](https://github.com/vlang/v/pull/37557) | autofree: Free a new string from a branch or local that a variant returns | [#37548](https://github.com/vlang/v/issues/37548) |
| [#37561](https://github.com/vlang/v/pull/37561) | autofree: Do not copy an argument that a generic function only returns | [#37549](https://github.com/vlang/v/issues/37549) |
| [#37588](https://github.com/vlang/v/pull/37588) | autofree: Free an array literal argument whose elements are cloned | [#37573](https://github.com/vlang/v/issues/37573) |
| [#37600](https://github.com/vlang/v/pull/37600) | autofree: Free a returned map() or bytestr() that is used directly | [#37574](https://github.com/vlang/v/issues/37574), [#37575](https://github.com/vlang/v/issues/37575) |
| [#37617](https://github.com/vlang/v/pull/37617) | autofree: Free a returned local that the function changed | [#37577](https://github.com/vlang/v/issues/37577), [#37578](https://github.com/vlang/v/issues/37578) |
| [#37636](https://github.com/vlang/v/pull/37636) | autofree: Free a parameter if another path returns a new struct | [#37582](https://github.com/vlang/v/issues/37582) |
| [#37637](https://github.com/vlang/v/pull/37637) | autofree: Free a returned array of sum types or of types with a clone() | [#37583](https://github.com/vlang/v/issues/37583) |
| [#37659](https://github.com/vlang/v/pull/37659) | autofree: Free an array whose elements have an option with a clone() | [#37585](https://github.com/vlang/v/issues/37585) |
| [#37667](https://github.com/vlang/v/pull/37667) | autofree: Free a returned array with a join() of a field, or with `[]T{}` on another path | [#37598](https://github.com/vlang/v/issues/37598), [#37599](https://github.com/vlang/v/issues/37599) |
| [#37668](https://github.com/vlang/v/pull/37668) | autofree: Free a result that an `or` block also returns | [#37589](https://github.com/vlang/v/issues/37589) |
| [#37677](https://github.com/vlang/v/pull/37677) | autofree: Free an array of clones that have a reference field | [#37594](https://github.com/vlang/v/issues/37594), [#37627](https://github.com/vlang/v/issues/37627), [#37629](https://github.com/vlang/v/issues/37629), [#37640](https://github.com/vlang/v/issues/37640) |
| [#37685](https://github.com/vlang/v/pull/37685) | autofree: Free a returned local that was passed to a mut parameter | [#37593](https://github.com/vlang/v/issues/37593) |
| [#37686](https://github.com/vlang/v/pull/37686) | autofree: Free copied elements, builder strings and mut arrays that a function returns | [#37592](https://github.com/vlang/v/issues/37592), [#37595](https://github.com/vlang/v/issues/37595), [#37596](https://github.com/vlang/v/issues/37596) |
| [#37705](https://github.com/vlang/v/pull/37705) | autofree: Free an error from a call without arguments | [#37610](https://github.com/vlang/v/issues/37610) |
| [#37706](https://github.com/vlang/v/pull/37706) | autofree: Free an array of struct updates | [#37614](https://github.com/vlang/v/issues/37614), [#37649](https://github.com/vlang/v/issues/37649) |
| [#37720](https://github.com/vlang/v/pull/37720) | autofree: Free a returned local that was changed or stored | [#37628](https://github.com/vlang/v/issues/37628), [#37630](https://github.com/vlang/v/issues/37630), [#37634](https://github.com/vlang/v/issues/37634) |
| [#37721](https://github.com/vlang/v/pull/37721) | autofree: Free returned map items and copies of dereferenced values | [#37623](https://github.com/vlang/v/issues/37623), [#37624](https://github.com/vlang/v/issues/37624), [#37635](https://github.com/vlang/v/issues/37635), [#37648](https://github.com/vlang/v/issues/37648) |
| [#37750](https://github.com/vlang/v/pull/37750) | autofree: Free the string of `rune.str()`, and a result next to a `return err` | [#37657](https://github.com/vlang/v/issues/37657), [#37658](https://github.com/vlang/v/issues/37658) |
| [#37866](https://github.com/vlang/v/pull/37866) | autofree: Copy a parameter that an interface method returns | [#37672](https://github.com/vlang/v/issues/37672) |
| [#37925](https://github.com/vlang/v/pull/37925) | autofree: Free the whole copy of an appended `mut` array parameter | [#37670](https://github.com/vlang/v/issues/37670) |
| [#37991](https://github.com/vlang/v/pull/37991) | autofree: Free a string returned from a method of a `match` variant | [#37688](https://github.com/vlang/v/issues/37688) |
| [#38132](https://github.com/vlang/v/pull/38132) | autofree: Copy a parameter in a literal that is cast to an alias | [#37692](https://github.com/vlang/v/issues/37692) |
| [#38177](https://github.com/vlang/v/pull/38177) | autofree: Free a new value if another path returns the parameter | [#37654](https://github.com/vlang/v/issues/37654), [#37697](https://github.com/vlang/v/issues/37697), [#37731](https://github.com/vlang/v/issues/37731) |
| [#38192](https://github.com/vlang/v/pull/38192) | autofree: Free the previous value of a field that is its only owner | [#37679](https://github.com/vlang/v/issues/37679) |
| [#38197](https://github.com/vlang/v/pull/38197) | autofree: Free new field values if a later field leaves the function | [#38193](https://github.com/vlang/v/issues/38193) |
| [#38463](https://github.com/vlang/v/pull/38463) | autofree: Copy a struct that a generic function returns from its argument | [#35976](https://github.com/vlang/v/issues/35976) |
| [#38877](https://github.com/vlang/v/pull/38877) | autofree: Do not copy an argument if a generic function returns a part of it | [#38461](https://github.com/vlang/v/issues/38461) |
| [#38878](https://github.com/vlang/v/pull/38878) | autofree: Copy an element that a generic function removes and returns | [#38460](https://github.com/vlang/v/issues/38460) |
| [#39253](https://github.com/vlang/v/pull/39253) | autofree: Copy a struct with the name `C` (fix #39246) | [#39246](https://github.com/vlang/v/issues/39246) |
| [#39254](https://github.com/vlang/v/pull/39254) | autofree: Fix the C error for `x.field = none` inside `if x.field != none {` (fix #39247) | [#39247](https://github.com/vlang/v/issues/39247) |
| [#39263](https://github.com/vlang/v/pull/39263) | tests: Add v.backend to compiler_pool_modules | none |
| [#39264](https://github.com/vlang/v/pull/39264) | autofree: Free the text of the error in `println(err)` (fix #39251) | [#39251](https://github.com/vlang/v/issues/39251) |
| [#39265](https://github.com/vlang/v/pull/39265) | autofree: Free a returned error that the `or` block also reads (fix #39249) | [#39249](https://github.com/vlang/v/issues/39249) |
| [#39266](https://github.com/vlang/v/pull/39266) | autofree: Free the previous value of an option field that the program reads (fix #39248) | [#39114](https://github.com/vlang/v/issues/39114), [#39248](https://github.com/vlang/v/issues/39248) |
| [#39274](https://github.com/vlang/v/pull/39274) | autofree: Free the array that a recursive function builds (fix #39250) | [#39250](https://github.com/vlang/v/issues/39250) |
| [#39285](https://github.com/vlang/v/pull/39285) | autofree: Copy a returned parameter that has a pointer field (fix #39069) | [#38177](https://github.com/vlang/v/issues/38177), [#39069](https://github.com/vlang/v/issues/39069) |
| [#39286](https://github.com/vlang/v/pull/39286) | autofree: Fix the frees of a `!` that follows `load()!.names().map(..)` (fix #39155) | [#39155](https://github.com/vlang/v/issues/39155) |
| [#39287](https://github.com/vlang/v/pull/39287) | autofree: Copy the base of a struct update that can change later (fix #38946) | [#38946](https://github.com/vlang/v/issues/38946), [#39255](https://github.com/vlang/v/issues/39255) |
| [#39288](https://github.com/vlang/v/pull/39288) | autofree: Copy the value of a guard if its body replaces the local (fix #38945) | [#38945](https://github.com/vlang/v/issues/38945), [#39266](https://github.com/vlang/v/issues/39266) |
| [#39289](https://github.com/vlang/v/pull/39289) | autofree: Use the narrowed type for the default clone of a sum type value (fix #37340) | [#37340](https://github.com/vlang/v/issues/37340) |
| [#39290](https://github.com/vlang/v/pull/39290) | autofree: Free a returned array of values cast to a sum type (fix #39278) | [#39278](https://github.com/vlang/v/issues/39278) |
| [#39305](https://github.com/vlang/v/pull/39305) | autofree: Keep the locals of a branch that prints a sum type (fix #38875) | [#38875](https://github.com/vlang/v/issues/38875) |
| [#39306](https://github.com/vlang/v/pull/39306) | autofree: Copy a string that a function value can lend (fix #36440) | [#36440](https://github.com/vlang/v/issues/36440) |
| [#39307](https://github.com/vlang/v/pull/39307) | autofree: Free the copy that a stored '${s}' makes (fix #36417) | [#36417](https://github.com/vlang/v/issues/36417) |
| [#39308](https://github.com/vlang/v/pull/39308) | autofree: Free the strings that an interpolation pads to a width (fix #36416) | [#36416](https://github.com/vlang/v/issues/36416) |
| [#39326](https://github.com/vlang/v/pull/39326) | autofree: Free the string of `(a + b).len` (fix #37580) | [#37580](https://github.com/vlang/v/issues/37580) |
| [#39327](https://github.com/vlang/v/pull/39327) | autofree: Copy a parameter that becomes the message of an error (fix #34969) | [#34969](https://github.com/vlang/v/issues/34969) |
| [#39328](https://github.com/vlang/v/pull/39328) | autofree: Free a new `?string` that `or { continue }` unwraps (fix #35796) | [#35796](https://github.com/vlang/v/issues/35796) |
| [#39329](https://github.com/vlang/v/pull/39329) | autofree: Free the error of a map key that does not exist (fix #36415) | [#36415](https://github.com/vlang/v/issues/36415) |
| [#39333](https://github.com/vlang/v/pull/39333) | autofree: Free an array literal of new strings that a method reads (fix #37546) | [#37546](https://github.com/vlang/v/issues/37546) |
| [#39334](https://github.com/vlang/v/pull/39334) | autofree: Free the string field that a function returns (fix #39034) | [#39034](https://github.com/vlang/v/issues/39034) |
| [#39335](https://github.com/vlang/v/pull/39335) | autofree: Copy the elements of `a << ...b` | none |
| [#39336](https://github.com/vlang/v/pull/39336) | autofree: Copy the object of an interface value (fix #36157, fix #35005) | [#35005](https://github.com/vlang/v/issues/35005), [#36157](https://github.com/vlang/v/issues/36157), [#39335](https://github.com/vlang/v/issues/39335) |
| [#39337](https://github.com/vlang/v/pull/39337) | autofree: Copy the value of a branch of a match with an interface result | [#39336](https://github.com/vlang/v/issues/39336) |
| [#39340](https://github.com/vlang/v/pull/39340) | autofree: Free the error after `if err is MyError { return err }` (fix #38968) | [#38968](https://github.com/vlang/v/issues/38968) |
| [#39341](https://github.com/vlang/v/pull/39341) | autofree: Free the result of an interface method that another method returns (fix #37572) | [#37572](https://github.com/vlang/v/issues/37572) |
| [#39342](https://github.com/vlang/v/pull/39342) | autofree: Free the result of a function literal that is called through a local (fix #35663) | [#35663](https://github.com/vlang/v/issues/35663) |
| [#39343](https://github.com/vlang/v/pull/39343) | autofree: Do not reject a local in the mapper of a returned `map` | none |
| [#39347](https://github.com/vlang/v/pull/39347) | autofree: Keep the cleanup of each scope in step with the code | none |
| [#39348](https://github.com/vlang/v/pull/39348) | autofree: Free the result of a function that returns its parameter from a `match` (fix #35040) | [#35040](https://github.com/vlang/v/issues/35040) |
| [#39355](https://github.com/vlang/v/pull/39355) | autofree: Free the errors that a function returns from a field (fix #39091) | [#39091](https://github.com/vlang/v/issues/39091), [#39114](https://github.com/vlang/v/issues/39114) |
| [#39397](https://github.com/vlang/v/pull/39397) | autofree: Copy the arrays, maps and structs that a generic function stores | none |
| [#39398](https://github.com/vlang/v/pull/39398) | autofree: Free the new values in an array literal argument with existing values (fix #35772) | [#35772](https://github.com/vlang/v/issues/35772) |
| [#39399](https://github.com/vlang/v/pull/39399) | transform: Do not move a number to the heap because of its name (fix #35970) | [#35970](https://github.com/vlang/v/issues/35970) |
| [#39405](https://github.com/vlang/v/pull/39405) | autofree: Free a temporary that is read through an `or` block (fix #35747) | [#35747](https://github.com/vlang/v/issues/35747) |
| [#39406](https://github.com/vlang/v/pull/39406) | autofree: Free an unwrapped call result that is cast to a sum type (fix #35100) | [#35100](https://github.com/vlang/v/issues/35100) |
| [#39407](https://github.com/vlang/v/pull/39407) | transform: Do not move a value to the heap when the result is new text (fix #34345) | [#34345](https://github.com/vlang/v/issues/34345) |
| [#39408](https://github.com/vlang/v/pull/39408) | autofree: Do not free a local when its address is returned from an `unsafe` block | none |
| [#39413](https://github.com/vlang/v/pull/39413) | autofree: Free an argument that has a reference field (fix #35810) | [#35810](https://github.com/vlang/v/issues/35810) |
| [#39414](https://github.com/vlang/v/pull/39414) | autofree: Free a new argument that has a union and its own free() and clone() (fix #35697) | [#35697](https://github.com/vlang/v/issues/35697) |
| [#39415](https://github.com/vlang/v/pull/39415) | autofree: Free a new argument of an option parameter (fix #34430) | [#34430](https://github.com/vlang/v/issues/34430) |
| [#39418](https://github.com/vlang/v/pull/39418) | autofree: Copy the value of a guard if its body replaces the map or array (fix #39019) | [#39019](https://github.com/vlang/v/issues/39019) |
| [#39419](https://github.com/vlang/v/pull/39419) | autofree: Free the clone of an array or map that no variable holds | none |
| [#39461](https://github.com/vlang/v/pull/39461) | autofree: Copy a struct, array or map variable that insert or prepend puts in an array | none |
| [#39463](https://github.com/vlang/v/pull/39463) | autofree: Copy the value of a branch that reads a local of the branch | [#36024](https://github.com/vlang/v/issues/36024) |
| [#39464](https://github.com/vlang/v/pull/39464) | autofree: Copy the unwrapped result of a guard or a function value that can be its argument | none |
| [#39541](https://github.com/vlang/v/pull/39541) | autofree: Free the array or struct of a match subject such as f()[1] | [#36362](https://github.com/vlang/v/issues/36362) |
| [#39545](https://github.com/vlang/v/pull/39545) | autofree: Do not free a field again after `x.free()` on a reference (fix #39544) | [#38192](https://github.com/vlang/v/issues/38192), [#39544](https://github.com/vlang/v/issues/39544) |
| [#39623](https://github.com/vlang/v/pull/39623) | autofree: Copy an option result that is an argument when a variable keeps the option | none |
| [#39624](https://github.com/vlang/v/pull/39624) | autofree: Copy the other branches of an `if` that can give a constant | none |
| [#39625](https://github.com/vlang/v/pull/39625) | autofree: Keep the source of `unsafe { storage }` as the owner of a struct | none |
| [#39626](https://github.com/vlang/v/pull/39626) | autofree: Copy the fields that a kept `&T{...}` or a returned `T{...}` reads | none |
| [#39627](https://github.com/vlang/v/pull/39627) | autofree: Copy a part of a guard variable into a local, and the value of `option := ?T(x)` | none |
| [#39628](https://github.com/vlang/v/pull/39628) | autofree: Copy the field in `return local.field or { ... }`, and keep `&local` in a returned sum | none |
| [#39629](https://github.com/vlang/v/pull/39629) | autofree: Do not leak a numeric array literal that is compared, as in a == [1, 2] | none |
| [#39630](https://github.com/vlang/v/pull/39630) | autofree: Free the locals at a return in a match branch for several types | none |
| [#39631](https://github.com/vlang/v/pull/39631) | transform: Fix a type check of the same variable in a match branch for several types | none |
| [#39634](https://github.com/vlang/v/pull/39634) | autofree: Move the values when elements or fields are swapped | [#35679](https://github.com/vlang/v/issues/35679) |
| [#39635](https://github.com/vlang/v/pull/39635) | autofree: Copy the elements of an array literal that a call such as map or sorted frees (fix #36873) | [#36336](https://github.com/vlang/v/issues/36336), [#36873](https://github.com/vlang/v/issues/36873) |

## Open issues without a PR

### Found while the branch was rebased

These are the newest ones, so look at them first.

| Issue | Problem |
| --- | --- |
| [#39035](https://github.com/vlang/v/issues/39035) | autofree: an error from a call without arguments is not freed |
| [#39156](https://github.com/vlang/v/issues/39156) | autofree: a smart cast interface value assigned to an option is not copied (double free) |

### Older

The patch or a workaround in vsql handles these if vsql needs it. Some of them can be fixed on V master already.

| Issue | Problem |
| --- | --- |
| [#33839](https://github.com/vlang/v/issues/33839) | -autofree -gc none: a local copy of a map (owned := unsafe { *m }) is never dropped |
| [#33843](https://github.com/vlang/v/issues/33843) | -autofree -gc none: the result of err.msg() in a local is never freed, nor is err |
| [#35609](https://github.com/vlang/v/issues/35609) | autofree: a generic function's $if T is $struct branch is not resolved, so its fresh result is cloned and leaked |
| [#35716](https://github.com/vlang/v/issues/35716) | autofree: a local in a generic function is never freed |
| [#35735](https://github.com/vlang/v/issues/35735) | autofree: a string passed through a function to a C call is never freed by the caller |
| [#35802](https://github.com/vlang/v/issues/35802) | autofree: a call result that is only the receiver of a method reading a pointer field is not freed |
| [#35880](https://github.com/vlang/v/issues/35880) | autofree: an array returned from an if or match branch is freed first, if its elements are a sum type with a pointer variant |
| [#35969](https://github.com/vlang/v/issues/35969) | autofree: the result of `f()!` is never freed when it is appended to an array or is a receiver |
| [#36045](https://github.com/vlang/v/issues/36045) | autofree: the path of os.is_readable, is_writable, rmdir and chdir is never freed |
| [#36072](https://github.com/vlang/v/issues/36072) | autofree: a returned array is not freed if two branches have a local with the same name |
| [#37552](https://github.com/vlang/v/issues/37552) | autofree: the result of a generic function leaks if it is a string, a field of the argument or a copied sum type |
| [#37556](https://github.com/vlang/v/issues/37556) | an alias of a struct does not implement an interface at run time, panic "interface method not implemented" |
| [#37579](https://github.com/vlang/v/issues/37579) | autofree: the array of a call result is not freed if it is indexed and its elements own no storage |
| [#37581](https://github.com/vlang/v/issues/37581) | autofree: map() to a struct with a pointer field clones each new struct and leaks the first one |
| [#37584](https://github.com/vlang/v/issues/37584) | autofree: a returned array of smart-cast elements is not freed if a reference field has a default value |
| [#37586](https://github.com/vlang/v/issues/37586) | autofree: an IError made from an alias of `string` is freed as a string (memory error) |
| [#37638](https://github.com/vlang/v/issues/37638) | autofree: an argument is not freed if the function returns the parameter on one path and a call result on another |
| [#37643](https://github.com/vlang/v/issues/37643) | autofree: a returned string that was compared with `in` is not freed if the call is used directly |
| [#37653](https://github.com/vlang/v/issues/37653) | autofree: a returned string is not freed if it was passed to a function that can return it in an error |
| [#37655](https://github.com/vlang/v/issues/37655) | autofree: a call result in one branch of an `if` expression argument is not freed |
| [#37660](https://github.com/vlang/v/issues/37660) | autofree: the result of a function value is not freed if a function returns it |
| [#37682](https://github.com/vlang/v/issues/37682) | autofree: `a << if c { b } else { [x] }` never frees the array that the `if` gives |
| [#37693](https://github.com/vlang/v/issues/37693) | cgen: an element of an array of an alias type loses its methods when it is converted to an interface |
| [#38185](https://github.com/vlang/v/issues/38185) | autofree: a struct update of a parameter frees its fields twice if a field's sum type has a reference variant |

## Merged PRs in the patch

| PR | What it does | Issue |
| --- | --- | --- |
| [#35326](https://github.com/vlang/v/pull/35326) | cgen: Keep drop records in step after a branch that returns | [#35322](https://github.com/vlang/v/issues/35322) |
| [#35429](https://github.com/vlang/v/pull/35429) | transform: Do not free the source of unsafe { m[key] }.clone() | [#35424](https://github.com/vlang/v/issues/35424), [#35437](https://github.com/vlang/v/issues/35437) |
| [#35434](https://github.com/vlang/v/pull/35434) | transform: Snapshot a smart-cast pointer argument as a pointer to the variant | [#35431](https://github.com/vlang/v/issues/35431) |
| [#35501](https://github.com/vlang/v/pull/35501) | checker: Copy a parameter field in a nested struct literal | [#35494](https://github.com/vlang/v/issues/35494), [#35509](https://github.com/vlang/v/issues/35509) |
| [#35507](https://github.com/vlang/v/pull/35507) | checker, cgen: Free the result of to_upper() in a + or an argument | [#35496](https://github.com/vlang/v/issues/35496), [#35511](https://github.com/vlang/v/issues/35511) |
| [#35512](https://github.com/vlang/v/pull/35512) | transform: Free a temporary operand of ==, <, in, match and an index | [#35495](https://github.com/vlang/v/issues/35495) |
| [#35513](https://github.com/vlang/v/pull/35513) | transform: Free a temporary operand of a struct operator | [#35497](https://github.com/vlang/v/issues/35497), [#35519](https://github.com/vlang/v/issues/35519) |
| [#35514](https://github.com/vlang/v/pull/35514) | checker: Free an argument that is only read by for x in param | [#35510](https://github.com/vlang/v/issues/35510), [#35516](https://github.com/vlang/v/issues/35516) |
| [#35534](https://github.com/vlang/v/pull/35534) | transform: Copy a returned local in each variant of a match arm | [#35515](https://github.com/vlang/v/issues/35515) |
| [#35536](https://github.com/vlang/v/pull/35536) | autofree: Free arguments whose callee copies bytes, takes a reference or hashes | [#35520](https://github.com/vlang/v/issues/35520), [#35521](https://github.com/vlang/v/issues/35521) |
| [#35543](https://github.com/vlang/v/pull/35543) | autofree: Copy the base of a struct update when it has another owner | [#35524](https://github.com/vlang/v/issues/35524), [#35525](https://github.com/vlang/v/issues/35525) |
| [#35546](https://github.com/vlang/v/pull/35546) | autofree: Copy an array element that is read with an or block | [#35533](https://github.com/vlang/v/issues/35533) |
| [#35548](https://github.com/vlang/v/pull/35548) | autofree: Copy the elements of an array parameter that is appended | [#35530](https://github.com/vlang/v/issues/35530) |
| [#35553](https://github.com/vlang/v/pull/35553) | cgen: Free the locals of a branch once when a defer has a nested block | [#35545](https://github.com/vlang/v/issues/35545) |
| [#35556](https://github.com/vlang/v/pull/35556) | autofree: Free a call result passed to a reference parameter | [#35537](https://github.com/vlang/v/issues/35537) |
| [#35557](https://github.com/vlang/v/pull/35557) | autofree: Free the array of a string method after an append | [#35544](https://github.com/vlang/v/issues/35544) |
| [#35558](https://github.com/vlang/v/pull/35558) | autofree: Free a returned local array that has no variable | [#35547](https://github.com/vlang/v/issues/35547) |
| [#35563](https://github.com/vlang/v/pull/35563) | transform: Delete from the array of a mut loop variable, not a copy | [#35559](https://github.com/vlang/v/issues/35559) |
| [#35566](https://github.com/vlang/v/pull/35566) | checker: Free an array literal argument of map and array reads | [#35562](https://github.com/vlang/v/issues/35562) |
| [#35570](https://github.com/vlang/v/pull/35570) | checker: Clone a loop value of a struct with free() as the checker decided | [#35567](https://github.com/vlang/v/issues/35567) |
| [#35576](https://github.com/vlang/v/pull/35576) | checker: Treat a returned or-expression of a new value as a new value | [#35575](https://github.com/vlang/v/issues/35575) |
| [#35580](https://github.com/vlang/v/pull/35580) | checker: Resolve methods of call results when prescanning string returns | [#35579](https://github.com/vlang/v/issues/35579) |
| [#35581](https://github.com/vlang/v/pull/35581) | checker: Check a map key expression of a parameter as a value | [#35578](https://github.com/vlang/v/issues/35578) |
| [#35584](https://github.com/vlang/v/pull/35584) | checker: Treat a copied parameter with its own free and clone as a copy in return summaries | [#35582](https://github.com/vlang/v/issues/35582) |
| [#35587](https://github.com/vlang/v/pull/35587) | checker: Free an argument of a manualfree function that only reads it | [#35586](https://github.com/vlang/v/issues/35586) |
| [#35596](https://github.com/vlang/v/pull/35596) | checker: Accept a custom IError return in a result proof | [#35590](https://github.com/vlang/v/issues/35590) |
| [#35599](https://github.com/vlang/v/pull/35599) | checker: Free a bytestr() map key after map__set | [#35597](https://github.com/vlang/v/issues/35597) |
| [#35603](https://github.com/vlang/v/pull/35603) | checker: Skip the returns after a block that always returns | [#35600](https://github.com/vlang/v/issues/35600) |
| [#35604](https://github.com/vlang/v/pull/35604) | checker: Follow a returned local to its or-expression | [#35601](https://github.com/vlang/v/issues/35601) |
| [#35608](https://github.com/vlang/v/pull/35608) | checker: Accept == none, in and or unwraps as reads of a parameter | [#35607](https://github.com/vlang/v/issues/35607) |
| [#35614](https://github.com/vlang/v/pull/35614) | checker: Treat a returned struct operator result as a new value | [#35613](https://github.com/vlang/v/issues/35613) |
| [#35624](https://github.com/vlang/v/pull/35624) | checker: Free the replaced fields of a struct update base that clones them | [#35619](https://github.com/vlang/v/issues/35619) |
| [#35636](https://github.com/vlang/v/pull/35636) | checker: Free a discarded result with a sum type field | [#35634](https://github.com/vlang/v/issues/35634) |
| [#35651](https://github.com/vlang/v/pull/35651) | checker: Own the result of returning a mut array parameter | [#35644](https://github.com/vlang/v/issues/35644) |
| [#35677](https://github.com/vlang/v/pull/35677) | checker: Count a copied field of a parameter as owned by the result | [#35675](https://github.com/vlang/v/issues/35675) |
| [#35685](https://github.com/vlang/v/pull/35685) | checker: Count a returned smartcast parameter as a copy | [#35683](https://github.com/vlang/v/issues/35683) |
| [#35709](https://github.com/vlang/v/pull/35709) | transform: Free the new right operand of a struct compound assignment | [#35706](https://github.com/vlang/v/issues/35706) |
| [#35725](https://github.com/vlang/v/pull/35725) | ownership: Accept a literal or fallback as a fresh temporary call | [#35724](https://github.com/vlang/v/issues/35724) |
| [#35729](https://github.com/vlang/v/pull/35729) | ownership: Free a handled error from any function whose errors are new | [#35727](https://github.com/vlang/v/issues/35727) |
| [#35731](https://github.com/vlang/v/pull/35731) | ownership: Prescan a returned local copy of a string parameter | [#35730](https://github.com/vlang/v/issues/35730) |
| [#35742](https://github.com/vlang/v/pull/35742) | ownership: Type a positional struct field when copying an index projection | [#35741](https://github.com/vlang/v/issues/35741) |
| [#35745](https://github.com/vlang/v/pull/35745) | ownership: Let a struct field own a string range without a clone | [#35743](https://github.com/vlang/v/issues/35743) |
| [#35776](https://github.com/vlang/v/pull/35776) | ownership: Let a method of an interface borrow a parameter | [#35775](https://github.com/vlang/v/issues/35775) |
| [#35778](https://github.com/vlang/v/pull/35778) | ownership: Let pointer comparisons and byte appends only read a parameter | [#35777](https://github.com/vlang/v/issues/35777) |
| [#35781](https://github.com/vlang/v/pull/35781) | ownership: Let .first() and .last() only read an array parameter | [#35780](https://github.com/vlang/v/issues/35780) |
| [#35787](https://github.com/vlang/v/pull/35787) | ownership: Let an if or match argument read a part of a parameter | [#35786](https://github.com/vlang/v/issues/35786) |
| [#35792](https://github.com/vlang/v/pull/35792) | ownership: Let builtin string readers borrow their string arguments | [#35791](https://github.com/vlang/v/issues/35791) |
| [#35797](https://github.com/vlang/v/pull/35797) | transform, cgen: Free an interpolation part that unwraps an option call | [#35795](https://github.com/vlang/v/issues/35795) |
| [#35799](https://github.com/vlang/v/pull/35799) | ownership: Let a parameter borrow through map or filter of a new array | [#35798](https://github.com/vlang/v/issues/35798) |
| [#35865](https://github.com/vlang/v/pull/35865) | ownership: Own a string that tos makes over a new allocation | [#35864](https://github.com/vlang/v/issues/35864) |
| [#35869](https://github.com/vlang/v/pull/35869) | ownership: Own a returned local that only holds new strings | [#35867](https://github.com/vlang/v/issues/35867) |
| [#35876](https://github.com/vlang/v/pull/35876) | ownership: Free a returned array that string slices were appended to | none |
| [#35887](https://github.com/vlang/v/pull/35887) | transform: Free the key of a map guard with -autofree | [#35882](https://github.com/vlang/v/issues/35882) |
| [#35893](https://github.com/vlang/v/pull/35893) | ownership: Prove that `match`, `is` and struct literals borrow a parameter | [#35890](https://github.com/vlang/v/issues/35890) |
| [#35896](https://github.com/vlang/v/pull/35896) | ownership: Free an array literal argument with a cast element | [#35881](https://github.com/vlang/v/issues/35881) |
| [#35899](https://github.com/vlang/v/pull/35899) | checker, transform: Read `.first()` and `.last()` strings in place | [#35779](https://github.com/vlang/v/issues/35779) |
| [#35904](https://github.com/vlang/v/pull/35904) | transform: Copy an element that a generic function returns as !T | [#35879](https://github.com/vlang/v/issues/35879) |
| [#35924](https://github.com/vlang/v/pull/35924) | checker: Free the fields of a literal argument that has a pointer field | [#35918](https://github.com/vlang/v/issues/35918) |
| [#35933](https://github.com/vlang/v/pull/35933) | checker: Keep the owner of an array literal that a loop empties with pop() | [#35895](https://github.com/vlang/v/issues/35895) |
| [#35958](https://github.com/vlang/v/pull/35958) | checker: Copy a returned part of a parameter that has an owned value | [#35935](https://github.com/vlang/v/issues/35935) |
| [#35981](https://github.com/vlang/v/pull/35981) | transform: Free the value that `_ = f()!` discards under -autofree | [#35964](https://github.com/vlang/v/issues/35964) |
| [#35982](https://github.com/vlang/v/pull/35982) | checker: Free the unused result of a recursive function | [#35965](https://github.com/vlang/v/issues/35965) |
| [#36048](https://github.com/vlang/v/pull/36048) | checker: Copy a field of a guard variable in a struct literal | [#36011](https://github.com/vlang/v/issues/36011) |
| [#36067](https://github.com/vlang/v/pull/36067) | autofree: Free the call result of an `if` guard | [#36052](https://github.com/vlang/v/issues/36052), [#36057](https://github.com/vlang/v/issues/36057) |
| [#36089](https://github.com/vlang/v/pull/36089) | autofree: Copy a field of a local that a returned branch gives | [#36074](https://github.com/vlang/v/issues/36074) |
| [#36097](https://github.com/vlang/v/pull/36097) | transform: Keep a mut argument on the stack if its field is only a slice bound | [#36078](https://github.com/vlang/v/issues/36078) |
| [#36114](https://github.com/vlang/v/pull/36114) | autofree: Free new values in the trailing struct fields of a call | [#36102](https://github.com/vlang/v/issues/36102) |
| [#38979](https://github.com/vlang/v/pull/38979) | autofree: Free the result of a call if only a number field of it is used | [#38965](https://github.com/vlang/v/issues/38965) |
| [#38980](https://github.com/vlang/v/pull/38980) | autofree: Free the new array of map() or filter() in an argument or an append | [#38966](https://github.com/vlang/v/issues/38966) |
| [#38981](https://github.com/vlang/v/pull/38981) | autofree: Free the result of a function that can return an error literal | [#38977](https://github.com/vlang/v/issues/38977) |
| [#39130](https://github.com/vlang/v/pull/39130) | autofree: Copy values with another owner into the array literal of a `for` loop | [#36211](https://github.com/vlang/v/issues/36211) |

The patch has a part of these merged PRs, because they changed in review:

| PR | What it does | Issue |
| --- | --- | --- |
| [#35535](https://github.com/vlang/v/pull/35535) | autofree: Free a returned array that has concatenated strings | [#35517](https://github.com/vlang/v/issues/35517) |
| [#35569](https://github.com/vlang/v/pull/35569) | checker: Free a call result passed to a string parameter that is indexed | [#35568](https://github.com/vlang/v/issues/35568) |
| [#35574](https://github.com/vlang/v/pull/35574) | checker: Copy a local that only some branches of a conditional yield | [#35573](https://github.com/vlang/v/issues/35573) |
| [#35635](https://github.com/vlang/v/pull/35635) | checker: Count a struct comparison as a read of a parameter | [#35632](https://github.com/vlang/v/issues/35632) |
| [#35673](https://github.com/vlang/v/pull/35673) | checker: Count an appended local set from a call as fresh | [#35671](https://github.com/vlang/v/issues/35671) |
| [#35694](https://github.com/vlang/v/pull/35694) | checker: Count a variable in a returned array literal as a copy | [#35693](https://github.com/vlang/v/issues/35693) |
| [#35720](https://github.com/vlang/v/pull/35720) | ownership: Read a parameter that an interpolation formats with its str method | [#35718](https://github.com/vlang/v/issues/35718) |
| [#35770](https://github.com/vlang/v/pull/35770) | ownership: Free a borrowed array literal that the callee clones | [#35769](https://github.com/vlang/v/issues/35769) |
| [#39129](https://github.com/vlang/v/pull/39129) | autofree: Copy the fields that `&T{...item}` takes from a variable | [#39031](https://github.com/vlang/v/issues/39031) |
