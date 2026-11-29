import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/tile_match/triple_tile_engine.dart';

void main() {
  group('dealing', () {
    test('every symbol is dealt in multiples of three', () {
      for (var seed = 0; seed < 20; seed++) {
        final engine = TripleTileEngine(
          level: TripleTileLevel.forNumber(1 + seed % 4),
          seed: seed,
        );
        final counts = <String, int>{};
        for (final tile in engine.tiles) {
          counts[tile.symbol] = (counts[tile.symbol] ?? 0) + 1;
        }
        expect(engine.tiles.length % 3, 0, reason: 'seed $seed');
        counts.forEach((symbol, count) {
          expect(count % 3, 0, reason: '$symbol has $count copies (seed $seed)');
        });
      }
    });

    test('the dealt board can always be cleared', () {
      for (var seed = 0; seed < 30; seed++) {
        final engine = TripleTileEngine(
          level: TripleTileLevel.forNumber(1 + seed % 6),
          seed: seed,
        );
        expect(
          engine.solutionOrder.length,
          engine.tiles.length,
          reason: 'every tile must appear in the solution (seed $seed)',
        );
        for (final id in engine.solutionOrder) {
          final tile = engine.tileById(id);
          expect(tile, isNotNull);
          expect(
            tile!.covered,
            isFalse,
            reason: 'tile $id is still covered when its turn comes (seed $seed)',
          );
          tile.onBoard = false;
          engine.updateCovered();
        }
        expect(engine.tilesLeft, 0, reason: 'seed $seed');
      }
    });
  });

  group('play', () {
    test('following the solution through the tray wins the round', () {
      final engine = TripleTileEngine(
        level: TripleTileLevel.forNumber(2),
        seed: 11,
      );
      for (final id in List<int>.of(engine.solutionOrder)) {
        final outcome = engine.tapTile(id);
        expect(outcome.kind, isNot(MoveKind.blocked));
        expect(engine.tray.length, lessThan(TripleTileEngine.trayLimit));
      }
      expect(engine.status, MoveKind.won);
      expect(engine.tray, isEmpty);
      expect(engine.score, greaterThan(0));
    });

    test('a covered tile cannot be tapped', () {
      final engine = TripleTileEngine(
        level: TripleTileLevel.forNumber(3),
        seed: 4,
      );
      final covered = engine.tiles.where((t) => t.covered).toList();
      expect(covered, isNotEmpty);
      final outcome = engine.tapTile(covered.first.id);
      expect(outcome.kind, MoveKind.blocked);
      expect(engine.tray, isEmpty);
    });

    test('three identical tiles clear out of the tray', () {
      final engine = TripleTileEngine(
        level: TripleTileLevel.forNumber(1),
        seed: 21,
      );
      // The solution hands out symbols in triples, so the first three taps of
      // one symbol must clear themselves.
      final first = engine.tileById(engine.solutionOrder.first)!;
      final sameSymbol = engine.solutionOrder
          .map((id) => engine.tileById(id)!)
          .where((t) => t.symbol == first.symbol)
          .take(3)
          .toList();
      expect(sameSymbol.length, 3);
      for (final tile in sameSymbol) {
        engine.tapTile(tile.id);
      }
      expect(engine.tray, isEmpty);
      expect(engine.matches, greaterThanOrEqualTo(1));
    });

    test('undo sends the last tray tile back to the board', () {
      final engine = TripleTileEngine(
        level: TripleTileLevel.forNumber(1),
        seed: 9,
      );
      final id = engine.solutionOrder.first;
      engine.tapTile(id);
      expect(engine.tray.length, 1);
      final outcome = engine.useUndo();
      expect(outcome.kind, MoveKind.undone);
      expect(engine.tray, isEmpty);
      expect(engine.tileById(id)!.onBoard, isTrue);
      expect(engine.undoCharges, 2);
    });

    test('hammer removes one tile and spends a charge', () {
      final engine = TripleTileEngine(
        level: TripleTileLevel.forNumber(1),
        seed: 3,
      );
      final free = engine.tiles.firstWhere((t) => !t.covered);
      final outcome = engine.useHammer(free.id);
      expect(outcome.kind, MoveKind.moved);
      expect(engine.tileById(free.id)!.onBoard, isFalse);
      expect(engine.hammerCharges, 1);
    });

    test('storage holds a tile and gives it back', () {
      final engine = TripleTileEngine(
        level: TripleTileLevel.forNumber(1),
        seed: 5,
      );
      final free = engine.tiles.firstWhere((t) => !t.covered);
      expect(engine.sendToStorage(free.id).kind, MoveKind.moved);
      expect(engine.storage[0]?.id, free.id);
      expect(engine.takeFromStorage(0).kind, MoveKind.moved);
      expect(engine.tray.single.id, free.id);
      expect(engine.storage[0], isNull);
    });

    test('shuffle keeps the symbol counts and stays solvable', () {
      final engine = TripleTileEngine(
        level: TripleTileLevel.forNumber(2),
        seed: 15,
      );
      for (var i = 0; i < 6; i++) {
        engine.tapTile(engine.solutionOrder[i]);
      }
      Map<String, int> countsBefore() {
        final counts = <String, int>{};
        for (final tile in engine.tiles.where((t) => t.onBoard)) {
          counts[tile.symbol] = (counts[tile.symbol] ?? 0) + 1;
        }
        return counts;
      }

      final before = countsBefore();
      final outcome = engine.useShuffle();
      expect(outcome.kind, MoveKind.shuffled);
      expect(countsBefore(), before);
      expect(engine.solutionOrder.length, engine.tilesLeft);

      for (final id in engine.solutionOrder) {
        final tile = engine.tileById(id)!;
        expect(tile.covered, isFalse, reason: 'shuffled board must stay solvable');
        tile.onBoard = false;
        engine.updateCovered();
      }
      expect(engine.tilesLeft, 0);
    });
  });
}
