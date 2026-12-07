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

  /// Two humans share one phone (hotseat). Both seats shoot; the
  /// winner takes the pot (see [PoolMatchConfig.entryFee]).
  passNPlay,

  /// Timed solo shootout: pot as many balls as you can before the
  /// clock runs out. Re-racks on clear.
  quickFire,

  /// Solo custom challenge built in Creator Mode: pot the target ball
  /// within the shots / time allowed.
  creator,

  /// Full 8-ball match against the AI with the projected aim guideline
  /// and its ghost ring switched off. The cue stick still draws: the
  /// stick is not the guideline. This is the menu's "Play No
  /// Guidelines" tile, which the recording shows as its own mode
  /// rather than a settings toggle.
  noGuidelines,

  /// Nine ball: balls 1 to 9 in a diamond, and potting the 9 wins
  /// outright. A separate mode so no 8-ball rule has to move.
  nineBall,
}

/// AI strength. Easy misses more; Normal aims tighter.
enum PoolDifficulty { easy, normal }

/// A custom challenge built in Creator Mode (audit item 4).
///
/// Local-only: the challenge is a layout + rules, encoded as a short
/// shareable code ([code]) that another phone can paste back into
/// Creator Mode to load the same challenge. No server is involved.
class PoolCreatorChallenge {
  const PoolCreatorChallenge({
    required this.ballNumbers,
    required this.targetBall,
    this.shotsAllowed = 0,
    this.callPocket = false,
    this.timeLimitSeconds = 0,
  });

  /// Balls on the table (1..15). Always contains [targetBall].
  final List<int> ballNumbers;

  /// The ball that must be potted to complete the challenge.
  final int targetBall;

  /// Shots allowed (0 = unlimited).
  final int shotsAllowed;

  /// When true, every shot must call a pocket, and the target ball
  /// must drop in the called pocket.
  final bool callPocket;

  /// Time limit in seconds (0 = no limit).
  final int timeLimitSeconds;

  static const List<int> shotOptions = <int>[0, 3, 5, 10];
  static const List<int> timeOptions = <int>[0, 30, 60, 90];

  /// Short shareable code, e.g. `KIVOO-7Q2XA`. Encodes the layout
  /// (15-bit mask), target (4 bits), shots option (2 bits), call
  /// pocket (1 bit) and time option (2 bits) = 24 bits in 5 base-32
  /// characters. Pure — unit-testable, no I/O.
  String get code {
    var bits = 0;
    for (final n in ballNumbers) {
      if (n >= 1 && n <= 15) bits |= 1 << (n - 1);
    }
    bits |= (targetBall - 1) << 15;
    bits |= shotOptions.indexOf(shotsAllowed).clamp(0, 3) << 19;
    bits |= (callPocket ? 1 : 0) << 21;
    bits |= timeOptions.indexOf(timeLimitSeconds).clamp(0, 3) << 22;
    const alphabet = 'ABCDEFGHJKMNPQRSTVWXYZ0123456789';
    final chars = StringBuffer();
    for (var i = 0; i < 5; i++) {
      chars.write(alphabet[(bits >> (i * 5)) & 31]);
    }
    return 'KIVOO-${chars.toString()}';
  }

  /// Parses a code produced by [code]. Returns null when the code is
  /// malformed or describes an impossible challenge (empty layout, or
  /// a target ball that is not on the table).
  static PoolCreatorChallenge? tryParseCode(String raw) {
    final text = raw.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    if (!text.startsWith('KIVOO') || text.length != 10) return null;
    const alphabet = 'ABCDEFGHJKMNPQRSTVWXYZ0123456789';
    var bits = 0;
    for (var i = 0; i < 5; i++) {
      final idx = alphabet.indexOf(text[5 + i]);
      if (idx < 0) return null;
      bits |= idx << (i * 5);
    }
    final balls = <int>[
      for (var n = 1; n <= 15; n++)
        if (bits & (1 << (n - 1)) != 0) n,
    ];
    if (balls.isEmpty) return null;
    final target = ((bits >> 15) & 15) + 1;
    if (!balls.contains(target)) return null;
    final shotsIdx = (bits >> 19) & 3;
    final callPocket = ((bits >> 21) & 1) == 1;
    final timeIdx = (bits >> 22) & 3;
    return PoolCreatorChallenge(
      ballNumbers: balls,
      targetBall: target,
      shotsAllowed: shotOptions[shotsIdx],
      callPocket: callPocket,
      timeLimitSeconds: timeOptions[timeIdx],
    );
  }
}

