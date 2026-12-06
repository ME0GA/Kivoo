import 'package:socket_io_client/socket_io_client.dart' as socket_io;

import '../jackaroo/jackaroo_engine.dart';

/// Thin wrapper around the socket events the server uses for Jackaroo
/// (see Mega_Server/partyGames.js). The screen owns the game; this only
/// sends and receives messages — the same split DominoOnline uses.
///
/// Server state is authoritative: the client never deals, validates or
/// decides. It renders [JackarooServerState] and sends intents only
/// (sync / play / pass / leave). Each player sees only their own hand;
/// everyone else's hand is absent and only their marble counts are shown.
/// Marble positions are public: every seat's progress is in the state.
class JackarooOnline {
  JackarooOnline({required this.roomCode, required this.socket});

  final String roomCode;
  final socket_io.Socket socket;

  void Function(JackarooServerState state)? onState;
  void Function(String message)? onError;

  static const List<String> _events = <String>[
    'jackarooState',
    'jackarooError',
  ];

  /// Handlers registered by [attach], keyed by event, so [detach] can pass
  /// the specific handler to off(): off(event) with no handler clears every
  /// listener for that event on the shared socket, including other screens'.
  final Map<String, void Function(dynamic)> _handlers =
      <String, void Function(dynamic)>{};

  static Map<String, dynamic> _map(dynamic d) =>
      d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};

  static List<int> _intList(dynamic d) {
    if (d is! List) return const <int>[];
    return d.map((e) => (e as num?)?.toInt() ?? 0).toList();
  }

  static List<List<int>> _intMatrix(dynamic d) {
    if (d is! List) return const <List<int>>[];
    return d.map(_intList).toList();
  }

  void _on(String event, void Function(dynamic) handler) {
    _handlers[event] = handler;
    socket.on(event, handler);
  }

  void attach() {
    _on(
      'jackarooState',
      (d) => onState?.call(JackarooServerState.fromJson(_map(d))),
    );
    _on('jackarooError', (d) {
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
  void sync() => socket.emit('jackarooSync', {'roomCode': roomCode});

  void play(String cardId, JackarooMove move) => socket.emit('jackarooPlay', {
    'roomCode': roomCode,
    'cardId': cardId,
    'action': move.toAction(),
  });

  void pass() => socket.emit('jackarooPass', {'roomCode': roomCode});

  void leave() => socket.emit('jackarooLeave', {'roomCode': roomCode});
}

/// One server Jackaroo state message, parsed once so the screen never reads
/// raw keys.
class JackarooServerState {
  JackarooServerState({
    required this.roomCode,
    required this.gameId,
    required this.players,
    required this.marbles,
    required this.die,
    required this.turn,
    required this.legal,
    required this.result,
    required this.lastEvent,
  });

  factory JackarooServerState.fromJson(Map<String, dynamic> json) {
    final playersRaw = json['players'] is List
        ? (json['players'] as List).map(JackarooOnline._map).toList()
        : <Map<String, dynamic>>[];
    return JackarooServerState(
      roomCode: (json['roomCode'] ?? '').toString(),
      gameId: (json['gameId'] ?? '').toString(),
      players: playersRaw.map(JackarooPlayerState.fromJson).toList(),
      marbles: JackarooOnline._intMatrix(json['marbles']),
      die: (json['die'] as num?)?.toInt() ?? 0,
      turn: (json['turn'] as num?)?.toInt() ?? 0,
      legal: json['legal'] is List
          ? (json['legal'] as List)
                .map((e) => (e as num?)?.toInt() ?? -1)
                .where((e) => e >= 0)
                .toList()
          : const <int>[],
      result: JackarooOnline._map(json['result']),
      lastEvent: JackarooOnline._map(json['lastEvent']),
    );
  }

  final String roomCode;
  final String gameId;

  /// Seats in play order. Only my own entry carries
  /// [JackarooPlayerState.hand].
  final List<JackarooPlayerState> players;

  /// Progress per seat per marble (-2 removed, -1 base, 0..50 ring,
  /// 51..55 home stretch, 56 finished). Public — everyone sees it.
  final List<List<int>> marbles;

  /// The server-rolled die for the current turn (1-6, 0 when finished).
  final int die;
  final int turn;

  /// Indices into my hand that have at least one legal play (only when
  /// it is my turn).
  final List<int> legal;
  final Map<String, dynamic> result;
  final Map<String, dynamic> lastEvent;

  bool get isFinished => result.isNotEmpty;

  int? get winnerTeam =>
      result['winnerTeam'] is num
          ? (result['winnerTeam'] as num).toInt()
          : null;

  List<int> get winnerSeats =>
      result['winnerSeats'] is List
          ? (result['winnerSeats'] as List)
                .map((e) => (e as num?)?.toInt() ?? -1)
                .where((e) => e >= 0)
                .toList()
          : const <int>[];

  String get reason => (result['reason'] ?? '').toString();

  /// My hand, from the player entry that carries one.
  List<JackarooCard> get myHand {
    for (final p in players) {
      if (p.hand != null) return p.hand!;
    }
    return const <JackarooCard>[];
  }
}

/// One seat in a server Jackaroo state message. [hand] is only present
/// for the player the state was sent to; everyone else's hand is null
/// and their marble counts are all the client ever sees.
class JackarooPlayerState {
  JackarooPlayerState({
    required this.id,
    required this.uid,
    required this.name,
    required this.color,
    required this.gone,
    required this.team,
    required this.base,
    required this.home,
    required this.finished,
    required this.hand,
  });

  factory JackarooPlayerState.fromJson(Map<String, dynamic> json) {
    final handRaw = json['hand'] is List
        ? (json['hand'] as List).where((e) => e != null).map((e) => e.toString()).toList()
        : null;
    return JackarooPlayerState(
      id: (json['id'] ?? '').toString(),
      uid: (json['uid'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      color: (json['color'] as num?)?.toInt() ?? 0,
      gone: json['gone'] == true,
      team: (json['team'] as num?)?.toInt() ?? 0,
      base: (json['base'] as num?)?.toInt() ?? 0,
      home: (json['home'] as num?)?.toInt() ?? 0,
      finished: (json['finished'] as num?)?.toInt() ?? 0,
      hand: handRaw?.map(JackarooCard.fromId).toList(),
    );
  }

  final String id;
  final String uid;
  final String name;
  final int color;
  final bool gone;

  /// Team 0 (seats 0&2) or team 1 (seats 1&3).
  final int team;

  /// Marbles in base / in the home stretch / finished.
  final int base;
  final int home;
  final int finished;

  /// My own hand, or null for every other seat.
  final List<JackarooCard>? hand;
}
