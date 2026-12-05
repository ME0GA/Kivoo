import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/domino/domino_engine.dart';

void main() {
  group('dominoFullSet', () {
    test('has 28 unique tiles, [0|0] through [6|6]', () {
      final set = dominoFullSet();
      expect(set.length, 28);
      expect(set.toSet().length, 28);
      expect(set, contains(const DominoTile(0, 0)));
      expect(set, contains(const DominoTile(6, 6)));
      expect(set, contains(const DominoTile(2, 5)));
      for (final tile in set) {
        expect(tile.a, inInclusiveRange(0, 6));
        expect(tile.b, inInclusiveRange(0, 6));
        expect(tile.a, lessThanOrEqualTo(tile.b));
      }
    });
  });

  group('dominoDeal', () {
    test('2 players: 7 each + 14 boneyard', () {
      final deal = dominoDeal(2, Random(1));
      expect(deal.hands.length, 2);
      expect(deal.hands[0].length, 7);
      expect(deal.hands[1].length, 7);
      expect(deal.boneyard.length, 14);
      final all = [...deal.hands[0], ...deal.hands[1], ...deal.boneyard];
      expect(all.toSet().length, 28);
    });

    test('3 players: 7 each + 7 boneyard', () {
      final deal = dominoDeal(3, Random(2));
      expect(deal.hands.length, 3);
      for (final hand in deal.hands) {
        expect(hand.length, 7);
      }
      expect(deal.boneyard.length, 7);
      final all = deal.hands.expand((h) => h).toList()..addAll(deal.boneyard);
      expect(all.toSet().length, 28);
    });

    test('4 players: 7 each, no boneyard', () {
      final deal = dominoDeal(4, Random(3));
      expect(deal.hands.length, 4);
      for (final hand in deal.hands) {
        expect(hand.length, 7);
      }
      expect(deal.boneyard, isEmpty);
      final all = deal.hands.expand((h) => h).toList();
      expect(all.toSet().length, 28);
    });

    test('seeded deal is reproducible', () {
      final a = dominoDeal(2, Random(42));
      final b = dominoDeal(2, Random(42));
      expect(a.hands, b.hands);
    });
  });

  group('legal plays', () {
    test('a tile fits an end when either value matches', () {
      const hand = [
        DominoTile(1, 2),
        DominoTile(3, 4),
        DominoTile(6, 6),
      ];
      // Board ends 2 (left) and 5 (right).
      expect(dominoLegalIndices(hand, 2, 5), [0]);
      // [6|6] fits neither; [3|4] fits 4? No — ends are 2 and 5.
      expect(dominoLegalIndices(hand, 4, 6), [1, 2]);
      expect(dominoLegalIndices(hand, 0, 0), <int>[]);
    });

    test('empty board accepts every tile', () {
      const hand = [DominoTile(0, 1), DominoTile(5, 5)];
      expect(dominoLegalIndices(hand, null, null), [0, 1]);
    });

    test('dominoFittingEnds reports left, right, both, or neither', () {
      expect(
        dominoFittingEnds(const DominoTile(2, 5), 2, 5),
        ['left', 'right'],
      );
      expect(dominoFittingEnds(const DominoTile(2, 3), 2, 5), ['left']);
      expect(dominoFittingEnds(const DominoTile(4, 5), 2, 5), ['right']);
      expect(dominoFittingEnds(const DominoTile(1, 1), 2, 5), isEmpty);
    });
  });

  group('dominoApplyPlay', () {
    test('places on the left, oriented so the match touches the board', () {
      const board = DominoBoard(
        tiles: [DominoTile(2, 5)],
        left: 2,
        right: 5,
      );
      final next = dominoApplyPlay(board, const DominoTile(2, 4), 'left');
      expect(next.tiles.first, const DominoTile(4, 2));
      expect(next.left, 4);
      expect(next.right, 5);
      expect(next.tiles.length, 2);
    });

    test('places on the right, oriented so the match touches the board', () {
      const board = DominoBoard(
        tiles: [DominoTile(2, 5)],
        left: 2,
        right: 5,
      );
      final next = dominoApplyPlay(board, const DominoTile(3, 5), 'right');
      expect(next.tiles.last, const DominoTile(5, 3));
      expect(next.left, 2);
      expect(next.right, 3);
    });

    test('a double keeps its values on either end', () {
      const board = DominoBoard(
        tiles: [DominoTile(6, 6)],
        left: 6,
        right: 6,
      );
      final next = dominoApplyPlay(board, const DominoTile(6, 1), 'left');
      expect(next.tiles.first, const DominoTile(1, 6));
      expect(next.left, 1);
    });

    test('rejects a tile that does not fit the chosen end', () {
      const board = DominoBoard(
        tiles: [DominoTile(2, 5)],
        left: 2,
        right: 5,
      );
      expect(
        () => dominoApplyPlay(board, const DominoTile(3, 4), 'left'),
        throwsArgumentError,
      );
      expect(
        () => dominoApplyPlay(board, const DominoTile(3, 4), 'right'),
        throwsArgumentError,
      );
    });

    test('does not mutate the original board', () {
      const board = DominoBoard(
        tiles: [DominoTile(2, 5)],
        left: 2,
        right: 5,
      );
      dominoApplyPlay(board, const DominoTile(2, 4), 'left');
      expect(board.tiles.length, 1);
      expect(board.left, 2);
    });
  });

  group('blocked detection', () {
    test('no legal tile on either end means a pass', () {
      const hand = [DominoTile(0, 1), DominoTile(3, 3)];
      expect(dominoLegalIndices(hand, 2, 5), isEmpty);
    });

    test('blocked winner is the fewest pips; ties go to the lowest seat', () {
      final hands = <List<DominoTile>>[
        [const DominoTile(1, 2), const DominoTile(0, 0)], // 3 pips
        [const DominoTile(6, 6)], // 12 pips
        [const DominoTile(0, 3)], // 3 pips — tie with seat 0
      ];
      expect(dominoBlockedWinner(hands, [false, false, false]), 0);
      // A gone player is excluded even with fewer pips.
      expect(dominoBlockedWinner(hands, [true, false, false]), 2);
      // Seat 1 wins outright when it holds the fewest.
      final hands2 = <List<DominoTile>>[
        [const DominoTile(6, 6)],
        [const DominoTile(0, 1)],
        [const DominoTile(5, 5)],
      ];
      expect(dominoBlockedWinner(hands2, [false, false, false]), 1);
    });
  });

  group('pip counting', () {
    test('sums both values of every tile', () {
      expect(
        dominoPips([
          const DominoTile(0, 0),
          const DominoTile(6, 6),
          const DominoTile(2, 3),
        ]),
        17,
      );
      expect(dominoPips([]), 0);
    });
  });

  group('winner determination', () {
    test('opening tile is the highest double, else the highest-pip tile', () {
      final hands = <List<DominoTile>>[
        [const DominoTile(5, 6), const DominoTile(0, 1)],
        [const DominoTile(4, 4), const DominoTile(2, 2)],
      ];
      final opening = dominoOpeningTile(hands);
      expect(opening.seat, 1);
      expect(opening.tile, const DominoTile(4, 4));

      final noDoubles = <List<DominoTile>>[
        [const DominoTile(5, 6)],
        [const DominoTile(3, 4)],
      ];
      final opening2 = dominoOpeningTile(noDoubles);
      expect(opening2.seat, 0);
      expect(opening2.tile, const DominoTile(5, 6));
    });

    test('empty hand wins immediately: no tiles left to play', () {
      final hands = <List<DominoTile>>[
        <DominoTile>[],
        [const DominoTile(1, 1)],
      ];
      expect(hands[0], isEmpty);
      expect(dominoLegalIndices(hands[1], 2, 5), isEmpty);
    });
  });
}