/// How one local game is set up. Passed from the pool hub into the
/// local game screen; stage 3 will pass the same shape for an online
/// match (with the opponent kind swapped to network).
class PoolMatchConfig {
  const PoolMatchConfig({
    this.mode = PoolMatchMode.vsAi,
    this.difficulty = PoolDifficulty.normal,
    this.cueId = 'neon_shadow',
    this.callPocketAllShots = false,
    this.player1Name,
    this.player2Name = 'Player 2',
    this.entryFee = 0,
    this.quickFireSeconds = 60,
    this.creatorChallenge,
  });

  final PoolMatchMode mode;
  final PoolDifficulty difficulty;

  /// Selected cue id (see [kPoolCues]); visual only in stage 1.
  final String cueId;

  /// Event rule variant ("Call Pocket on All Shots"): EVERY shot must
  /// call a pocket, not just the 8-ball shot. Potting in a different
  /// pocket than the called one is a foul (a loss on the 8). Off by
  /// default — the 8-ball alone always requires a call.
  final bool callPocketAllShots;

  /// Pass n' Play: seat 0's display name (defaults to the signed-in
  /// player's name on the game screen when null).
  final String? player1Name;

  /// Pass n' Play: seat 1's display name (the friend on the same
  /// phone). Only used in [PoolMatchMode.passNPlay].
  final String player2Name;

  /// Entry fee in pool coins, paid from the pool wallet BEFORE the
  /// match starts (0 = free friendly game).
  ///
  /// Pass n' Play: BOTH seats stake [entryFee] (2 x fee leaves the
  /// shared wallet up front — one phone, one wallet) and the winner
  /// takes the whole pot (2 x fee back) at the end. Quitting
  /// mid-match forfeits the pot. Quick Fire: the fee is the price of
  /// the run; every ball potted pays 100 coins. Creator Mode: always
  /// 0 — you play your own challenge for free.
  final int entryFee;

  /// Quick Fire: the shootout clock in seconds (30 / 60 / 90).
  final int quickFireSeconds;

  /// Creator Mode: the challenge being played. Only used in
  /// [PoolMatchMode.creator].
  final PoolCreatorChallenge? creatorChallenge;

  bool get isPractice => mode == PoolMatchMode.practice;
  bool get isPassNPlay => mode == PoolMatchMode.passNPlay;
  bool get isQuickFire => mode == PoolMatchMode.quickFire;
  bool get isCreator => mode == PoolMatchMode.creator;

  /// The "Play No Guidelines" mode: no projected guideline, no ghost
  /// ring, cue stick still drawn.
  bool get isNoGuidelines => mode == PoolMatchMode.noGuidelines;

  /// Nine ball: a nine-ball rack and a nine-ball win condition.
  bool get isNineBall => mode == PoolMatchMode.nineBall;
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
    this.score = 0,
  });

  /// 0 = you, 1 = opponent, -1 = no winner (practice quit).
  final int winnerSeat;

  /// 'eight' | 'early-eight' | 'eight-foul' | 'eight-off-table' |
  /// 'opponent-left' | 'practice' | 'forfeit' | 'quick-fire-time' |
  /// 'creator-complete' | 'creator-failed' | 'creator-shots-out' |
  /// 'creator-time-up' | 'creator-wrong-pocket'.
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

  /// Arcade score (Quick Fire: balls potted + streak bonus; 0 for
  /// normal matches).
  final int score;

  /// True when seat 0 won. ONLY correct when the local player IS seat
  /// 0 (local vs-AI / practice / hotseat player 1). Online results
  /// must compare `winnerSeat` against the player's own seat instead
  /// (see PoolQueueMatchScreen) — using this getter on a queue/room
  /// result where the player is seat 1 would report a loss as a win.
  bool get youWon => winnerSeat == 0;
}

