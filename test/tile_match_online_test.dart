import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/tile_match/triple_tile_engine.dart';

/// Plays the stored solution order: taps every tile in the order the dealer
/// used. Proves the board can be cleared by someone who knows the order.
bool _solve(TripleTileEngine e) {
  for (final id in List<int>.of(e.solutionOrder)) {
    final t = e.tileById(id)!;
    if (t.covered) return false;
    e.tapTile(id);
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
      expect(a.tiles.length, greaterThan(500));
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
