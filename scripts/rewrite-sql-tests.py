#!/usr/bin/env python3
# rewrite-sql-tests.py replaces the expected output of the SQL tests with the
# output in the SQL_TEST_REWRITE directory (see sql_test.v), but only when the
# only lines that are different are EXPLAIN rows (they start with "STEP: " or
# "EXPLAIN: "), or the counters that same() ignores. It prints each test that is different in other lines.
#
#   mkdir /tmp/rw && SQL_TEST_REWRITE=/tmp/rw make sql-test
#   python3 scripts/rewrite-sql-tests.py /tmp/rw

import os, re, sys

def is_explain(line):
    # A test with more than one connection starts each line with "N: ".
    head, _, rest = line.partition(': ')
    if head.isdigit():
        line = rest
    return line.startswith('STEP: ') or line.startswith('EXPLAIN: ')

# same ignores the counters that a better plan changes, such as the number of
# pairs of rows that a join compares.
def same(line):
    return re.sub(r'join_pairs=\d+ ?', '', line)

changes = {}
for name in sorted(os.listdir(sys.argv[1])):
    path, line = name.rsplit('@', 1)
    path = path.replace('_', '/', 1)  # tests_x.sql -> tests/x.sql
    actual = open(os.path.join(sys.argv[1], name)).read().split('\n')
    changes.setdefault(path, []).append((int(line), actual))

skipped = 0
for path, tests in changes.items():
    lines = open(path).read().split('\n')
    for end, actual in sorted(tests, reverse=True):
        if end < len(lines) and lines[end] != '':
            print(f'{path}:{end}: not the end of a test'); skipped += 1; continue
        start = end
        while start > 0 and lines[start - 1] != '':
            start -= 1
        block = lines[start:end]
        expected = [l[3:] for l in block if l.startswith('-- ') and not l.startswith('-- #')]
        if [same(l) for l in expected if not is_explain(l)] != [same(l) for l in actual if not is_explain(l)]:
            print(f'{path}:{end}: other lines are different'); skipped += 1; continue
        kept = [l for l in block if not (l.startswith('-- ') and not l.startswith('-- #'))]
        lines[start:end] = kept + ['-- ' + l for l in actual]
    open(path, 'w').write('\n'.join(lines))

# The line numbers are wrong after a rewrite, so the files can't be used again.
for name in os.listdir(sys.argv[1]):
    os.remove(os.path.join(sys.argv[1], name))
print(f'{sum(len(t) for t in changes.values()) - skipped} rewritten, {skipped} skipped')
