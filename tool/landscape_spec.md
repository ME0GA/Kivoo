# Pool landscape target (design reference, 2026-12-07)

The reference frames are the composition to hit at 914x411. This file is the
checklist the stills in `tool/landscape_stills/` are judged against; the
layout itself lives in `lib/pool/pool_shell.dart` (`PoolMetrics`,
`PoolScreenShell`) so the numbers below stay design numbers, not device ones.

## Grid (915x412 canvas)
- Insets: 28 top, 24 bottom, 16 side.
- Content band: 811x300 at (88, 88).
- Gap unit: 16.
- Rail: 56 wide, six 44px tiles, home tile highlighted.
- Type: titles 22, labels 13, both scaled off the height by `PoolMetrics`.

## Screens
- **Hub**: five mode cards in one full-width row, nothing to the right of
  SQUAD. Bottom band on one line: missions tile, practice strip, three quick
  actions. Header row (40px) carries player chip with level, mail, Open Table
  timer, Vault Run timer, KIVOO POOL plate, season lane and gear. Top strip:
  back plus the two currency chips only.
- **Cues**: master-detail. Equipped cue card left at 342x132; owned row and
  sort row stacked on the right. Six tabs on one line under the search, which
  shares its row with Collection Power and Auto-Recharge.
- **Friends**: same shell, one content band, search row, three tabs, list,
  two action buttons; nothing pinned to the extreme edges.
- **Settings**: same shell, one content band, section label then rows.
- **Match**: table centred, cue rack column left, power column right, HUD in
  the top strip.

## Motion
- Screen transition: 240ms cross-fade plus 8px rise, rail and top strip fixed.
- Card press: 180ms spring back.
- Rewards sheet: 260ms spring rise, coin fly-to-wallet on claim.
- Hub cards: staggered entry.
- LIVE badge: halo pulse.
- Power meter: fills bottom-up.
- Reduced motion: 120ms opacity-only everywhere.

## Decided by main
- Rail stays at six slots as drawn.
- Screen titles stay in the content header row, not the top strip.
