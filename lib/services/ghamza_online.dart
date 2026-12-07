import 'package:socket_io_client/socket_io_client.dart' as socket_io;

/// The online killer-count table (approved in the Mojlis room, 2026-12-07).
///
/// The host picks the cap or the one below it only — never fewer, so a big
/// table never ends up with a single killer and a long, boring round:
/// 4-5 players: 1; 6-8: 2; 9-10: 3; 11-12: 4; 13-16: 5.
/// Pass-the-phone uses the same table (GhamzaGame.maxKillersFor).
int ghamzaOnlineMaxKillersFor(int players) {
  if (players <= 5) return 1;
  if (players <= 8) return 2;
  if (players <= 10) return 3;
  if (players <= 12) return 4;
  return 5;
}

/// The killer counts the host may pick for a table of [players]: the cap,
/// or the one below it. A one-killer table offers only [1].
List<int> ghamzaOnlineKillerChoices(int players) {
  final int cap = ghamzaOnlineMaxKillersFor(players);
  if (cap == 1) return <int>[1];
  return <int>[cap - 1, cap];
}

/// Thin wrapper around the socket events the server uses for Ghamza
/// (see Mega_Server/ghamzaOnline.js). The screen owns the game; this only
/// sends and receives messages — the same split UnoOnline uses.
///
/// Server state is authoritative: the client never deals, winks or
/// validates. It renders [GhamzaServerState] and sends intents only
/// (sync / wink / undo / accuseStart / accusePick / accuseCancel / leave /
/// rematch). Each player sees only their own role — and, as a killer, the
/// fellow killers' names — never anyone else's role, and never the other
/// accuser's target while an accusation is pending.
class GhamzaOnline {
  GhamzaOnline({required this.roomCode, required this.socket});

  final String roomCode;
  final socket_io.Socket socket;

  void Function(GhamzaServerState state)? onState;
  void Function(String roomCode)? onRematch;
  void Function(String message)? onError;

  static const List<String> _events = <String>[
    'ghamzaState',
    'ghamzaRematch',
    'ghamzaError',
  ];

  /// Handlers registered by [attach], keyed by event, so [detach] can pass
  /// the specific handler to off(): off(event) with no handler clears every
  /// listener for that event on the shared socket, including other screens'.
  final Map<String, void Function(dynamic)> _handlers =
      <String, void Function(dynamic)>{};

  static Map<String, dynamic> _map(dynamic d) =>
      d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};

  void _on(String event, void Function(dynamic) handler) {
    _handlers[event] = handler;
    socket.on(event, handler);
  }

  void attach() {
    _on(
      'ghamzaState',
      (d) => onState?.call(GhamzaServerState.fromJson(_map(d))),
    );
    _on(
      'ghamzaRematch',
      (d) => onRematch?.call((_map(d)['roomCode'] ?? roomCode).toString()),
    );
    _on('ghamzaError', (d) {
      final m = _map(d);
      onError?.call((m['message'] ?? '').toString());
    });
  }

  void detach() {
    for (final e in _events) {
      final handler = _handlers[e];
      if (handler != null) {
        socket.off(e, handler);
      } else {
        socket.off(e);
      }
    }
    _handlers.clear();
  }

  /// Asks the server for this room's state (also re-binds the seat to the
  /// current socket after a reconnect). Safe to call repeatedly.
  void sync() => socket.emit('ghamzaSync', {'roomCode': roomCode});

  /// "أنا خرجت": the winked player reports themself. Only the player's own
  /// seat can do this, and the server refuses it for a killer.
  void wink() => socket.emit('ghamzaWink', {'roomCode': roomCode});

  /// Undo a mistap on "أنا خرجت": only the just-winked player, only while
  /// the round is still running.
  void undo() => socket.emit('ghamzaUndo', {'roomCode': roomCode});

  /// Step 1 of an accusation: name the second accuser. The server pends
  /// the accusation and both accusers then pick a target each.
  void accuseStart(String coAccuserKey) => socket.emit('ghamzaAccuseStart', {
    'roomCode': roomCode,
    'coAccuserKey': coAccuserKey,
  });

  /// Step 2 of an accusation: pick the player I am pointing at.
  void accusePick(String targetKey) => socket.emit('ghamzaAccusePick', {
    'roomCode': roomCode,
    'targetKey': targetKey,
  });

  /// Call the pending accusation off before both picks are in.
  void accuseCancel() =>
      socket.emit('ghamzaAccuseCancel', {'roomCode': roomCode});

  void leave() => socket.emit('ghamzaLeave', {'roomCode': roomCode});

  void rematch() => socket.emit('ghamzaRematch', {'roomCode': roomCode});
}

/// One server Ghamza state message, parsed once so the screen never reads
/// raw keys.
class GhamzaServerState {
  GhamzaServerState({
    required this.roomCode,
    required this.status,
    required this.outcome,
    required this.killerCount,
    required this.roundLimitMinutes,
    required this.remainingMs,
    required this.playerOrder,
    required this.players,
    required this.aliveCount,
    required this.myRole,
    required this.fellowKillers,
    required this.killerNames,
    required this.caughtKillerNames,
    required this.thrownOutNames,
    required this.leftNames,
    required this.pendingAccusation,
    required this.lastEvent,
  });

