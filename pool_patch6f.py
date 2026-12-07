#!/usr/bin/env python3
"""Kivoo pool, pass 6f: the four leftovers from the second screenshot pass.

Run from the repo root:  python3 pool_patch6f.py [--dry-run]

1. PoolMiniCue gains a flat mode and the cues row uses it, so the row
   shows a cue lying along its axis instead of a rotated sliver.
2. Top bar: the player card goes to 92 du and the three badges after it
   shift right to pay for it, so nothing sits on the card's text.
3. Break Now and Limited Hoard become 48 du tall, so the timer line is
   inside the card instead of half outside it.
4. The three box tiles stop being blank: they read the hub's own slots
   and show a countdown while unlocking, "Open" when ready, "Empty" when
   the slot has nothing in it.

No restructure and no invented state.
"""
import sys
import os

EDITS = [('lib/pool/pool_widgets.dart', '    this.height = 9,\n  });', '    this.height = 9,\n    this.flat = false,\n  });', 'PoolMiniCue: flat flag in the constructor'), ('lib/pool/pool_widgets.dart', '  final Color butt;\n  final double height;', '  final Color butt;\n  final double height;\n\n  /// Draw the cue lying flat along the row (tip left, butt\n  /// right) instead of as the tilted thumbnail the cue cards\n  /// use. The cues list shows a cue on its side.\n  final bool flat;', 'PoolMiniCue: flat field'), ('lib/pool/pool_widgets.dart', '  @override\n  Widget build(BuildContext context) {\n    return Transform.rotate(\n      angle: -0.5,\n      child: Container(\n        height: height,\n        decoration: BoxDecoration(\n          borderRadius: BorderRadius.circular(5),\n          gradient: LinearGradient(\n            colors: [Colors.white, shaftTop, shaftBottom, butt],\n            stops: const [0.0, 0.08, 0.72, 0.73],\n          ),\n          boxShadow: [\n            BoxShadow(\n              color: Colors.black.withValues(alpha: 0.35),\n              blurRadius: 4,\n              offset: const Offset(0, 2),\n            ),\n          ],\n        ),\n      ),\n    );\n  }', '  @override\n  Widget build(BuildContext context) {\n    final bar = Container(\n      height: height,\n      decoration: BoxDecoration(\n        borderRadius: BorderRadius.circular(height / 2),\n        gradient: LinearGradient(\n          colors: [Colors.white, shaftTop, shaftBottom, butt],\n          stops: const [0.0, 0.08, 0.72, 0.73],\n        ),\n        boxShadow: [\n          BoxShadow(\n            color: Colors.black.withValues(alpha: 0.35),\n            blurRadius: 4,\n            offset: const Offset(0, 2),\n          ),\n        ],\n      ),\n    );\n    // Flat: tip at the left, butt at the right, lying along the row.\n    if (flat) return bar;\n    return Transform.rotate(angle: -0.5, child: bar);\n  }', 'PoolMiniCue: draws flat along the row when asked'), ('lib/pool/pool_cues_screen.dart', '                        child: PoolMiniCue(\n                          shaftTop: cue.shaftTop,\n                          shaftBottom: cue.shaftBottom,\n                          butt: cue.butt,\n                        ),', '                        child: PoolMiniCue(\n                          shaftTop: cue.shaftTop,\n                          shaftBottom: cue.shaftBottom,\n                          butt: cue.butt,\n                          flat: true,\n                          height: du * 9,\n                        ),', 'cues row: asks for the flat cue, 9 du tall'), ('lib/pool/pool_hub_layout.dart', '  /// Player card: avatar in a frame, name, XP bar, trophies.\n  static const Rect playerCard = Rect.fromLTRB(106, 2, 179, 32); // [M]\n\n  /// Cues, with the owned-count badge.\n  static const Rect cues = Rect.fromLTRB(187, 2, 261, 32); // [M]\n\n  /// Free Rewards, with the red claim badge.\n  static const Rect freeRewards = Rect.fromLTRB(267, 2, 333, 32); // [M]\n\n  /// Leaderboards, with the season timer.\n  static const Rect leaderboards = Rect.fromLTRB(341, 2, 422, 32); // [M]', '  /// Player card: avatar in a frame, name, XP bar, trophies. 92 du wide\n  /// so the name and the coin line have room; the three badges after it\n  /// shift right to pay for that, and the shop keeps its measured x.\n  static const Rect playerCard = Rect.fromLTRB(106, 2, 198, 32);\n\n  /// Cues, with the owned-count badge.\n  static const Rect cues = Rect.fromLTRB(205, 2, 279, 32);\n\n  /// Free Rewards, with the red claim badge.\n  static const Rect freeRewards = Rect.fromLTRB(285, 2, 351, 32);\n\n  /// Leaderboards, with the season timer.\n  static const Rect leaderboards = Rect.fromLTRB(359, 2, 440, 32);', 'top bar: player card 92 du, badges shifted right'), ('lib/pool/pool_hub_layout.dart', '  /// "Break Now!" tile with its countdown.\n  static const Rect breakNow = Rect.fromLTRB(33, 46, 98, 87); // [M]\n\n  /// "Limited Hoard" tile with its countdown.\n  static const Rect limitedHoard = Rect.fromLTRB(99, 46, 159, 87); // [M]', '  /// "Break Now!" tile with its countdown: 48 du tall so the title and\n  /// the timer line both fit inside the card.\n  static const Rect breakNow = Rect.fromLTRB(33, 46, 98, 94);\n\n  /// "Limited Hoard" tile with its countdown.\n  static const Rect limitedHoard = Rect.fromLTRB(99, 46, 159, 94);', 'left tiles: 48 du tall so the timer fits'), ('lib/pool/pool_hub_screen.dart', "    final boxTimers = <String>[];\n    final boxPrices = <int>[];\n    for (var i = 0; i < PoolBoxesService.slotCount; i++) {\n      boxTimers.add('');\n      boxPrices.add(0);\n    }", '    // Box tiles show the hub\'s own slots: a countdown while a box is\n    // still unlocking, "Open" once it is ready, "Empty" when the slot has\n    // nothing in it. Same state openSlot() reads, nothing invented.\n    final boxTimers = <String>[];\n    final boxPrices = <int>[];\n    for (var i = 0; i < PoolBoxesService.slotCount; i++) {\n      final slot = _slots.length > i ? _slots[i] : const PoolBoxSlot();\n      boxPrices.add(0);\n      if (slot.isEmpty) {\n        boxTimers.add(_tr(\'فاضي\', \'فارغ\', \'Empty\'));\n      } else if (slot.isReady) {\n        boxTimers.add(_tr(\'افتح\', \'افتح\', \'Open\'));\n      } else {\n        final r = slot.remaining;\n        final h = r.inHours;\n        final m = r.inMinutes % 60;\n        boxTimers.add(h > 0 ? \'${h}h ${m}m\' : \'${m}m\');\n      }\n    }', 'boxes: wired to the hub slots (countdown, Open, Empty)')]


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
