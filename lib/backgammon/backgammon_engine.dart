// Pure Backgammon rules — no Flutter imports, so this file is
// unit-testable on its own. The server (Mega_Server/partyGames.js)
// implements the same rules authoritatively; the client only renders
// state and sends intents, and uses these helpers for local display math
// (legal moves, cube logic, scoring) — never to decide an outcome.
//
// Variant implemented (standard 2-player Backgammon): 2 players, 24
// points, 15 checkers each. Standard setup: seat 0 ("White", moves
// 24 -> 1): 2 on 24, 5 on 13, 3 on 8, 5 on 6. Seat 1 ("Black", moves
// 1 -> 24): 2 on 1, 5 on 12, 3 on 17, 5 on 19. Dice: 2 dice per turn,
// doubles play as FOUR moves of that value. A player must use both dice
// when legally possible; when only one can be played it must be the
// higher one (or the lower one when the higher die has no move at all);
// when neither can be played the turn passes. Landing on a
// single opposing checker (a blot) hits it to the bar; a point with 2+
// opposing checkers is blocked. Bar checkers must re-enter before any
// other move. Bearing off opens once all 15 checkers are in the home
// board: a die bears off the checker on the matching point, or from the
// highest occupied point when no checker sits on a higher point than
// the die. Doubling cube starts at 1, either player may offer before
// rolling (max 64); accepting doubles the cube and gives it to the
// accepter, declining loses at the current cube value. No Crawford rule
// in v1; a single game per room (no multi-game match). Scoring: single
// = 1x cube, gammon (loser bore off zero) = 2x, backgammon (loser bore
// off zero AND has a checker on the bar or in the winner's home board)
// = 3x.

const int backgammonPointCount = 24;
const int backgammonCheckerCount = 15;
const int backgammonMaxCube = 64;

/// One move. [fromPoint] is 0 for the bar, else a point number 1..24.
/// [toPoint] is 0 for bearing off, else a point number 1..24.
class BackgammonMove {
  const BackgammonMove({
    required this.fromPoint,
    required this.toPoint,
    required this.die,
  });

  final int fromPoint;
  final int toPoint;
  final int die;

  bool get isBarEntry => fromPoint == 0;
  bool get isBearOff => toPoint == 0;

  /// Wire form: from is 'bar' or a point number, to is a point number
  /// or 'off' (see Mega_Server/partyGames.js backgammonMove).
  String get fromWire => isBarEntry ? 'bar' : '$fromPoint';
  String get toWire => isBearOff ? 'off' : '$toPoint';

  @override
  bool operator ==(Object other) =>
      other is BackgammonMove &&
      fromPoint == other.fromPoint &&
      toPoint == other.toPoint &&
      die == other.die;

  @override
  int get hashCode => Object.hash(fromPoint, toPoint, die);

  @override
  String toString() =>
      '${isBarEntry ? 'bar' : fromPoint} -> ${isBearOff ? 'off' : toPoint} ($die)';
}

/// The board: one entry per point 1..24, plus the bar and the borne-off
/// trays. [owner] is -1 for an empty point, else the seat (0 or 1).
class BackgammonBoard {
  BackgammonBoard({
    required this.owner,
    required this.count,
    required this.bar,
    required this.off,
  })  : assert(owner.length == backgammonPointCount),
        assert(count.length == backgammonPointCount),
        assert(bar.length == 2),
        assert(off.length == 2);

  factory BackgammonBoard.initial() {
    final owner = List<int>.filled(backgammonPointCount, -1);
    final count = List<int>.filled(backgammonPointCount, 0);
    void put(int point, int seat, int n) {
      owner[point - 1] = seat;
      count[point - 1] = n;
    }

    put(24, 0, 2);
    put(13, 0, 5);
    put(8, 0, 3);
    put(6, 0, 5);
    put(1, 1, 2);
    put(12, 1, 5);
    put(17, 1, 3);
    put(19, 1, 5);
    return BackgammonBoard(
      owner: owner,
      count: count,
      bar: <int>[0, 0],
      off: <int>[0, 0],
    );
  }

