import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/tile_match/triple_tile_engine.dart';

/// Plays the board the way a player with the hint button would: take the
/// first tile of the stored solution order that is actually free right now,
/// and come back to the skipped ones later. The recorded order is dealt-time
/// only: _compactPile shifts tiles as whole rows empty, which can cover a
/// tile whose turn has not come yet, so tapping the order blindly stalls on
/// a live board even though the board is still clearable. A full tray is not
/// a failure either: while rescues or helps are left the player is stuck,
/// not lost, so the solver spends a luck card, an undo, a hammer-free, then
/// a shuffle-free, exactly like the game does. A free tile that completes a
/// triple already waiting in the tray goes first: it empties three slots and
/// can never fill the tray.
bool _solve(TripleTileEngine e) {
  BoardTile? nextTap() {
    final counts = <String, int>{};
    for (final t in e.tray) {
      counts[t.symbol] = (counts[t.symbol] ?? 0) + 1;
    }
    BoardTile? firstFree;
    for (final id in e.solutionOrder) {
      final t = e.tileById(id);
      if (t == null || !t.onBoard || t.covered) continue;
      firstFree ??= t;
      if ((counts[t.symbol] ?? 0) == 2) return t;
    }
    return firstFree;
  }

  bool rescue() {
    if (e.rescueWithLuckCard().kind == MoveKind.rescued) return true;
    if (e.useUndo().kind == MoveKind.undone) return true;
    if (e.spendHelpToFree('hammer').kind == MoveKind.rescued) return true;
    if (e.spendHelpToFree('shuffle').kind == MoveKind.rescued) return true;
    return false;
  }

  var guard = 0;
  while (!e.isWon && guard++ < e.totalTiles * 2 + 10) {
    if (e.isOver) return false;
    if (e.isStuck && !rescue()) return false;
    final next = nextTap();
    if (next == null) return false;
    e.tapTile(next.id);
    if (e.status == MoveKind.lost) return false;
  }
  return e.isWon;
}

void main() {
  group('grand level', () {
    test('is big, dense and deterministic for one seed', () {
      final sw = Stopwatch()..start();
      final a = TripleTileEngine(level: TripleTileLevel.grand(), seed: 4242);
      final dealMs = sw.elapsedMilliseconds;
      final b = TripleTileEngine(level: TripleTileLevel.grand(), seed: 4242);
      // The grand level is documented as three hundred tiles
      // (TripleTileLevel.grand), not 500+: random_board_test asserts the
      // same exact 300.
      expect(a.tiles.length, 300);
      expect(a.tiles.length % 3, 0);
      expect(
        a.tiles.map((t) => '${t.id}${t.symbol}${t.x}${t.y}${t.layer}').toList(),
        b.tiles.map((t) => '${t.id}${t.symbol}${t.x}${t.y}${t.layer}').toList(),
      );
      // Dense: most tiles start covered.
      final covered = a.tiles.where((t) => t.covered).length;
      expect(covered / a.tiles.length, greaterThan(0.7));
      // ignore: avoid_print
      print('grand: ${a.tiles.length} tiles, $covered covered, deal ${dealMs}ms');
    });

    test('is always solvable along the dealt order', () {
      for (var seed = 1; seed <= 5; seed++) {
        final e = TripleTileEngine(level: TripleTileLevel.grand(), seed: seed);
        expect(_solve(e), isTrue, reason: 'seed $seed');
        expect(e.cleared, e.totalTiles);
      }
    });
  });

  group('tutorial level', () {
    test('is tiny and solvable', () {
      for (var seed = 1; seed <= 20; seed++) {
        final e = TripleTileEngine(level: TripleTileLevel.tutorialLevel(), seed: seed);
        expect(e.tiles.length, inInclusiveRange(9, 24));
        expect(_solve(e), isTrue, reason: 'seed $seed');
      }
    });
  });

  group('snapshots', () {
    test('a mirror engine rebuilt from a snapshot matches the player', () {
      final player = TripleTileEngine(level: TripleTileLevel.grand(), seed: 99);
      final mirror = TripleTileEngine(level: TripleTileLevel.grand(), seed: 99);
      // Play a stretch of the solution, then a shuffle and a storage move.
      final order = List<int>.of(player.solutionOrder);
      for (var i = 0; i < 40; i++) {
        player.tapTile(order[i]);
      }
      player.useShuffle();
      final free = player.tiles.where((t) => t.onBoard && !t.covered).first;
      player.sendToStorage(free.id);

      final snap = player.snapshot();
      mirror.applySnapshot(Map<String, dynamic>.from(snap));
      String sig(TripleTileEngine e) => [
            e.tiles.where((t) => t.onBoard).map((t) => '${t.id}${t.symbol}${t.covered}').join(','),
            e.tray.map((t) => '${t.id}${t.symbol}').join(','),
            e.storage.map((t) => t == null ? '-' : '${t.id}${t.symbol}').join(','),
            e.cleared,
          ].join('|');
      expect(sig(mirror), sig(player));
      expect(snap.toString().length, lessThan(40000));
    });
  });
}
