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
        // Clear like a player with the hint button: take the first tile of
        // the known order that is actually free right now. The recorded
        // order is dealt-time only: _compactPile shifts tiles as whole rows
        // empty, which can cover a tile whose turn has not come yet, so
        // walking the order blindly stalls on a live board even though the
        // board is still clearable.
        var guard = 0;
        while (engine.tilesLeft > 0 &&
            guard++ < engine.tiles.length + 10) {
          BoardTile? next;
          for (final id in engine.solutionOrder) {
            final tile = engine.tileById(id);
            if (tile != null && tile.onBoard && !tile.covered) {
              next = tile;
              break;
            }
          }
          if (next == null) {
            fail('seed $seed: no free tile, board deadlocked');
          }
          next.onBoard = false;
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
      // Helps are dealt randomly each round (_dealHelps), so the test pins
      // the charge it exercises instead of assuming the old fixed 3.
      engine.undoCharges = 3;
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
      // Helps are dealt randomly each round (_dealHelps), so the test pins
      // the charge it exercises instead of assuming the old fixed 2.
      engine.hammerCharges = 2;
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
      // Storage only takes tiles already in the tray (sendToStorage).
      engine.tapTile(free.id);
      expect(engine.sendToStorage(free.id).kind, MoveKind.moved);
      expect(engine.storage[0]?.id, free.id);
      // Slot 0 is my own box: a teammate takes the tile out of it
      // (takeFromStorage only takes from a teammate's box, slot > 0).
      expect(engine.teammateTake(0)?.id, free.id);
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

  group('team rules', () {
    /// Taps free tiles with distinct symbols until the tray is full.
    /// Returns false when a seed cannot produce a full tray this way.
    bool forceStuck(TripleTileEngine engine) {
      final used = <String>{};
      while (engine.tray.length < TripleTileEngine.trayLimit) {
        final candidate = engine.tiles.where(
          (t) => t.onBoard && !t.covered && !used.contains(t.symbol),
        );
        if (candidate.isEmpty) return false;
        final tile = candidate.first;
        used.add(tile.symbol);
        final outcome = engine.tapTile(tile.id);
        if (outcome.kind == MoveKind.matched) return false;
      }
      return engine.isStuck;
    }

    TripleTileEngine stuckEngine() {
      for (var seed = 0; seed < 200; seed++) {
        final engine = TripleTileEngine(
          level: TripleTileLevel.forNumber(1),
          seed: seed,
        );
        if (forceStuck(engine)) return engine;
      }
      fail('could not build a stuck board in 200 seeds');
    }

    test('a full tray with rescues left sticks instead of losing', () {
      final engine = stuckEngine();
      expect(engine.status, MoveKind.stuck);
      expect(engine.isStuck, isTrue);
      expect(engine.isOver, isFalse);
      // Nothing else can be played while waiting for help.
      expect(engine.tapTile(engine.solutionOrder.first).kind, MoveKind.stuck);
    });

    test('a luck card frees one tray slot and play continues', () {
      final engine = stuckEngine();
      final rescuesBefore = engine.rescuesLeft;
      final outcome = engine.rescueWithLuckCard();
      expect(outcome.kind, MoveKind.rescued);
      expect(engine.tray.length, TripleTileEngine.trayLimit - 1);
      expect(engine.isStuck, isFalse);
      expect(engine.rescuesLeft, rescuesBefore - 1);
    });

    test('emptying the collection area returns tiles to the board', () {
      final engine = stuckEngine();
      final clearedBefore = engine.cleared;
      final outcome = engine.rescueByEmptyingTray();
      expect(outcome.kind, MoveKind.rescued);
      expect(engine.tray, isEmpty);
      expect(engine.isStuck, isFalse);
      expect(engine.tilesLeft, greaterThan(0));
      expect(engine.cleared, lessThan(clearedBefore));
      // The returned tiles are playable again, so the round can still be won.
      expect(engine.tiles.where((t) => t.onBoard && !t.covered), isNotEmpty);
    });

    test('giving up while stuck loses the round', () {
      final engine = stuckEngine();
      expect(engine.giveUp().kind, MoveKind.lost);
      expect(engine.status, MoveKind.lost);
      expect(engine.isOver, isTrue);
    });

    test('with no rescues left a full tray is a loss', () {
      final engine = stuckEngine();
      // Burn the team's last rescue, then fill the tray again.
      engine.rescuesLeft = 1;
      engine.rescueWithLuckCard();
      expect(engine.rescuesLeft, 0);
      // A full tray is only a loss when the helps are gone too (_fillTray):
      // while any hammer/undo/shuffle charge is held the player is stuck,
      // not lost, because they can still rescue themselves.
      engine.hammerCharges = 0;
      engine.undoCharges = 0;
      engine.shuffleCharges = 0;
      final used = engine.tray.map((t) => t.symbol).toSet();
      final candidate = engine.tiles.where(
        (t) => t.onBoard && !t.covered && !used.contains(t.symbol),
      );
      expect(candidate, isNotEmpty);
      final outcome = engine.tapTile(candidate.first.id);
      expect(outcome.kind, MoveKind.trayFull);
      expect(engine.status, MoveKind.lost);
    });

    test('undo works as a self-rescue on a full tray', () {
      final engine = stuckEngine();
      final outcome = engine.useUndo();
      expect(outcome.kind, MoveKind.undone);
      expect(engine.isStuck, isFalse);
      expect(engine.tray.length, TripleTileEngine.trayLimit - 1);
    });

    test('teammates deposit gift tiles into the public storage', () {
      final engine = TripleTileEngine(
        level: TripleTileLevel.forNumber(1),
        seed: 7,
      );
      // Gifts need the team boxes set up first (setBoxOwners): without it
      // nobody has a box and the deposit has nowhere to go. Slot 0 is my
      // own box, so Mary's gift lands in slot 1.
      engine.setBoxOwners(<String>['أنت', 'ماري', 'ليلى', 'عمر']);
      final progressBefore = engine.progress;
      final gift = engine.teammateDeposit('🧀', 'ماري');
      expect(gift, isNotNull);
      expect(gift!.isGift, isTrue);
      expect(gift.giftedBy, 'ماري');
      expect(engine.storage[1]?.id, gift.id);
      // Gifts never change round progress.
      expect(engine.progress, progressBefore);
      // And they play like normal tiles once taken back.
      expect(engine.takeFromStorage(1).kind, MoveKind.moved);
      expect(engine.tray.single.isGift, isTrue);
    });

    test('teammates can take tiles out of the public storage', () {
      final engine = TripleTileEngine(
        level: TripleTileLevel.forNumber(1),
        seed: 8,
      );
      final free = engine.tiles.firstWhere((t) => !t.covered);
      // Storage only takes tiles already in the tray (sendToStorage).
      engine.tapTile(free.id);
      engine.sendToStorage(free.id);
      final taken = engine.teammateTake(0);
      expect(taken?.id, free.id);
      expect(engine.storage[0], isNull);
    });

    test('mostNeededSymbol prefers pairs waiting in the tray', () {
      var done = false;
      for (var seed = 0; seed < 100 && !done; seed++) {
        final engine = TripleTileEngine(
          level: TripleTileLevel.forNumber(1),
          seed: seed,
        );
        final x = engine.tileById(engine.solutionOrder[0])!.symbol;
        BoardTile? freeOf(String symbol, bool matching) {
          for (final t in engine.tiles) {
            if (t.onBoard &&
                !t.covered &&
                (t.symbol == symbol) == matching) {
              return t;
            }
          }
          return null;
        }

        final a1 = freeOf(x, true);
        if (a1 == null) continue;
        engine.tapTile(a1.id);
        final other = freeOf(x, false);
        if (other == null) continue;
        engine.tapTile(other.id);
        final a2 = freeOf(x, true);
        if (a2 == null) continue;
        engine.tapTile(a2.id);
        expect(engine.mostNeededSymbol(), x);
        done = true;
      }
      expect(done, isTrue, reason: 'no seed produced a tray pair');
    });

    test('finishing an order pays the team as well', () {
      var completed = 0;
      for (var seed = 0; seed < 8; seed++) {
        final engine = TripleTileEngine(
          level: TripleTileLevel.forNumber(1),
          seed: seed,
        );
        var coinsBefore = engine.coins;
        for (final id in List<int>.of(engine.solutionOrder)) {
          engine.tapTile(id);
          if (engine.coins > coinsBefore) {
            completed++;
            expect(engine.teamCoins, engine.coins, reason: 'seed $seed');
            coinsBefore = engine.coins;
          }
        }
      }
      expect(completed, greaterThan(0), reason: 'no order finished in 8 seeds');
    });
  });
}