  final List<int> owner;
  final List<int> count;
  final List<int> bar;
  final List<int> off;

  BackgammonBoard clone() => BackgammonBoard(
        owner: owner.toList(),
        count: count.toList(),
        bar: bar.toList(),
        off: off.toList(),
      );

}

/// Die value needed to bear a checker off point [point] (1..24) exactly.
int backgammonBearNeed(int seat, int point) => seat == 0 ? point : 25 - point;

/// Is every checker of [seat] in the home board (or already borne off)?
/// Seat 0 home: points 1..6. Seat 1 home: points 19..24.
bool backgammonAllInHome(BackgammonBoard board, int seat) {
  var home = 0;
  for (var i = 0; i < backgammonPointCount; i++) {
    final inHome = seat == 0 ? i < 6 : i >= 18;
    if (inHome && board.owner[i] == seat) home += board.count[i];
  }
  return home + board.off[seat] == backgammonCheckerCount;
}

/// The occupied point with the largest bear-off need (the "highest"
/// point): the largest point number for seat 0, the smallest for seat 1.
/// -1 when the seat has no checker on the board.
int backgammonHighestPoint(BackgammonBoard board, int seat) {
  var best = -1;
  var bestNeed = -1;
  for (var i = 0; i < backgammonPointCount; i++) {
    if (board.owner[i] != seat || board.count[i] == 0) continue;
    final need = backgammonBearNeed(seat, i + 1);
    if (need > bestNeed) {
      bestNeed = need;
      best = i + 1;
    }
  }
  return best;
}

/// Every move [seat] can make with one die value, ignoring the
/// must-use-both / higher-die rule.
List<BackgammonMove> backgammonMovesForDie(
  BackgammonBoard board,
  int seat,
  int die,
) {
  final out = <BackgammonMove>[];
  if (board.bar[seat] > 0) {
    final entry = seat == 0 ? 25 - die : die;
    final t = entry - 1;
    if (board.owner[t] == -1 ||
        board.owner[t] == seat ||
        board.count[t] < 2) {
      out.add(BackgammonMove(fromPoint: 0, toPoint: entry, die: die));
    }
    return out;
  }
  final homeAll = backgammonAllInHome(board, seat);
  final highest = homeAll ? backgammonHighestPoint(board, seat) : -1;
  for (var i = 0; i < backgammonPointCount; i++) {
    if (board.owner[i] != seat || board.count[i] == 0) continue;
    final point = i + 1;
    final dest = seat == 0 ? i - die : i + die;
    if (dest >= 0 && dest < backgammonPointCount) {
      if (board.owner[dest] == -1 ||
          board.owner[dest] == seat ||
          board.count[dest] < 2) {
        out.add(
          BackgammonMove(fromPoint: point, toPoint: dest + 1, die: die),
        );
      }
    } else if (homeAll) {
      final need = backgammonBearNeed(seat, point);
      if (need == die) {
        out.add(BackgammonMove(fromPoint: point, toPoint: 0, die: die));
      } else if (point == highest && die > need) {
        out.add(BackgammonMove(fromPoint: point, toPoint: 0, die: die));
      }
    }
  }
  return out;
}

/// Applies [move] to [board] (mutates it; clone first when the board
/// must survive). Returns true when a blot was hit to the bar.
bool backgammonApplyMove(
  BackgammonBoard board,
  int seat,
  BackgammonMove move,
) {
  if (move.isBarEntry) {
    board.bar[seat]--;
  } else {
    final p = move.fromPoint - 1;
    board.count[p]--;
    if (board.count[p] == 0) board.owner[p] = -1;
  }
  if (move.isBearOff) {
    board.off[seat]++;
    return false;
  }
  final t = move.toPoint - 1;
  if (board.owner[t] != -1 && board.owner[t] != seat && board.count[t] == 1) {
    board.owner[t] = seat;
    board.count[t] = 1;
    board.bar[1 - seat]++;
    return true;
  }
  board.owner[t] = seat;
  board.count[t]++;
  return false;
}

