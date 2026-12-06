/// Stage 1 match plumbing: how a pool game is configured and what it
/// reports when it ends.
///
/// The economy service (stage 2) and the socket service (stage 3) hook
/// into [PoolMatchResult]: a network opponent only has to produce the
/// same result shape the AI produces here, and wagering plugs into
/// [PoolMatchResult.coinsDelta] — which is always 0 in stage 1 (no
/// betting yet).
enum PoolMatchMode {
  /// Solo table: shoot freely, no opponent, no turns, no fouls.
  practice,

  /// Full 8-ball match against the local AI.
  vsAi,
}

/// AI strength. Easy misses more; Normal aims tighter.
enum PoolDifficulty { easy, normal }

/// How one local game is set up. Passed from the pool hub into the
/// local game screen; stage 3 will pass the same shape for an online
/// match (with the opponent kind swapped to network).
class PoolMatchConfig {
  const PoolMatchConfig({
    this.mode = PoolMatchMode.vsAi,
    this.difficulty = PoolDifficulty.normal,
    this.cueId = 'maple',
  });

  final PoolMatchMode mode;
  final PoolDifficulty difficulty;

  /// Selected cue id (see [kPoolCues]); visual only in stage 1.
  final String cueId;

  bool get isPractice => mode == PoolMatchMode.practice;
}

/// What a finished game reports. Built by the local game screen at
/// game over; the pool profile service turns it into XP, and stage 2
/// turns it into coins via [PoolProgress.recordMatchEnd] (delivered as
/// a [PoolMatchPayout], not through [coinsDelta]).
class PoolMatchResult {
  const PoolMatchResult({
    required this.winnerSeat,
    required this.reason,
    required this.ballsPottedByWinner,
    required this.duration,
    required this.xpEarned,
    this.coinsDelta = 0,
  });

  /// 0 = you, 1 = opponent, -1 = no winner (practice quit).
  final int winnerSeat;

  /// 'eight' | 'early-eight' | 'eight-foul' | 'eight-off-table' |
  /// 'opponent-left' | 'practice' | 'forfeit'.
  final String reason;

  /// Balls the winner potted (for the result screen).
  final int ballsPottedByWinner;

  /// How long the match lasted.
  final Duration duration;

  /// XP awarded for this result (already banked by the profile service
  /// when the result is reported).
  final int xpEarned;

  /// Coins won/lost. Always 0 in stage 1 — no wagering yet.
  final int coinsDelta;

  bool get youWon => winnerSeat == 0;
}
