#!/usr/bin/env python3
"""Kivoo pool, pass 6e: the three defects the build screenshots show.

Run from the repo root:  python3 pool_patch6e.py [--dry-run]

1. Cues rows: the cue art is clipped to its 25 du box, and the name and
   upgrade lines get their own flex columns so a long label ellipsizes
   instead of running into the art.
2. Match: the table painter clips its canvas to its own box, so the cue
   disappears at the rail instead of drawing over the power rail.
3. Hub: the layout reserves 46 du on the right for the app's own back and
   settings buttons, and the right-hand cluster keeps clear of it; the
   player card is clipped to its own box.

No restructure, no logic change.
"""
import sys
import os

EDITS = [('lib/pool/pool_cues_screen.dart', '                    SizedBox(\n                      height: du * 25,\n                      child: PoolMiniCue(\n                        shaftTop: cue.shaftTop,\n                        shaftBottom: cue.shaftBottom,\n                        butt: cue.butt,\n                      ),\n                    ),', '                    // Clipped to its own 25 du box: the cue art is wider\n                    // than the row and used to spill over the stat bars.\n                    ClipRect(\n                      child: SizedBox(\n                        height: du * 25,\n                        width: double.infinity,\n                        child: PoolMiniCue(\n                          shaftTop: cue.shaftTop,\n                          shaftBottom: cue.shaftBottom,\n                          butt: cue.butt,\n                        ),\n                      ),\n                    ),', 'cues row: cue art clipped to its 25 du box'), ('lib/pool/pool_cues_screen.dart', "                        Flexible(\n                          child: Text(\n                            name,\n                            maxLines: 1,\n                            overflow: TextOverflow.ellipsis,\n                            style: TextStyle(\n                              color: ink,\n                              fontWeight: FontWeight.w900,\n                              fontSize: du * 11,\n                            ),\n                          ),\n                        ),\n                        SizedBox(width: du * 6),\n                        Text(\n                          maxed ? maxLabel : '$upgradeLabel · $level',\n                          maxLines: 1,\n                          overflow: TextOverflow.ellipsis,\n                          style: TextStyle(\n                            color: muted,\n                            fontSize: du * 8,\n                            fontWeight: FontWeight.w700,\n                          ),\n                        ),", "                        // Name and upgrade line get their own columns, so\n                        // a long label ellipsizes instead of running into\n                        // the cue art below.\n                        Flexible(\n                          flex: 3,\n                          child: Text(\n                            name,\n                            maxLines: 1,\n                            overflow: TextOverflow.ellipsis,\n                            style: TextStyle(\n                              color: ink,\n                              fontWeight: FontWeight.w900,\n                              fontSize: du * 11,\n                            ),\n                          ),\n                        ),\n                        SizedBox(width: du * 6),\n                        Flexible(\n                          flex: 2,\n                          child: Text(\n                            maxed ? maxLabel : '$upgradeLabel · $level',\n                            maxLines: 1,\n                            overflow: TextOverflow.ellipsis,\n                            style: TextStyle(\n                              color: muted,\n                              fontSize: du * 8,\n                              fontWeight: FontWeight.w700,\n                            ),\n                          ),\n                        ),", 'cues row: name and upgrade line get their own columns'), ('lib/pool/pool_table_view.dart', '  void paint(Canvas canvas, Size size) {\n    final s = _scale(size);', '  void paint(Canvas canvas, Size size) {\n    // Nothing the table paints may leave its own box: the cue\n    // used to run across the power rail and the label beside it.\n    canvas.clipRect(Offset.zero & size);\n    final s = _scale(size);', 'table: the painter clips to its own box, so the cue stops at the rail'), ('lib/pool/pool_hub_layout.dart', '  static const double rightClusterFrom = 440;', "  static const double rightClusterFrom = 440;\n\n  /// Width reserved on the right for the app's back and settings\n  /// buttons, in du, so the currency pills and the pass bar never\n  /// sit under them.\n  static const double appChromeGutter = 46;", 'layout: 46 du reserved on the right for the app chrome'), ('lib/pool/pool_hub_layout.dart', '    double x(double duX) {\n      if (narrow) return duX * (canvasWidth / designWidth) * k;\n      if (designRect.left >= rightClusterFrom) {\n        return (duX + (canvasWidth - designWidth)) * k;\n      }\n      return duX * k;\n    }', "    double x(double duX) {\n      var v = duX;\n      if (narrow) {\n        v = duX * (canvasWidth / designWidth);\n      } else if (designRect.left >= rightClusterFrom) {\n        v = duX + (canvasWidth - designWidth);\n      }\n      // The app's own back and settings buttons sit on the right edge,\n      // so the right-hand cluster keeps clear of them.\n      if (designRect.left >= rightClusterFrom) v -= appChromeGutter;\n      return v * k;\n    }", 'layout: right cluster keeps clear of that gutter'), ('lib/pool/pool_hub_reference.dart', '            at(PoolHubLayout.playerCard, GestureDetector(\n              behavior: HitTestBehavior.opaque,\n              onTap: onProfile,\n              child: _PlayerCard(\n                name: playerName,\n                level: level,\n                xpInto: xpIntoLevel,\n                xpFor: xpForLevel,\n                trophies: trophies,\n                radius: len(10),\n              ),\n            )),', '            at(PoolHubLayout.playerCard, GestureDetector(\n              behavior: HitTestBehavior.opaque,\n              onTap: onProfile,\n              // Clipped to its own box, so the name and the coin value\n              // cannot bleed over the badge beside it.\n              child: ClipRect(\n                child: _PlayerCard(\n                  name: playerName,\n                  level: level,\n                  xpInto: xpIntoLevel,\n                  xpFor: xpForLevel,\n                  trophies: trophies,\n                  radius: len(10),\n                ),\n              ),\n            )),', 'hub: player card clipped to its own box')]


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
