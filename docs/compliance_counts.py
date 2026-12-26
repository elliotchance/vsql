"""Counts the features in the tables of the docs/sql-compliance-9075-*.rst pages.

The counts are not written in the docs, because each pull request that adds a
feature would change the same lines. docs/conf.py uses this file for the
:features: role. CI uses it for the "Stats for nerds" status:

    python3 docs/compliance_counts.py
"""

import pathlib
import re

DOCS = pathlib.Path(__file__).resolve().parent
PARTS = ('2', '3', '11')
KINDS = ('mandatory', 'optional')
ROW = re.compile(r'^\s*\* - (✅|⭕|❌) ', re.M)


def page(part):
    return DOCS / f'sql-compliance-9075-{part}.rst'


def count(part, kind):
    """Returns the number of features that are fully supported (✅), and the
    number of features. Each subfeature is also a feature. They are 0 and 0 if
    the page does not have a section for this kind."""
    text = page(part).read_text(encoding='utf-8')
    section = re.search(rf'^{kind.title()} Features\n-+\n(.*?)(?=^[^\n]+\n---+\n|\Z)',
                        text, re.M | re.S)
    rows = ROW.findall(section.group(1)) if section else []
    return rows.count('✅'), len(rows)


if __name__ == '__main__':
    totals = []
    for kind in KINDS:
        counts = [count(part, kind) for part in PARTS]
        supported, total = (sum(c) for c in zip(*counts))
        totals.append(f'{supported}/{total} {kind}')
    print(' '.join(totals))
