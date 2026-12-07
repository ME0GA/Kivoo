import 'dart:math';

/// Pure game logic for غمزة (wink murder, pass-the-phone mode).
///
/// The rules are the ones the reference video plays by, with the four choices
/// the host confirmed:
///  * 4 to 10 players; the killer count is capped by the table size and the
///    host picks anything from one up to the cap;
///  * every player learns their own role privately on one shared phone;
///  * the killer kills by winking: the winked player is out but stays at the
///    table, watching, not talking;
///  * two players who raised a hand together count to three and point at the
///    same time: point at a killer and that killer is out, point at an
///    innocent or at two different people and both accusers are out;
///
/// Everything here is deterministic and side-effect free apart from the game
/// state itself, so the whole mode can be tested without a widget tree.
/// A player's secret role.
enum GhamzaRole { innocent, killer }

/// How a game ended.
enum GhamzaOutcome {
  /// Every killer was caught.
  innocentsWin,

  /// Too few innocents are left to catch the killers.
  killersWin,
}

/// What the two accusers actually did.
enum GhamzaAccusationKind {
  /// Both pointed at a killer: that killer is out.
  caught,

  /// Both pointed at an innocent: both accusers are out.
  wrongTarget,

  /// They pointed at different people: both accusers are out.
  disagreement,
}

/// One player in a غمزة round.
/// How a player left the game.
///
/// The end screen tells the truth with it: a killer caught by an accusation and
/// a killer thrown out with a wrong one are not the same story.
enum GhamzaExit {
  /// Winked by a killer.
  winked,

  /// Caught by an accusation both accusers aimed at them.
  caught,

  /// Thrown out with the other accuser by a wrong accusation.
  thrownOut,
}

class GhamzaPlayer {
  GhamzaPlayer({required this.id, required this.name});

  /// Stable id used by the UI and by the accusation calls ('p0', 'p1', ...).
  final String id;

  /// The name the players typed in the setup screen.
  final String name;

  /// The secret role. Set once by [GhamzaGame.deal].
  GhamzaRole role = GhamzaRole.innocent;

  /// True once the player has been winked (or thrown out by an accusation).
  /// An out player stays at the table: they watch, they do not talk.
  bool isOut = false;

  /// How they left, or null while they are still in.
  GhamzaExit? exit;

  bool get isKiller => role == GhamzaRole.killer;

  bool get isAlive => !isOut;
}

/// The result of one accusation, for the round screen to show.
class GhamzaAccusation {
  const GhamzaAccusation({
    required this.kind,
    required this.firstTargetId,
    required this.secondTargetId,
    required this.outIds,
  });

  final GhamzaAccusationKind kind;

  /// Who the first accuser pointed at.
  final String firstTargetId;

  /// Who the second accuser pointed at.
  final String secondTargetId;

  /// Everyone this accusation took out of the game, in order.
  final List<String> outIds;

  bool get isCaught => kind == GhamzaAccusationKind.caught;
}

/// One غمزة game: the players, their roles, who is out and how it ended.
class GhamzaGame {
  GhamzaGame._(this.players);

  /// Every player, in seat order. The order never changes during a game, so
  /// the table on the round screen keeps the same seats all round.
  final List<GhamzaPlayer> players;

  /// Null while the game is still running.
  GhamzaOutcome? outcome;

  /// Ids in the order they left the game, so the round screen can undo a
  /// mistap.
  final List<String> _outOrder = <String>[];

  /// Four is the smallest table where an accusation has two people who are not
  /// the accused; ten is what still fits round one phone.
  static const int minPlayers = 4;
  static const int maxPlayers = 10;

  /// The most killers a table of [players] can hold.
  ///
  /// 4-5 players: 1, 6-8: 2, 9-10: 3. The host still picks the real number,
  /// anywhere from one up to this cap.
  static int maxKillersFor(int players) {
    if (players <= 5) return 1;
    if (players <= 8) return 2;
    return 3;
  }

