import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/backgammon/backgammon_engine.dart';

/// A board with exactly the given checkers: [seats] maps a point number
/// (1..24) to (seat, count); everything else is empty.
BackgammonBoard boardWith(Map<int, (int, int)> seats, {List<int> bar = const [0, 0], List<int> off = const [0, 0]}) {
  final owner = List<int>.filled(24, -1);
  final count = List<int>.filled(24, 0);
  seats.forEach((point, sc) {
    owner[point - 1] = sc.$1;
    count[point - 1] = sc.$2;
  });
  return BackgammonBoard(
    owner: owner,
    count: count,
    bar: bar.toList(),
    off: off.toList(),
  );
}

void main() {
  group('standard setup', () {
    test('seat 0 (White) and seat 1 (Black) start on the standard points', () {
      final b = BackgammonBoard.initial();
      expect(b.owner[23], 0);
      expect(b.count[23], 2); // 2 on 24
      expect(b.count[12], 5); // 5 on 13
      expect(b.count[7], 3); // 3 on 8
      expect(b.count[5], 5); // 5 on 6
      expect(b.owner[0], 1);
      expect(b.count[0], 2); // 2 on 1
      expect(b.count[11], 5); // 5 on 12
      expect(b.count[16], 3); // 3 on 17
      expect(b.count[18], 5); // 5 on 19
      expect(b.bar, [0, 0]);
      expect(b.off, [0, 0]);
      var total0 = 0;
      var total1 = 0;
      for (var i = 0; i < 24; i++) {
        if (b.owner[i] == 0) total0 += b.count[i];
        if (b.owner[i] == 1) total1 += b.count[i];
      }
      expect(total0, 15);
      expect(total1, 15);
    });

    test('opening moves exist for every first roll', () {
      final b = BackgammonBoard.initial();
      for (var d1 = 1; d1 <= 6; d1++) {
        for (var d2 = 1; d2 <= 6; d2++) {
          expect(
            backgammonLegalMoves(b, 0, [d1, d2]),
            isNotEmpty,
            reason: 'no opening move for $d1-$d2',
          );
        }
      }
    });
  });

  group('dice', () {
    test('doubles play as four moves of that value', () {
      expect(backgammonDiceForRoll(3, 3), [3, 3, 3, 3]);
      expect(backgammonDiceForRoll(6, 6), [6, 6, 6, 6]);
      expect(backgammonDiceForRoll(2, 5), [2, 5]);
    });

    test('opening roll: higher die starts, tie re-rolls', () {
      expect(backgammonOpeningWinner(5, 3), 0);
      expect(backgammonOpeningWinner(2, 6), 1);
      expect(backgammonOpeningWinner(4, 4), -1);
    });
  });

  group('legal moves', () {
    test('seat 0 moves toward decreasing points, seat 1 toward increasing', () {
      final b = BackgammonBoard.initial();
      final moves0 = backgammonMovesForDie(b, 0, 1);
      expect(
        moves0.map((m) => '${m.fromPoint}->${m.toPoint}'),
        contains('24->23'),
      );
      expect(
        moves0.map((m) => '${m.fromPoint}->${m.toPoint}'),
        contains('6->5'),
      );
      final moves1 = backgammonMovesForDie(b, 1, 1);
      expect(
        moves1.map((m) => '${m.fromPoint}->${m.toPoint}'),
        contains('1->2'),
      );
      expect(
        moves1.map((m) => '${m.fromPoint}->${m.toPoint}'),
        contains('19->20'),
      );
    });

    test('a point with 2+ opposing checkers is blocked', () {
      // Seat 0 checker on 10; seat 1 has 2 on 8 (a 2-move for seat 0).
      final b = boardWith({10: (0, 1), 8: (1, 2)});
      expect(backgammonMovesForDie(b, 0, 2), isEmpty);
      expect(
        backgammonMovesForDie(b, 0, 1).map((m) => m.toPoint),
        contains(9),
      );
    });

    test('landing on a blot hits it to the bar', () {
      final b = boardWith({10: (0, 1), 8: (1, 1)});
      final move = backgammonMovesForDie(b, 0, 2).single;
      expect(backgammonApplyMove(b, 0, move), isTrue);
      expect(b.owner[7], 0);
      expect(b.count[7], 1);
      expect(b.bar, [0, 1]);
    });

    test('a blot of my own colour is not hit', () {
      final b = boardWith({10: (0, 1), 8: (0, 1)});
      final move = backgammonMovesForDie(
        b,
        0,
        2,
      ).singleWhere((m) => m.fromPoint == 10);
      expect(backgammonApplyMove(b, 0, move), isFalse);
      expect(b.count[7], 2);
      expect(b.bar, [0, 0]);
    });
  });

  group('must-use-both / higher-die rule', () {
    test('when both dice can be played, both must be playable in order', () {
      // Seat 0: checkers on 6 and 5, 13 off. Dice 2+3: every first move
      // leaves the other die playable, so all four are legal.
      final b = boardWith({6: (0, 1), 5: (0, 1)}, off: [13, 0]);
      final legal = backgammonLegalMoves(b, 0, [2, 3]);
      expect(legal.length, 4);
    });

    test('when only the higher die can be played, the lower is refused', () {
      // Seat 0: one checker on 3, 14 off. Dice 3+5: the checker can bear
      // off with either die, but not both (one checker) — only the 5 plays.
      final b = boardWith({3: (0, 1)}, off: [14, 0]);
      final legal = backgammonLegalMoves(b, 0, [3, 5]);
      expect(legal, [const BackgammonMove(fromPoint: 3, toPoint: 0, die: 5)]);
    });

    test('when the higher die has no move at all, the lower one plays', () {
      // Seat 0: one checker on 9; seat 1 blocks point 4 with 2 checkers.
      // Dice 5+3: the 5 (9->4) is blocked, so the 3 (9->6) must play.
      final b = boardWith({9: (0, 1), 4: (1, 2)});
      final legal = backgammonLegalMoves(b, 0, [5, 3]);
      expect(legal, [const BackgammonMove(fromPoint: 9, toPoint: 6, die: 3)]);
    });

    test('when neither die can be played, the turn passes', () {
      // Seat 0: one checker on 9; seat 1 blocks 8 and 7 with 2 each.
      final b = boardWith({9: (0, 1), 8: (1, 2), 7: (1, 2)});
      expect(backgammonLegalMoves(b, 0, [1, 2]), isEmpty);
      expect(backgammonLegalMoves(b, 0, [6, 6, 6, 6]), isNotEmpty);
    });

    test('bearing off a lower point is refused while a higher point is occupied', () {
      // Seat 0: checkers on 6 and 2, 13 off. Dice 4+6.
      // 6->2 (4) strands nothing: after it, 2->off (6) still plays.
      // 2->off is not a 4-move (highest point is 6), so the only 4 is 6->2.
      final b = boardWith({6: (0, 1), 2: (0, 1)}, off: [13, 0]);
      final legal = backgammonLegalMoves(b, 0, [4, 6]);
      expect(
        legal.map((m) => '${m.fromPoint}->${m.toPoint}(${m.die})'),
        containsAll(['6->2(4)', '6->0(6)']),
      );
      // Bearing off the 2 with the 6 is refused: the 6 is the highest
      // point, so the 6 must bear off, not the 2.
      expect(
        legal.map((m) => '${m.fromPoint}->${m.toPoint}(${m.die})'),
        isNot(contains('2->0(6)')),
      );
    });
  });

  group('bar', () {
    test('bar checkers must re-enter before any other move', () {
      final b = boardWith(
        {10: (0, 1)},
        bar: [1, 0],
      );
      final moves = backgammonMovesForDie(b, 0, 3);
      expect(moves, [const BackgammonMove(fromPoint: 0, toPoint: 22, die: 3)]);
      expect(backgammonLegalMoves(b, 0, [3, 4]).every((m) => m.isBarEntry), isTrue);
    });

    test('seat 1 re-enters on points 1..6', () {
      final b = boardWith({}, bar: [0, 1]);
      final moves = backgammonMovesForDie(b, 1, 4);
      expect(moves, [const BackgammonMove(fromPoint: 0, toPoint: 4, die: 4)]);
    });

    test('blocked entry point: no move, turn passes', () {
      // Seat 0 on the bar; seat 1 blocks 22 and 21 (entries for 3 and 4).
      final b = boardWith({22: (1, 2), 21: (1, 2)}, bar: [1, 0]);
      expect(backgammonLegalMoves(b, 0, [3, 4]), isEmpty);
    });

    test('re-entering onto a blot hits it', () {
      final b = boardWith({22: (1, 1)}, bar: [1, 0]);
      final move = backgammonMovesForDie(b, 0, 3).single;
      expect(backgammonApplyMove(b, 0, move), isTrue);
      expect(b.bar, [0, 1]);
      expect(b.owner[21], 0);
    });
  });

  group('bearing off', () {
    test('bearing off is closed while a checker is outside the home board', () {
      final b = boardWith({9: (0, 1), 6: (0, 14)});
      expect(backgammonAllInHome(b, 0), isFalse);
      expect(
        backgammonMovesForDie(b, 0, 6).where((m) => m.isBearOff),
        isEmpty,
      );
    });

    test('exact bear-off with the matching die', () {
      final b = boardWith({6: (0, 1), 5: (0, 1)}, off: [13, 0]);
      expect(backgammonAllInHome(b, 0), isTrue);
      final moves = backgammonMovesForDie(b, 0, 6);
      expect(
        moves.map((m) => '${m.fromPoint}->${m.toPoint}'),
        contains('6->0'),
      );
      expect(
        moves.map((m) => '${m.fromPoint}->${m.toPoint}'),
        isNot(contains('5->0')),
      );
    });

    test('highest-point rule: a larger die bears off the highest checker', () {
      // Seat 0: checkers on 4 and 2, 13 off. Die 6: no checker on 6 or 5,
      // so the 4 (highest) bears off.
      final b = boardWith({4: (0, 1), 2: (0, 1)}, off: [13, 0]);
      final moves = backgammonMovesForDie(b, 0, 6);
      expect(
        moves.map((m) => '${m.fromPoint}->${m.toPoint}'),
        contains('4->0'),
      );
      expect(
        moves.map((m) => '${m.fromPoint}->${m.toPoint}'),
        isNot(contains('2->0')),
      );
    });

    test('highest-point rule for seat 1 (lowest point number is highest)', () {
      // Seat 1: checkers on 21 and 23, 13 off. Die 6: exact need for 19
      // is 6; no checker on 19 or 20, so the lowest point (21, need 4)
      // is the highest and bears off.
      final b = boardWith({21: (1, 1), 23: (1, 1)}, off: [0, 13]);
      expect(backgammonAllInHome(b, 1), isTrue);
      final moves = backgammonMovesForDie(b, 1, 6);
      expect(
        moves.map((m) => '${m.fromPoint}->${m.toPoint}'),
        contains('21->0'),
      );
      expect(
        moves.map((m) => '${m.fromPoint}->${m.toPoint}'),
        isNot(contains('23->0')),
      );
    });

    test('bearing off the last checker wins the game', () {
      final b = boardWith({1: (0, 1)}, off: [14, 0]);
      final move = backgammonMovesForDie(b, 0, 1).single;
      backgammonApplyMove(b, 0, move);
      expect(b.off[0], 15);
    });
  });

  group('doubling cube', () {
    test('either player may offer before rolling at cube 1', () {
      expect(
        backgammonCanDouble(cubeValue: 1, cubeOwner: -1, seat: 0, hasRolled: false),
        isTrue,
      );
      expect(
        backgammonCanDouble(cubeValue: 1, cubeOwner: -1, seat: 1, hasRolled: false),
        isTrue,
      );
    });

    test('cannot double after rolling, at 64, or when you own the cube', () {
      expect(
        backgammonCanDouble(cubeValue: 2, cubeOwner: 1, seat: 0, hasRolled: true),
        isFalse,
      );
      expect(
        backgammonCanDouble(cubeValue: 64, cubeOwner: -1, seat: 0, hasRolled: false),
        isFalse,
      );
      expect(
        backgammonCanDouble(cubeValue: 4, cubeOwner: 0, seat: 0, hasRolled: false),
        isFalse,
      );
      // The player who does NOT own the cube may offer.
      expect(
        backgammonCanDouble(cubeValue: 4, cubeOwner: 0, seat: 1, hasRolled: false),
        isTrue,
      );
    });
  });

  group('scoring', () {
    test('single: loser bore off at least one checker', () {
      final b = boardWith({24: (1, 3)}, off: [15, 5]);
      expect(backgammonScoreForWin(b, 0, 2), (type: 'single', points: 2));
    });

    test('gammon: loser bore off zero, nothing on the bar or in my home', () {
      final b = boardWith({12: (1, 15)}, off: [15, 0]);
      expect(backgammonScoreForWin(b, 0, 2), (type: 'gammon', points: 4));
    });

    test('backgammon: loser bore off zero and has a checker on the bar', () {
      final b = boardWith({12: (1, 14)}, bar: [0, 1], off: [15, 0]);
      expect(backgammonScoreForWin(b, 0, 2), (type: 'backgammon', points: 6));
    });

    test('backgammon: loser bore off zero and has a checker in my home', () {
      // Seat 1 checker on point 3 = inside seat 0's home board (1..6).
      final b = boardWith({3: (1, 1), 12: (1, 14)}, off: [15, 0]);
      expect(backgammonScoreForWin(b, 0, 1), (type: 'backgammon', points: 3));
    });

    test('gammon at cube 1 is 2 points, backgammon is 3', () {
      final gammon = boardWith({12: (1, 15)}, off: [15, 0]);
      expect(backgammonScoreForWin(gammon, 0, 1), (type: 'gammon', points: 2));
      final bg = boardWith({12: (1, 14)}, bar: [0, 1], off: [15, 0]);
      expect(backgammonScoreForWin(bg, 0, 1), (type: 'backgammon', points: 3));
    });
  });
}