  factory GhamzaServerState.fromJson(Map<String, dynamic> json) {
    final playersRaw = json['players'] is List
        ? (json['players'] as List).map(GhamzaOnline._map).toList()
        : <Map<String, dynamic>>[];
    List<String> strings(dynamic v) => v is List
        ? v.where((e) => e != null).map((e) => e.toString()).toList()
        : const <String>[];
    return GhamzaServerState(
      roomCode: (json['roomCode'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      outcome: (json['outcome'] ?? '').toString(),
      killerCount: (json['killerCount'] as num?)?.toInt() ?? 1,
      roundLimitMinutes: (json['roundLimitMinutes'] as num?)?.toInt(),
      remainingMs: (json['remainingMs'] as num?)?.toInt(),
      playerOrder: strings(json['playerOrder']),
      players: playersRaw.map(GhamzaOnlinePlayer.fromJson).toList(),
      aliveCount: (json['aliveCount'] as num?)?.toInt() ?? 0,
      myRole: (json['myRole'] ?? '').toString(),
      fellowKillers: strings(json['fellowKillers']),
      killerNames: strings(json['killerNames']),
      caughtKillerNames: strings(json['caughtKillerNames']),
      thrownOutNames: strings(json['thrownOutNames']),
      leftNames: strings(json['leftNames']),
      pendingAccusation: json['pendingAccusation'] is Map
          ? GhamzaPendingAccusation.fromJson(
              GhamzaOnline._map(json['pendingAccusation']),
            )
          : null,
      lastEvent: GhamzaOnline._map(json['lastEvent']),
    );
  }

  final String roomCode;
  final String status;
  final String outcome;
  final int killerCount;
  final int? roundLimitMinutes;
  final int? remainingMs;
  final List<String> playerOrder;
  final List<GhamzaOnlinePlayer> players;
  final int aliveCount;

  /// My own role ('killer' or 'innocent'), or '' when the server sent no
  /// role for this viewer (a seat that left).
  final String myRole;
  final List<String> fellowKillers;

  /// Only filled once the round is finished.
  final List<String> killerNames;
  final List<String> caughtKillerNames;
  final List<String> thrownOutNames;
  final List<String> leftNames;

  final GhamzaPendingAccusation? pendingAccusation;

  /// The last thing that happened ({id, type, ...}), so the screen can
  /// announce a fresh accusation result or a wink without re-reading the
  /// whole table.
  final Map<String, dynamic> lastEvent;

  bool get isPlaying => status == 'playing';
  bool get isFinished => status == 'finished';
  bool get isAbandoned => status == 'abandoned';
  bool get isOver => isFinished || isAbandoned;
  bool get isKiller => myRole == 'killer';
  bool get innocentsWon => outcome == 'innocentsWin';
  bool get killersWon => outcome == 'killersWin';
  bool get timeUp => outcome == 'timeUp';

  int get lastEventId => (lastEvent['id'] as num?)?.toInt() ?? 0;

  GhamzaOnlinePlayer? playerByKey(String key) {
    for (final p in players) {
      if (p.key == key) return p;
    }
    return null;
  }

  List<GhamzaOnlinePlayer> get alivePlayers =>
      players.where((p) => p.isAlive).toList(growable: false);

  List<GhamzaOnlinePlayer> get winkablePlayers =>
      players.where((p) => p.isAlive).toList(growable: false);
}

/// One seat in a server Ghamza state message. There is no role field here
/// on purpose: roles are private and only ever arrive as [GhamzaServerState.myRole]
/// for the viewer themself (and as [GhamzaServerState.killerNames] once the
/// round is finished).
class GhamzaOnlinePlayer {
  GhamzaOnlinePlayer({
    required this.key,
    required this.uid,
    required this.name,
    required this.gone,
    required this.isOut,
    required this.exit,
  });

  factory GhamzaOnlinePlayer.fromJson(Map<String, dynamic> json) {
    return GhamzaOnlinePlayer(
      key: (json['key'] ?? '').toString(),
      uid: (json['uid'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      gone: json['gone'] == true,
      isOut: json['isOut'] == true,
      exit: (json['exit'] ?? '').toString(),
    );
  }

  final String key;
  final String uid;
  final String name;
  final bool gone;
  final bool isOut;

  /// How this player left: 'winked', 'caught', 'thrownOut', 'left', or ''
  /// while still in.
  final String exit;

  bool get isAlive => !isOut && !gone;
}

/// A pending two-accuser vote. The targets stay secret until the server
/// resolves: each accuser sees only whether the other has picked, and
/// their own pick ([myPick]).
class GhamzaPendingAccusation {
  GhamzaPendingAccusation({
    required this.firstAccuserKey,
    required this.secondAccuserKey,
    required this.firstAccuserName,
    required this.secondAccuserName,
    required this.firstPicked,
    required this.secondPicked,
    required this.myPick,
    required this.expiresAtMs,
  });

  factory GhamzaPendingAccusation.fromJson(Map<String, dynamic> json) {
    return GhamzaPendingAccusation(
      firstAccuserKey: (json['firstAccuserKey'] ?? '').toString(),
      secondAccuserKey: (json['secondAccuserKey'] ?? '').toString(),
      firstAccuserName: (json['firstAccuserName'] ?? '').toString(),
      secondAccuserName: (json['secondAccuserName'] ?? '').toString(),
      firstPicked: json['firstPicked'] == true,
      secondPicked: json['secondPicked'] == true,
      myPick: (json['myPick'] ?? '').toString(),
      expiresAtMs: (json['expiresAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  final String firstAccuserKey;
  final String secondAccuserKey;
  final String firstAccuserName;
  final String secondAccuserName;
  final bool firstPicked;
  final bool secondPicked;

  /// The target key I picked, or '' when I have not picked yet (or I am
  /// not one of the accusers).
  final String myPick;
  final int expiresAtMs;

  bool involves(String key) =>
      key == firstAccuserKey || key == secondAccuserKey;

  bool hasPicked(String key) => key == firstAccuserKey
      ? firstPicked
      : key == secondAccuserKey
      ? secondPicked
      : false;
}