  /// Deal a fresh game.
  ///
  /// Throws [ArgumentError] when the names are fewer than [minPlayers], more
  /// than [maxPlayers], blank, or duplicated (names are what the round screen
  /// shows, so two players called the same thing would be unplayable), or when
  /// [killerCount] is outside 1..[maxKillersFor].
  factory GhamzaGame.deal({
    required List<String> names,
    int killerCount = 1,
    Random? random,
  }) {
    final List<String> cleaned = names
        .map((String name) => name.trim())
        .toList(growable: false);
    if (cleaned.length < minPlayers || cleaned.length > maxPlayers) {
      throw ArgumentError.value(
        cleaned.length,
        'names',
        'غمزة needs between $minPlayers and $maxPlayers players',
      );
    }
    if (cleaned.any((String name) => name.isEmpty)) {
      throw ArgumentError.value(names, 'names', 'player names cannot be blank');
    }
    final Set<String> seen = <String>{};
    for (final String name in cleaned) {
      if (!seen.add(name.toLowerCase())) {
        throw ArgumentError.value(names, 'names', 'player names must be unique');
      }
    }
    final int cap = maxKillersFor(cleaned.length);
    if (killerCount < 1 || killerCount > cap) {
      throw ArgumentError.value(
        killerCount,
        'killerCount',
        'a table of ${cleaned.length} can deal 1 to $cap killers',
      );
    }

    final List<GhamzaPlayer> players = <GhamzaPlayer>[
      for (int i = 0; i < cleaned.length; i++)
        GhamzaPlayer(id: 'p$i', name: cleaned[i]),
    ];
    final Random rng = random ?? Random();
    final List<int> seats = List<int>.generate(players.length, (int i) => i)
      ..shuffle(rng);
    for (int i = 0; i < killerCount; i++) {
      players[seats[i]].role = GhamzaRole.killer;
    }
    return GhamzaGame._(players);
  }

  /// The killers of this round, in seat order.
  List<GhamzaPlayer> get killers =>
      players.where((GhamzaPlayer p) => p.isKiller).toList(growable: false);

  /// The first killer. Every round has at least one.
  GhamzaPlayer get killer => killers.first;

  /// Players still in the game, in seat order.
  List<GhamzaPlayer> get alivePlayers =>
      players.where((GhamzaPlayer p) => p.isAlive).toList(growable: false);

  /// Players the killer can still wink at, in seat order.
  ///
  /// A killer does the winking, so a killer is never the winked player: the
  /// round screen offers only these names and [wink] refuses the rest.
  List<GhamzaPlayer> get winkablePlayers => players
      .where((GhamzaPlayer p) => p.isAlive && !p.isKiller)
      .toList(growable: false);

  /// Killers who were caught by a correct accusation, in seat order.
  List<GhamzaPlayer> get caughtKillers => killers
      .where((GhamzaPlayer p) => p.exit == GhamzaExit.caught)
      .toList(growable: false);

  /// Killers who went out with a wrong accusation, in seat order.
  List<GhamzaPlayer> get thrownOutKillers => killers
      .where((GhamzaPlayer p) => p.exit == GhamzaExit.thrownOut)
      .toList(growable: false);

  /// Players who are already out, in seat order.
  List<GhamzaPlayer> get outPlayers =>
      players.where((GhamzaPlayer p) => !p.isAlive).toList(growable: false);

  int get aliveInnocents =>
      alivePlayers.where((GhamzaPlayer p) => !p.isKiller).length;

  int get aliveKillers =>
      alivePlayers.where((GhamzaPlayer p) => p.isKiller).length;

  bool get isOver => outcome != null;

  /// True when a mistap can be undone.
  bool get canUndo =>
      _outOrder.isNotEmpty && outcome != GhamzaOutcome.innocentsWin;

  GhamzaPlayer? playerById(String id) {
    for (final GhamzaPlayer player in players) {
      if (player.id == id) return player;
    }
    return null;
  }

  /// The killer winked at [id]: that player is out of the game.
  ///
  /// Returns false when the game is over, that player is already out, or that
  /// player is a killer: killers do the winking, they are never the winked.
  bool wink(String id) {
    if (isOver) return false;
    final GhamzaPlayer? player = playerById(id);
    if (player == null || !player.isAlive || player.isKiller) return false;
    player.isOut = true;
    player.exit = GhamzaExit.winked;
    _outOrder.add(player.id);
    _settle();
    return true;
  }

