import 'package:flutter_test/flutter_test.dart';

import '../lib/tile_match/triple_tile_engine.dart';

/// Walks the engine's known removal order and proves the board really clears:
/// the order covers every tile, and the tray never fills past its limit.
void _checkClearable(TripleTileEngine engine, String label) {
  expect(engine.cleanBoard, isTrue, reason: '$label: generator fell back');
  expect(
    engine.solutionOrder.length,
    engine.totalTiles,
    reason: '$label: removal order does not cover every tile',
  );
  final Map<String, int> pending = <String, int>{};
  var peak = 0;
  var triples = 0;
  for (final int id in engine.solutionOrder) {
    final BoardTile? tile = engine.tileById(id);
    expect(tile, isNotNull, reason: '$label: order names a missing tile $id');
    final String symbol = tile!.symbol;
    expect(symbol.isNotEmpty, isTrue, reason: '$label: tile $id has no symbol');
    final int next = (pending[symbol] ?? 0) + 1;
    if (next == 3) {
      pending[symbol] = 0;
      triples++;
    } else {
      pending[symbol] = next;
    }
    var open = 0;
    pending.forEach((String _, int v) => open += v);
    if (open > peak) peak = open;
    expect(
      open,
      lessThanOrEqualTo(TripleTileEngine.trayLimit),
      reason: '$label: tray would overflow at tile $id',
    );
  }
  expect(triples, engine.totalTiles ~/ 3, reason: '$label: triples do not add up');
  expect(peak, lessThanOrEqualTo(TripleTileEngine.trayLimit), reason: '$label: tray peak');
}

String _shape(TripleTileEngine engine) {
  final List<String> parts = engine.tiles
      .map((BoardTile t) =>
          '${t.layer}:${t.x.toStringAsFixed(2)}:${t.y.toStringAsFixed(2)}')
      .toList()
    ..sort();
  return parts.join('|');
}

void main() {
  test('grand level clears on 60 seeds', () {
    for (int seed = 1; seed <= 60; seed++) {
      final TripleTileEngine engine =
          TripleTileEngine(level: TripleTileLevel.grand(), seed: seed);
      expect(engine.totalTiles, 300, reason: 'seed $seed: tile count');
      _checkClearable(engine, 'grand seed $seed');
    }
  });

  test('early levels clear on 20 seeds each', () {
    for (int level = 1; level <= 12; level++) {
      for (int seed = 1; seed <= 20; seed++) {
        final TripleTileEngine engine = TripleTileEngine(
          level: TripleTileLevel.forNumber(level),
          seed: seed * 7 + level,
        );
        _checkClearable(engine, 'level $level seed $seed');
      }
    }
  });

  test('the pile changes from seed to seed', () {
    final Set<String> shapes = <String>{};
    for (int seed = 1; seed <= 12; seed++) {
      final TripleTileEngine engine =
          TripleTileEngine(level: TripleTileLevel.grand(), seed: seed);
      shapes.add(_shape(engine));
    }
    expect(shapes.length, 12, reason: 'boards repeat between seeds');
  });

  test('the interlock still holds: buried tiles exist on every seed', () {
    for (int seed = 1; seed <= 20; seed++) {
      final TripleTileEngine engine =
          TripleTileEngine(level: TripleTileLevel.grand(), seed: seed);
      final int buried = engine.tiles.where((BoardTile t) => t.covered).length;
      expect(buried, greaterThan(50), reason: 'seed $seed: only $buried buried');
    }
  });

  test('no orphan tiles: every board is one connected pile', () {
    for (int seed = 1; seed <= 40; seed++) {
      final TripleTileEngine engine =
          TripleTileEngine(level: TripleTileLevel.grand(), seed: seed);
      final List<BoardTile> all = engine.tiles.toList();
      final List<bool> seen = List<bool>.filled(all.length, false);
      int reached = 0;
      final List<int> stack = <int>[0];
      seen[0] = true;
      while (stack.isNotEmpty) {
        final int at = stack.removeLast();
        reached++;
        for (int j = 0; j < all.length; j++) {
          if (seen[j]) continue;
          final double dx = (all[j].x - all[at].x).abs();
          final double dy = (all[j].y - all[at].y).abs();
          if (dx <= 1.35 && dy <= 1.35) {
            seen[j] = true;
            stack.add(j);
          }
        }
      }
      expect(reached, all.length, reason: 'seed $seed: ${all.length - reached} orphan tiles');
    }
  });

  test('no interior gaps: nothing see-through inside the pile', () {
    // A gap is a hole a player can see through: an empty cell whose four
    // orthogonal neighbours are all filled. Notches on the outer edge are the
    // ragged outline and do not count.
    for (int seed = 1; seed <= 40; seed++) {
      final TripleTileEngine engine =
          TripleTileEngine(level: TripleTileLevel.grand(), seed: seed);
      void check(String label) {
        final Set<String> filled = <String>{};
        for (final BoardTile t in engine.tiles) {
          if (!t.onBoard) continue;
          filled.add('${t.x.round()}:${t.y.round()}');
        }
        final List<String> holes = <String>[];
        for (int x = 0; x <= 12; x++) {
          for (int y = 0; y <= 12; y++) {
            if (filled.contains('$x:$y')) continue;
            if (filled.contains('${x - 1}:$y') &&
                filled.contains('${x + 1}:$y') &&
                filled.contains('$x:${y - 1}') &&
                filled.contains('$x:${y + 1}')) {
              holes.add('$x:$y');
            }
          }
        }
        expect(holes, isEmpty, reason: 'seed $seed $label: see-through cells $holes');
      }

      // Only the board as dealt: once play starts, taking tiles is what makes
      // gaps, and that is the game, not a bug.
      check('start');
    }
  });
}
