// The 8-ball rules for the Flame edition.
//
// This is a working rule set, not the full WPA rulebook: groups are decided
// on the first legal pot, you keep the table while you pot your own balls,
// a scratch or a miss passes the turn, the 8 only counts once your group is
// cleared, and potting it early loses the rack. It is deliberately small and
// pure Dart so it can be unit-tested without a running game.

import 'pool_flame_geometry.dart';

enum PoolFlamePlayer { you, opponent }

/// What a finished shot did to the table.
class PoolFlameShotResult {
  const PoolFlameShotResult({
    required this.message,
    this.foul = false,
    this.turnEnded = false,
    this.gameOver = false,
    this.winner,
    this.rerack = false,
  });

  final String message;
  final bool foul;
  final bool turnEnded;
  final bool gameOver;
  final PoolFlamePlayer? winner;

  /// The rack has to be rebuilt (the 8 went down on the break).
  final bool rerack;
}

class PoolFlameRules {
  PoolFlamePlayer current = PoolFlamePlayer.you;
  PoolFlamePlayer? winner;
  bool gameOver = false;
  String message = 'Break to start';

  /// 'solids' or 'stripes', once the table has been decided.
  String? yourGroup;
  String? opponentGroup;

  /// Ball numbers that are down.
  final List<int> down = <int>[];

  bool _breakDone = false;

  bool get tableOpen => yourGroup == null;

  void reset() {
    current = PoolFlamePlayer.you;
    winner = null;
    gameOver = false;
    message = 'Break to start';
    yourGroup = null;
    opponentGroup = null;
    down.clear();
    _breakDone = false;
  }

  String? groupOf(PoolFlamePlayer player) =>
      player == PoolFlamePlayer.you ? yourGroup : opponentGroup;

  bool isMine(int number) {
    final group = yourGroup;
    return group != null && poolFlameGroupOf(number) == group;
  }

  bool isTheirs(int number) {
    final group = opponentGroup;
    return group != null && poolFlameGroupOf(number) == group;
  }

  List<int> get yourPotted => down.where(isMine).toList();
  List<int> get opponentPotted => down.where(isTheirs).toList();

  /// True when [player] has cleared their group (so the 8 is next).
  bool hasClearedGroup(PoolFlamePlayer player) {
    final group = groupOf(player);
    if (group == null) return false;
    for (var number = 1; number <= 15; number++) {
      if (poolFlameGroupOf(number) != group) continue;
      if (!down.contains(number)) return false;
    }
    return true;
  }

  /// Applies the outcome of a shot that has just come to rest.
  PoolFlameShotResult applyShot({
    required List<int> potted,
    required bool cuePotted,
    required int? firstHit,
    required bool railAfterContact,
  }) {
    if (gameOver) {
      return PoolFlameShotResult(message: message, gameOver: true, winner: winner);
    }

    final wasBreak = !_breakDone;
    _breakDone = true;
    final pottedObjects = potted.where((number) => number != 0).toList();
    for (final number in pottedObjects) {
      if (!down.contains(number)) down.add(number);
    }
    final shooter = current;
    final pottedEight = pottedObjects.contains(8);
    final clearedBefore = hasClearedGroup(shooter);

    // 8 on the break: the rack is rebuilt, no harm done.
    if (wasBreak && pottedEight) {
      return const PoolFlameShotResult(
        message: '8 on the break - re-racking',
        rerack: true,
      );
    }

    // Scratch: the cue ball comes back and the turn passes.
    if (cuePotted) {
      _switch();
      message = 'Scratch - ${_nameOf(current)} to play';
      return PoolFlameShotResult(message: message, foul: true, turnEnded: true);
    }

    // Nothing hit at all.
    if (firstHit == null && pottedObjects.isEmpty) {
      _switch();
      message = 'No ball hit - ${_nameOf(current)} to play';
      return PoolFlameShotResult(message: message, foul: true, turnEnded: true);
    }

    // The 8 went down.
    if (pottedEight) {
      if (clearedBefore) {
        gameOver = true;
        winner = shooter;
        message = '${_nameOf(shooter)} win the rack';
        return PoolFlameShotResult(
          message: message,
          gameOver: true,
          winner: shooter,
        );
      }
      gameOver = true;
      winner = _other(shooter);
      message = '8 too early - ${_nameOf(winner!)} win the rack';
      return PoolFlameShotResult(
        message: message,
        gameOver: true,
        winner: winner,
        foul: true,
      );
    }

    // Decide the groups the first time something legal goes down.
    if (tableOpen && pottedObjects.isNotEmpty) {
      final first = pottedObjects.firstWhere(
        (number) => poolFlameGroupOf(number) != null,
        orElse: () => 0,
      );
      final group = poolFlameGroupOf(first);
      if (group == 'solids' || group == 'stripes') {
        if (shooter == PoolFlamePlayer.you) {
          yourGroup = group;
          opponentGroup = group == 'solids' ? 'stripes' : 'solids';
        } else {
          opponentGroup = group;
          yourGroup = group == 'solids' ? 'stripes' : 'solids';
        }
      }
    }

    // Did the shooter pot one of their own?
    final pottedOwn = pottedObjects.any(
      (number) =>
          poolFlameGroupOf(number) == groupOf(shooter),
    );

    if (pottedOwn) {
      message = '${_nameOf(shooter)} potted - ${_nameOf(shooter)} to play';
      return PoolFlameShotResult(message: message);
    }

    if (!railAfterContact && pottedObjects.isEmpty) {
      _switch();
      message = 'No cushion after contact - ${_nameOf(current)} to play';
      return PoolFlameShotResult(message: message, foul: true, turnEnded: true);
    }

    _switch();
    message = 'Missed - ${_nameOf(current)} to play';
    return PoolFlameShotResult(message: message, turnEnded: true);
  }

  void _switch() {
    current = _other(current);
  }

  static PoolFlamePlayer _other(PoolFlamePlayer player) =>
      player == PoolFlamePlayer.you
          ? PoolFlamePlayer.opponent
          : PoolFlamePlayer.you;

  static String _nameOf(PoolFlamePlayer player) =>
      player == PoolFlamePlayer.you ? 'You' : 'Opponent';
}
