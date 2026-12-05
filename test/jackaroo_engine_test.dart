import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/jackaroo/jackaroo_engine.dart';

/// Fresh board: every marble in base.
List<List<int>> freshBoard() => List.generate(
  4,
  (_) => List.filled(4, -1),
);

void main() {
  group('deck', () {
    test('54 cards: 52 + 2 jokers, all ids unique', () {
      final deck = jackarooFullDeck();
      expect(deck.length, 54);
      expect(deck.map((c) => c.id).toSet().length, 54);
      expect(deck.where((c) => c.isJoker).length, 2);
      expect(deck.where((c) => c.rank == 'A').length, 4);
    });

    test('deal gives 4 cards each and leaves 38 in the deck', () {
      final deal = jackarooDeal(4, Random(7));
      expect(deal.hands.length, 4);
      for (final hand in deal.hands) {
        expect(hand.length, 4);
      }
      expect(deal.deck.length, 38);
      final all = [...deal.hands.expand((h) => h), ...deal.deck];
      expect(all.map((c) => c.id).toSet().length, 54);
    });
  });

  group('card values', () {
    test('numbered cards move face value, Q=12, K=13, Joker=15', () {
      expect(const JackarooCard('2H', '2', 'H').fixedSteps, 2);
      expect(const JackarooCard('10D', '10', 'D').fixedSteps, 10);
      expect(const JackarooCard('QC', 'Q', 'C').fixedSteps, 12);
      expect(const JackarooCard('KS', 'K', 'S').fixedSteps, 13);
      expect(const JackarooCard('Joker1', 'Joker', '').fixedSteps, 15);
    });

    test('A has no fixed steps (choice 1/11), J is a swap', () {
      expect(const JackarooCard('AS', 'A', 'S').fixedSteps, isNull);
      expect(const JackarooCard('JD', 'J', 'D').fixedSteps, isNull);
      expect(const JackarooCard('JD', 'J', 'D').isJack, isTrue);
      expect(const JackarooCard('AS', 'A', 'S').isAce, isTrue);
    });

    test('fromId parses ranks, suits and jokers', () {
      expect(JackarooCard.fromId('10D').rank, '10');
      expect(JackarooCard.fromId('10D').suit, 'D');
      expect(JackarooCard.fromId('Joker2').isJoker, isTrue);
      expect(JackarooCard.fromId('KH').suitSymbol, '♥');
      expect(JackarooCard.fromId('AS').isRed, isFalse);
      expect(JackarooCard.fromId('AD').isRed, isTrue);
    });
  });

  group('bring-out', () {
    test('die 6 or 1 allows bring-out, other dice do not', () {
      final hand = [const JackarooCard('5H', '5', 'H')];
      final board = freshBoard();
      expect(
        jackarooLegalMoves(
          hand: hand,
          die: 6,
          marbles: board,
          seat: 0,
        ).where((m) => m.kind == JackarooMoveKind.bringOut),
        isNotEmpty,
      );
      expect(
        jackarooLegalMoves(
          hand: hand,
          die: 1,
          marbles: board,
          seat: 0,
        ).where((m) => m.kind == JackarooMoveKind.bringOut),
        isNotEmpty,
      );
      expect(
        jackarooLegalMoves(
          hand: hand,
          die: 3,
          marbles: board,
          seat: 0,
        ),
        isEmpty,
      );
    });

    test('own marble on the start cell blocks the exit', () {
      // A Jack cannot move anything here (no opponent track marble to
      // swap with), so the only possible play would be the die bring-out
      // — blocked by my own marble sitting on the start cell.
      final hand = [const JackarooCard('JH', 'J', 'H')];
      final board = freshBoard()..[0][0] = 0; // on my start cell
      expect(
        jackarooLegalMoves(hand: hand, die: 6, marbles: board, seat: 0),
        isEmpty,
      );
    });

    test('bring-out kills opponents on the start cell', () {
      final board = freshBoard()
        ..[1][0] = 39; // seat 1 marble on absolute cell 0 (my start)
      expect(jackarooAbsoluteCell(1, 39), 0);
      final result = jackarooApplyMove(
        board,
        0,
        const JackarooMove(cardIndex: 0, kind: JackarooMoveKind.bringOut),
      );
      expect(result.marbles[0][0], 0);
      expect(result.marbles[1][0], -1);
      expect(result.killed, 1);
    });

    test('die bring-out + card move in one play', () {
      final hand = [const JackarooCard('5H', '5', 'H')];
      final board = freshBoard();
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 6,
        marbles: board,
        seat: 0,
      );
      final combined = moves.where(
        (m) =>
            m.kind == JackarooMoveKind.move &&
            m.marble == 2 &&
            m.dieBringOut,
      );
      expect(combined, isNotEmpty);
      final result = jackarooApplyMove(board, 0, combined.first);
      expect(result.marbles[0][2], 5); // out (0) then +5
    });
  });

  group('moves and killing', () {
    test('a 5 moves a track marble 5 steps', () {
      final board = freshBoard()..[0][0] = 10;
      final result = jackarooApplyMove(
        board,
        0,
        const JackarooMove(
          cardIndex: 0,
          kind: JackarooMoveKind.move,
          marble: 0,
          steps: 5,
        ),
      );
      expect(result.marbles[0][0], 15);
      expect(result.killed, 0);
    });

    test('landing on an opponent kills them (all on that cell)', () {
      // Seat 0 at progress 10 (abs 10); seat 1 at progress 49 (abs 10).
      final board = freshBoard()
        ..[0][0] = 10
        ..[1][0] = 49
        ..[1][1] = 49;
      expect(jackarooAbsoluteCell(1, 49), 10);
      final result = jackarooApplyMove(
        board,
        0,
        const JackarooMove(
          cardIndex: 0,
          kind: JackarooMoveKind.move,
          marble: 0,
          steps: 5,
        ),
      );
      // Seat 0 moves 10 -> 15 (abs 15): no kill. Use steps to land on 10
      // instead: seat 0 at 5, +5 -> 10.
      expect(result.marbles[0][0], 15);
      expect(result.killed, 0);

      final board2 = freshBoard()
        ..[0][0] = 5
        ..[1][0] = 49
        ..[1][1] = 49;
      final result2 = jackarooApplyMove(
        board2,
        0,
        const JackarooMove(
          cardIndex: 0,
          kind: JackarooMoveKind.move,
          marble: 0,
          steps: 5,
        ),
      );
      expect(result2.marbles[0][0], 10);
      expect(result2.marbles[1][0], -1);
      expect(result2.marbles[1][1], -1);
      expect(result2.killed, 2);
    });

    test('safe start cells are exempt from killing', () {
      // Seat 0 at progress 8 (abs 8)... land on seat 1's marble sitting
      // on absolute 13 (seat 1's start, a safe cell).
      // Seat 1 progress 0 -> abs 13. Seat 0 progress 8 -> abs 8; +5 -> 13.
      final board = freshBoard()
        ..[0][0] = 8
        ..[1][0] = 0;
      expect(jackarooAbsoluteCell(1, 0), 13);
      final result = jackarooApplyMove(
        board,
        0,
        const JackarooMove(
          cardIndex: 0,
          kind: JackarooMoveKind.move,
          marble: 0,
          steps: 5,
        ),
      );
      expect(result.marbles[0][0], 13);
      expect(result.marbles[1][0], 0);
      expect(result.killed, 0);
    });

    test('partner marbles are never killed', () {
      // Seat 0 lands on seat 2 (partner) at absolute 10.
      final board = freshBoard()
        ..[0][0] = 5
        ..[2][0] = 49; // seat 2: (26 + 49) % 52 = 23? no: abs of 49 is 23
      expect(jackarooAbsoluteCell(2, 49), 23);
      // Seat 2 progress 36 -> (26 + 36) % 52 = 10.
      board[2][0] = 36;
      expect(jackarooAbsoluteCell(2, 36), 10);
      final result = jackarooApplyMove(
        board,
        0,
        const JackarooMove(
          cardIndex: 0,
          kind: JackarooMoveKind.move,
          marble: 0,
          steps: 5,
        ),
      );
      expect(result.marbles[2][0], 36);
      expect(result.killed, 0);
    });

    test('multiple own marbles may share a cell', () {
      final board = freshBoard()
        ..[0][0] = 10
        ..[0][1] = 5;
      final result = jackarooApplyMove(
        board,
        0,
        const JackarooMove(
          cardIndex: 0,
          kind: JackarooMoveKind.move,
          marble: 1,
          steps: 5,
        ),
      );
      expect(result.marbles[0][0], 10);
      expect(result.marbles[0][1], 10);
    });
  });

  group('ace and face cards', () {
    test('A offers both 1 and 11', () {
      final hand = [const JackarooCard('AS', 'A', 'S')];
      final board = freshBoard()..[0][0] = 20;
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board,
        seat: 0,
      );
      final steps = moves
          .where((m) => m.kind == JackarooMoveKind.move)
          .map((m) => m.steps)
          .toSet();
      expect(steps, containsAll(<int>[1, 11]));
      expect(
        moves.where((m) => m.kind == JackarooMoveKind.move && m.steps == 11),
        isNotEmpty,
      );
    });

    test('K moves 13 or brings a marble out', () {
      final hand = [const JackarooCard('KD', 'K', 'D')];
      final board = freshBoard()..[0][0] = 20;
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board,
        seat: 0,
      );
      expect(
        moves.any(
          (m) => m.kind == JackarooMoveKind.move && m.steps == 13,
        ),
        isTrue,
      );
      expect(
        moves.any((m) => m.kind == JackarooMoveKind.bringOut),
        isTrue,
      );
    });

    test('Joker moves 15 or brings a marble out', () {
      final hand = [const JackarooCard('Joker1', 'Joker', '')];
      final board = freshBoard()..[0][0] = 20;
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board,
        seat: 0,
      );
      expect(
        moves.any(
          (m) => m.kind == JackarooMoveKind.move && m.steps == 15,
        ),
        isTrue,
      );
      expect(
        moves.any((m) => m.kind == JackarooMoveKind.bringOut),
        isTrue,
      );
    });

    test('Q moves 12', () {
      final hand = [const JackarooCard('QH', 'Q', 'H')];
      final board = freshBoard()..[0][0] = 20;
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board,
        seat: 0,
      );
      expect(
        moves
            .where((m) => m.kind == JackarooMoveKind.move)
            .map((m) => m.steps)
            .toSet(),
        <int>{12},
      );
    });
  });

  group('swap', () {
    test('J swaps my track marble with an opponent track marble', () {
      final hand = [const JackarooCard('JH', 'J', 'H')];
      final board = freshBoard()
        ..[0][0] = 10 // abs 10
        ..[1][0] = 20; // abs 33
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board,
        seat: 0,
      );
      final swaps = moves
          .where((m) => m.kind == JackarooMoveKind.swap)
          .toList();
      expect(swaps, isNotEmpty);
      expect(
        swaps.any((m) => m.targetSeat == 1 && m.targetMarble == 0),
        isTrue,
      );
      final result = jackarooApplyMove(
        board,
        0,
        swaps.firstWhere(
          (m) => m.targetSeat == 1 && m.targetMarble == 0,
        ),
      );
      // My marble takes absolute 33 -> progress 33; theirs takes
      // absolute 10 -> progress (10 - 13 + 52) % 52 = 49.
      expect(result.marbles[0][0], 33);
      expect(result.marbles[1][0], 49);
      expect(jackarooAbsoluteCell(0, 33), 33);
      expect(jackarooAbsoluteCell(1, 49), 10);
      expect(result.killed, 0);
    });

    test('J cannot swap base or home-stretch marbles', () {
      final hand = [const JackarooCard('JH', 'J', 'H')];
      final board = freshBoard()
        ..[0][0] = 10
        ..[0][1] = -1 // base
        ..[0][2] = 53 // home stretch
        ..[1][0] = -1
        ..[1][1] = 52
        ..[1][2] = 20;
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board,
        seat: 0,
      );
      final swaps = moves
          .where((m) => m.kind == JackarooMoveKind.swap)
          .toList();
      expect(swaps, isNotEmpty);
      expect(swaps.every((m) => m.marble == 0), isTrue);
      expect(
        swaps.every((m) => m.targetSeat == 1 && m.targetMarble == 2),
        isTrue,
      );
    });

    test('J cannot swap with a partner marble', () {
      final hand = [const JackarooCard('JH', 'J', 'H')];
      final board = freshBoard()
        ..[0][0] = 10
        ..[2][0] = 20;
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board,
        seat: 0,
      );
      expect(
        moves.where((m) => m.kind == JackarooMoveKind.swap),
        isEmpty,
      );
    });
  });

  group('home stretch and finish', () {
    test('exact count required to finish; overshoot is illegal', () {
      final hand = [const JackarooCard('2H', '2', 'H')];
      final board = freshBoard()..[0][0] = 55;
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board,
        seat: 0,
      );
      expect(
        moves.where((m) => m.kind == JackarooMoveKind.move),
        isEmpty,
      );
      final board2 = freshBoard()..[0][0] = 54;
      final moves2 = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board2,
        seat: 0,
      );
      expect(
        moves2.where((m) => m.kind == JackarooMoveKind.move),
        hasLength(1),
      );
      final result = jackarooApplyMove(board2, 0, moves2.first);
      expect(result.marbles[0][0], 56);
    });

    test('ring into home stretch crosses at 51', () {
      final board = freshBoard()..[0][0] = 49;
      final result = jackarooApplyMove(
        board,
        0,
        const JackarooMove(
          cardIndex: 0,
          kind: JackarooMoveKind.move,
          marble: 0,
          steps: 3,
        ),
      );
      expect(result.marbles[0][0], 52);
    });

    test('marbles in the home stretch cannot be killed', () {
      // Seat 1 marble at progress 51 is in the home stretch (no abs).
      final board = freshBoard()
        ..[1][0] = 51
        ..[0][0] = 0;
      expect(jackarooAbsoluteCell(1, 51), -1);
      // No move of seat 0 can land on it: it has no ring cell.
      final hand = [const JackarooCard('5H', '5', 'H')];
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 4,
        marbles: board,
        seat: 0,
      );
      expect(moves, isNotEmpty);
      for (final m in moves.where(
        (m) => m.kind == JackarooMoveKind.move,
      )) {
        final r = jackarooApplyMove(board, 0, m);
        expect(r.marbles[1][0], 51);
        expect(r.killed, 0);
      }
    });

    test('counts: base, home, finished', () {
      final counts = jackarooCounts([-1, 52, 56, 30]);
      expect(counts.base, 1);
      expect(counts.home, 1);
      expect(counts.finished, 1);
      expect(jackarooCounts([-2, -2, -2, -2]), (base: 0, home: 0, finished: 0));
    });
  });

  group('pass detection', () {
    test('no legal move and no bring-out means pass', () {
      // All marbles home except one stuck at 55, hand has only a 2,
      // die is 4: nothing can move.
      final hand = [const JackarooCard('2H', '2', 'H')];
      final board = freshBoard()
        ..[0] = [56, 56, 56, 55];
      expect(
        jackarooLegalMoves(hand: hand, die: 4, marbles: board, seat: 0),
        isEmpty,
      );
    });

    test('a playable card means no pass', () {
      final hand = [const JackarooCard('2H', '2', 'H')];
      final board = freshBoard()..[0][0] = 20;
      expect(
        jackarooLegalMoves(hand: hand, die: 4, marbles: board, seat: 0),
        isNotEmpty,
      );
    });

    test('die 6 with only unplayable cards still allows a bring-out play', () {
      // All marbles in base, hand is a 2, die 6: the 2 cannot move a
      // base marble on its own, but the die bring-out spends the card.
      final hand = [const JackarooCard('2H', '2', 'H')];
      final board = freshBoard();
      final moves = jackarooLegalMoves(
        hand: hand,
        die: 6,
        marbles: board,
        seat: 0,
      );
      expect(
        moves.any((m) => m.kind == JackarooMoveKind.bringOut),
        isTrue,
      );
      expect(
        moves.any(
          (m) =>
              m.kind == JackarooMoveKind.move &&
              m.marble == 0 &&
              m.dieBringOut,
        ),
        isTrue,
      );
    });
  });

  group('team win', () {
    test('first team with all 8 marbles home wins', () {
      final board = freshBoard()
        ..[0] = [56, 56, 56, 56]
        ..[2] = [56, 56, 56, 56]
        ..[1] = [56, 56, 56, 10]
        ..[3] = [56, 56, 56, 56];
      expect(
        jackarooWinnerTeam(board, [false, false, false, false]),
        0,
      );
    });

    test('no winner while a marble is still out', () {
      final board = freshBoard()
        ..[0] = [56, 56, 56, 56]
        ..[2] = [56, 56, 56, 55];
      expect(
        jackarooWinnerTeam(board, [false, false, false, false]),
        -1,
      );
    });

    test('a partner who left no longer blocks the team win', () {
      final board = freshBoard()
        ..[0] = [56, 56, 56, 56]
        ..[2] = [-2, -2, -2, -2];
      expect(
        jackarooWinnerTeam(board, [false, false, true, false]),
        0,
      );
    });

    test('teams are opposite seats', () {
      expect(jackarooTeamOf(0), 0);
      expect(jackarooTeamOf(2), 0);
      expect(jackarooTeamOf(1), 1);
      expect(jackarooTeamOf(3), 1);
      expect(jackarooIsOpponent(0, 2), isFalse);
      expect(jackarooIsOpponent(0, 1), isTrue);
    });
  });

  group('board geometry', () {
    test('the 52 ring cells walk the 14x14 perimeter exactly once', () {
      final seen = <(int, int)>{};
      for (var abs = 0; abs < 52; abs++) {
        final rc = jackarooCellRowCol(abs);
        expect(seen.add(rc), isTrue, reason: 'cell $abs repeats $rc');
        // Perimeter only: on an edge of the 14x14 grid.
        expect(
          rc.$1 == 0 || rc.$1 == 13 || rc.$2 == 0 || rc.$2 == 13,
          isTrue,
        );
      }
      expect(seen.length, 52);
    });

    test('starts sit on the four corners', () {
      expect(jackarooCellRowCol(0), (0, 0));
      expect(jackarooCellRowCol(13), (0, 13));
      expect(jackarooCellRowCol(26), (13, 13));
      expect(jackarooCellRowCol(39), (13, 0));
    });

    test('absolute cells follow the starts', () {
      expect(jackarooAbsoluteCell(0, 0), 0);
      expect(jackarooAbsoluteCell(1, 0), 13);
      expect(jackarooAbsoluteCell(2, 0), 26);
      expect(jackarooAbsoluteCell(3, 0), 39);
      expect(jackarooAbsoluteCell(0, 50), 50);
      expect(jackarooAbsoluteCell(0, 51), -1);
    });
  });
}
