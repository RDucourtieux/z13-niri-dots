#!/usr/bin/env python3
"""discover-ids.py STORAGE < `vdirsyncer discover` output -> one collection id per line.

vdirsyncer lists each side as a "<storage>:" header followed by
`  - "id" ("display name")` lines (possibly with an "info:" log prefix)."""
import json
import re
import sys

want = sys.argv[1]
ids, side = [], None
for line in sys.stdin:
    m = re.match(r"^\s*(?:\w+:\s+)?([\w-]+):\s*$", line)
    if m:
        side = m.group(1)
        continue
    m = re.match(r'^\s*(?:\w+:\s+)?-\s+(".*?(?<!\\)")(?:\s+\(".*"\))?\s*$', line)
    if m and side == want:
        ids.append(json.loads(m.group(1)))
print("\n".join(dict.fromkeys(ids)))