  /// The two accusers pointed at the same time.
  ///
  /// [firstTargetId] and [secondTargetId] are what each of them pointed at.
  /// Throws [ArgumentError] when an accuser is not alive, when the two
  /// accusers are the same person, or when a target is not in the game, and
  /// [StateError] when the game is already over.
  GhamzaAccusation accuse({
    required String firstAccuserId,
    required String secondAccuserId,
    required String firstTargetId,
    required String secondTargetId,
  }) {
    if (isOver) {
      throw StateError('the game is already over');
    }
    if (firstAccuserId == secondAccuserId) {
      throw ArgumentError.value(
        firstAccuserId,
        'secondAccuserId',
        'an accusation needs two different players',
      );
    }
    final GhamzaPlayer? first = playerById(firstAccuserId);
    final GhamzaPlayer? second = playerById(secondAccuserId);
    if (first == null || !first.isAlive) {
      throw ArgumentError.value(
        firstAccuserId,
        'firstAccuserId',
        'accuser is not in the game',
      );
    }
    if (second == null || !second.isAlive) {
      throw ArgumentError.value(
        secondAccuserId,
        'secondAccuserId',
        'accuser is not in the game',
      );
    }
    if (firstTargetId != secondTargetId) {
      return _throwBothOut(
        kind: GhamzaAccusationKind.disagreement,
        firstAccuserId: firstAccuserId,
        secondAccuserId: secondAccuserId,
        firstTargetId: firstTargetId,
        secondTargetId: secondTargetId,
      );
    }

    final GhamzaPlayer? target = playerById(firstTargetId);
    if (target == null || !target.isAlive) {
      throw ArgumentError.value(
        firstTargetId,
        'firstTargetId',
        'target is not in the game',
      );
    }
    if (target.isKiller) {
      target.isOut = true;
      target.exit = GhamzaExit.caught;
      _outOrder.add(target.id);
      _settle();
      return GhamzaAccusation(
        kind: GhamzaAccusationKind.caught,
        firstTargetId: firstTargetId,
        secondTargetId: secondTargetId,
        outIds: <String>[target.id],
      );
    }
    return _throwBothOut(
      kind: GhamzaAccusationKind.wrongTarget,
      firstAccuserId: firstAccuserId,
      secondAccuserId: secondAccuserId,
      firstTargetId: firstTargetId,
      secondTargetId: secondTargetId,
    );
  }

  GhamzaAccusation _throwBothOut({
    required GhamzaAccusationKind kind,
    required String firstAccuserId,
    required String secondAccuserId,
    required String firstTargetId,
    required String secondTargetId,
  }) {
    final List<String> outIds = <String>[firstAccuserId, secondAccuserId];
    for (final String id in outIds) {
      final GhamzaPlayer? player = playerById(id);
      player?.isOut = true;
      player?.exit = GhamzaExit.thrownOut;
      _outOrder.add(id);
    }
    _settle();
    return GhamzaAccusation(
      kind: kind,
      firstTargetId: firstTargetId,
      secondTargetId: secondTargetId,
      outIds: outIds,
    );
  }

  /// Put the last player who left back into the game (a mistap fix).
  ///
  /// Returns the id that came back, or null when there is nothing to undo.
  String? undoLast() {
    if (_outOrder.isEmpty) return null;
    final String id = _outOrder.removeLast();
    final GhamzaPlayer? player = playerById(id);
    if (player == null) return null;
    player.isOut = false;
    player.exit = null;
    outcome = null;
    _settle();
    return id;
  }

  /// Same players, same killer count, new roles.
  GhamzaGame redeal({Random? random}) => GhamzaGame.deal(
    names: players.map((GhamzaPlayer p) => p.name).toList(growable: false),
    killerCount: killers.length,
    random: random,
  );

  /// Recompute [outcome] from the current table.
  ///
  /// Every killer out is the innocents' win; once the innocents are no more
  /// than the killers still in play, the killers cannot be caught any more and
  /// they win.
  void _settle() {
    if (aliveKillers == 0) {
      outcome = GhamzaOutcome.innocentsWin;
      return;
    }
    if (aliveInnocents <= aliveKillers) {
      outcome = GhamzaOutcome.killersWin;
      return;
    }
    outcome = null;
  }
}
