#!/usr/bin/env python3
"""Kivoo pool, pass 6b-1: cue length and the power rail, both measured.

Run from the repo root:  python3 pool_patch6b1.py [--dry-run]

Two edits, no restructuring:

1. The cue stick goes from 60 table units to 47. The reference's cue is
   188 du against a 463 du table, i.e. 0.406 of the table, and the table
   view box here is 116 units wide, so 0.406 x 116 = 47. (My earlier plan
   said 41, which was an arithmetic slip on the same numbers.)
2. The vertical power rail becomes 23 du wide and 173 du tall, the
   reference's left rail, measured off the match frame. du is screen
   height / 320, so it keeps its proportion on any phone.
"""
import sys
import os

EDITS = [
    ("lib/pool/pool_table_view.dart",
     "    final stickLen = 60 * s;",
     "    // 47 units: the reference's cue is 188 du against a 463 du table,\n"
     "    // 0.406 of it, and this view box is 116 units wide.\n"
     "    final stickLen = 47 * s;",
     "cue: 60 -> 47 table units"),
    ("lib/pool/pool_widgets.dart",
     "  Widget _modernVertical() {\n    return LayoutBuilder(\n      builder: (context, constraints) {\n        final height = constraints.maxHeight;",
     "  Widget _modernVertical() {\n"
     "    // The reference's power rail: 23 du wide, 173 du tall, where du is\n"
     "    // screen height / 320. It never grows past the space it is given.\n"
     "    final railWidth = MediaQuery.sizeOf(context).height / 320 * 23;\n"
     "    final railLength = MediaQuery.sizeOf(context).height / 320 * 173;\n"
     "    return LayoutBuilder(\n      builder: (context, constraints) {\n"
     "        final height = constraints.maxHeight;\n"
     "        final railHeight = constraints.maxHeight.isFinite &&\n"
     "                constraints.maxHeight < railLength\n"
     "            ? constraints.maxHeight\n"
     "            : railLength;",
     "power rail: du width and length, clamped to the space given"),
    ("lib/pool/pool_widgets.dart",
     "          child: Container(\n            width: 16,\n            height: 120,",
     "          child: Container(\n            width: railWidth,\n            height: railHeight,",
     "power rail: 16 x 120 px -> 23 x 173 du"),
]


def main():
    dry = '--dry-run' in sys.argv
    root = '.'
    for a in sys.argv[1:]:
        if not a.startswith('--'):
            root = a
    problems = []
    for rel, old, new, label in EDITS:
        p = os.path.join(root, rel)
        if not os.path.exists(p):
            problems.append('missing ' + p)
            continue
        n = open(p, encoding='utf-8').read().count(old)
        if n != 1:
            problems.append('%s: expected 1 match, found %d for: %s' % (rel, n, label))
    if problems:
        print('NOT APPLIED')
        for p in problems:
            print('  ' + p)
        return 1
    if dry:
        print('dry run: %d edits would apply cleanly' % len(EDITS))
        return 0
    for rel, old, new, label in EDITS:
        p = os.path.join(root, rel)
        src = open(p, encoding='utf-8').read()
        open(p, 'w', encoding='utf-8').write(src.replace(old, new, 1))
        print('  ' + label)
    return 0


if __name__ == '__main__':
    sys.exit(main())