/// Can [seat] play both dice (in either order) from this position?
bool backgammonCanUseBoth(
  BackgammonBoard board,
  int seat,
  int d1,
  int d2,
) {
  for (final mv in backgammonMovesForDie(board, seat, d1)) {
    final clone = board.clone();
    backgammonApplyMove(clone, seat, mv);
    if (backgammonMovesForDie(clone, seat, d2).isNotEmpty) return true;
  }
  for (final mv in backgammonMovesForDie(board, seat, d2)) {
    final clone = board.clone();
    backgammonApplyMove(clone, seat, mv);
    if (backgammonMovesForDie(clone, seat, d1).isNotEmpty) return true;
  }
  return false;
}

/// Legal moves for [seat] with [remaining] dice, honouring the ordering
/// rules: both dice must be used when legally possible (a first move must
/// leave the other die playable); when both cannot be used, only the
/// higher die may be played. Empty when the turn must pass.
List<BackgammonMove> backgammonLegalMoves(
  BackgammonBoard board,
  int seat,
  List<int> remaining,
) {
  if (remaining.isEmpty) return const <BackgammonMove>[];
  final distinct = remaining.toSet().toList();
  if (distinct.length == 1) {
    return backgammonMovesForDie(board, seat, distinct[0]);
  }
  final d1 = distinct[0];
  final d2 = distinct[1];
  if (!backgammonCanUseBoth(board, seat, d1, d2)) {
    // Only one die can be played: it must be the higher one — unless
    // the higher die has no move at all, then the lower one plays.
    final hi = d1 > d2 ? d1 : d2;
    final hiMoves = backgammonMovesForDie(board, seat, hi);
    if (hiMoves.isNotEmpty) return hiMoves;
    return backgammonMovesForDie(board, seat, d1 > d2 ? d2 : d1);
  }
  final out = <BackgammonMove>[];
  for (final d in distinct) {
    final other = d == d1 ? d2 : d1;
    for (final mv in backgammonMovesForDie(board, seat, d)) {
      final clone = board.clone();
      backgammonApplyMove(clone, seat, mv);
      if (backgammonMovesForDie(clone, seat, other).isNotEmpty) {
        out.add(mv);
      }
    }
  }
  return out;
}

/// The dice a roll of [d1], [d2] leaves to play: doubles play as four.
List<int> backgammonDiceForRoll(int d1, int d2) =>
    d1 == d2 ? <int>[d1, d1, d1, d1] : <int>[d1, d2];

/// May [seat] offer a double? Only at the start of their own turn before
/// rolling, while the cube is below 64 and the other player owns it (or
/// nobody owns it yet).
bool backgammonCanDouble({
  required int cubeValue,
  required int cubeOwner,
  required int seat,
  required bool hasRolled,
}) =>
    !hasRolled &&
    cubeValue < backgammonMaxCube &&
    cubeOwner != seat;

/// Result of a finished game for [winnerSeat]: the score type and the
/// points (cube multiples). Gammon: the loser bore off zero checkers.
/// Backgammon: the loser bore off zero AND has a checker on the bar or
/// in the winner's home board.
({String type, int points}) backgammonScoreForWin(
  BackgammonBoard board,
  int winnerSeat,
  int cubeValue,
) {
  final loser = 1 - winnerSeat;
  if (board.off[loser] > 0) return (type: 'single', points: cubeValue);
  var inWinnerHome = false;
  for (var i = 0; i < backgammonPointCount; i++) {
    final inHome = winnerSeat == 0 ? i < 6 : i >= 18;
    if (inHome && board.owner[i] == loser && board.count[i] > 0) {
      inWinnerHome = true;
      break;
    }
  }
  if (board.bar[loser] > 0 || inWinnerHome) {
    return (type: 'backgammon', points: cubeValue * 3);
  }
  return (type: 'gammon', points: cubeValue * 2);
}

/// Winner of the opening roll: each player rolled one die; the higher
/// starts and plays the two rolled values as the first roll. -1 on a tie
/// (re-roll both dice).
int backgammonOpeningWinner(int rollSeat0, int rollSeat1) {
  if (rollSeat0 == rollSeat1) return -1;
  return rollSeat0 > rollSeat1 ? 0 : 1;
}
