#!/usr/bin/env python3
"""Kivoo pool, pass 6b-2: the rest of the match chrome, a sizing pass.

Run from the repo root:  python3 pool_patch6b2.py [--dry-run]

The match screen keeps its Column. Nothing moves into a stack; the
pieces the sheet measures are sized to it where they already sit:

  - player panel: one 307 x 34 du box, centred, both seats inside it,
    with the avatar and the card padding in du so nothing overflows it;
  - hamburger: 22 x 28 du;
  - message banner: 251 x 23 du with 16 du text, right of centre.

du is screen height / 320, the reference's own unit.
"""
import sys
import os

EDITS = [('lib/pool/pool_local_game_screen.dart', '  }) {\n    Widget seatCard(int seat) {', "  }) {\n    // du is the reference's own unit: one du is 1/320 of the screen\n    // height, so the panel below keeps its proportion on any phone.\n    final du = MediaQuery.sizeOf(context).height / 320;\n    Widget seatCard(int seat) {", 'players row: du defined once for the panel and its contents'), ('lib/pool/pool_local_game_screen.dart', '          padding: EdgeInsets.symmetric(\n            horizontal: KivooSpacing.sm,\n            vertical: compact ? 6 : KivooSpacing.sm,\n          ),', '          padding: EdgeInsets.symmetric(\n            horizontal: KivooSpacing.sm,\n            vertical: compact ? du * 2 : KivooSpacing.sm,\n          ),', 'seat card: vertical padding in du so it fits a 34 du panel'), ('lib/pool/pool_local_game_screen.dart', '              PoolAvatarCircle(name: name, seat: seat),', '              PoolAvatarCircle(name: name, seat: seat, size: du * 24),', 'seat card: avatar 24 du, so the 40 px one does not overflow the panel'), ('lib/pool/pool_local_game_screen.dart', '    return Padding(\n      padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),\n      child: Row(\n        children: [\n          seatCard(0),\n          const SizedBox(width: KivooSpacing.sm),\n          seatCard(1),\n        ],\n      ),\n    );\n  }', "    // The reference's player panel: one 307 x 34 du box, centred, with\n    // both seats inside it.\n    return Center(\n      child: SizedBox(\n        width: du * 307,\n        height: du * 34,\n        child: Row(\n          children: [\n            seatCard(0),\n            SizedBox(width: KivooSpacing.sm),\n            seatCard(1),\n          ],\n        ),\n      ),\n    );\n  }", 'player panel: 307 x 34 du, centred'), ('lib/pool/pool_local_game_screen.dart', '            minimumSize: const Size(36, 36),\n            tapTargetSize: MaterialTapTargetSize.shrinkWrap,\n            iconSize: 20,', '            minimumSize: Size(MediaQuery.sizeOf(context).height / 320 * 22, MediaQuery.sizeOf(context).height / 320 * 28),\n            tapTargetSize: MaterialTapTargetSize.shrinkWrap,\n            iconSize: 16,', 'hamburger: 22 x 28 du'), ('lib/pool/pool_local_game_screen.dart', '                    child: Text(\n                      _statusText(),\n                      textAlign: TextAlign.center,\n                      style: TextStyle(\n                        color: mutedColor,\n                        fontWeight: FontWeight.w700,\n                        fontSize: isLandscape ? 12 : null,\n                      ),\n                    ),', "                    // The reference's message banner: 251 x 23 du with\n                    // 16 du text, set right of centre, not centred.\n                    child: Align(\n                      alignment: isLandscape\n                          ? const Alignment(0.35, 0)\n                          : Alignment.center,\n                      child: SizedBox(\n                        width: isLandscape ? MediaQuery.sizeOf(context).height / 320 * 251 : null,\n                        height: isLandscape ? MediaQuery.sizeOf(context).height / 320 * 23 : null,\n                        child: Center(\n                          child: Text(\n                            _statusText(),\n                            maxLines: 1,\n                            overflow: TextOverflow.ellipsis,\n                            textAlign: TextAlign.center,\n                            style: TextStyle(\n                              color: mutedColor,\n                              fontWeight: FontWeight.w700,\n                              fontSize: isLandscape ? MediaQuery.sizeOf(context).height / 320 * 16 : null,\n                            ),\n                          ),\n                        ),\n                      ),\n                    ),", 'message banner: 251 x 23 du, 16 du text, right of centre')]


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
