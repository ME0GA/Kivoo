import 'package:socket_io_client/socket_io_client.dart' as socket_io;

import '../backgammon/backgammon_engine.dart';

/// Thin wrapper around the socket events the server uses for Backgammon
/// (see Mega_Server/partyGames.js). The screen owns the game; this only
/// sends and receives messages — the same split DominoOnline uses.
///
/// Server state is authoritative: the client never rolls, validates or
/// decides. It renders [BackgammonServerState] and sends intents only
/// (sync / roll / move / double / double response / leave). Backgammon
/// has no private information — every checker is public — so the server
/// broadcasts one state to the whole room.
class BackgammonOnline {
  BackgammonOnline({required this.roomCode, required this.socket});

  final String roomCode;
  final socket_io.Socket socket;

  void Function(BackgammonServerState state)? onState;
  void Function(String message)? onError;

  static const List<String> _events = <String>[
    'backgammonState',
    'backgammonError',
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

  /// A [bar]/[off] pair, always exactly two entries.
  static List<int> _intPair(dynamic d) {
    final list = _intList(d);
    if (list.length >= 2) return list.sublist(0, 2);
    return <int>[...list, 0, 0].sublist(0, 2);
  }

  void _on(String event, void Function(dynamic) handler) {
    _handlers[event] = handler;
    socket.on(event, handler);
  }

  void attach() {
    _on(
      'backgammonState',
      (d) => onState?.call(BackgammonServerState.fromJson(_map(d))),
    );
    _on('backgammonError', (d) {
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
  void sync() => socket.emit('backgammonSync', {'roomCode': roomCode});

  void roll() => socket.emit('backgammonRoll', {'roomCode': roomCode});

  void move({required String from, required String to}) =>
      socket.emit('backgammonMove', {
        'roomCode': roomCode,
        'from': from,
        'to': to,
      });

  void double() => socket.emit('backgammonDouble', {'roomCode': roomCode});

  void doubleResponse(bool accept) => socket.emit(
    'backgammonDoubleResponse',
    {'roomCode': roomCode, 'accept': accept},
  );

  void leave() => socket.emit('backgammonLeave', {'roomCode': roomCode});
}

/// One server Backgammon state message, parsed once so the screen never
/// reads raw keys.
class BackgammonServerState {
  BackgammonServerState({
    required this.roomCode,
    required this.gameId,
    required this.players,
    required this.board,
    required this.turn,
    required this.dice,
    required this.remaining,
    required this.phase,
    required this.cubeValue,
    required this.cubeOwner,
    required this.doublePending,
    required this.hasRolled,
    required this.result,
    required this.lastEvent,
    required this.ply,
  });

  factory BackgammonServerState.fromJson(Map<String, dynamic> json) {
    final playersRaw = json['players'] is List
        ? (json['players'] as List).map(BackgammonOnline._map).toList()
        : <Map<String, dynamic>>[];
    final pointsRaw = json['points'] is List
        ? (json['points'] as List).map(BackgammonOnline._map).toList()
        : <Map<String, dynamic>>[];
    final owner = List<int>.filled(backgammonPointCount, -1);
    final count = List<int>.filled(backgammonPointCount, 0);
    for (var i = 0; i < pointsRaw.length && i < backgammonPointCount; i++) {
      final p = pointsRaw[i];
      owner[i] = (p['owner'] as num?)?.toInt() ?? -1;
      count[i] = (p['count'] as num?)?.toInt() ?? 0;
    }
    final cubeRaw = BackgammonOnline._map(json['cube']);
    return BackgammonServerState(
      roomCode: (json['roomCode'] ?? '').toString(),
      gameId: (json['gameId'] ?? '').toString(),
      players: playersRaw.map(BackgammonPlayerState.fromJson).toList(),
      board: BackgammonBoard(
        owner: owner,
        count: count,
        bar: BackgammonOnline._intPair(json['bar']),
        off: BackgammonOnline._intPair(json['off']),
      ),
      turn: (json['turn'] as num?)?.toInt() ?? 0,
      dice: BackgammonOnline._intList(json['dice']),
      remaining: BackgammonOnline._intList(json['remaining']),
      phase: (json['phase'] ?? '').toString(),
      cubeValue: (cubeRaw['value'] as num?)?.toInt() ?? 1,
      cubeOwner: (cubeRaw['owner'] as num?)?.toInt() ?? -1,
      doublePending: (json['doublePending'] as num?)?.toInt() ?? -1,
      hasRolled: json['hasRolled'] == true,
      result: BackgammonOnline._map(json['result']),
      lastEvent: BackgammonOnline._map(json['lastEvent']),
      ply: (json['ply'] as num?)?.toInt() ?? 0,
    );
  }

  final String roomCode;
  final String gameId;

  /// Seats in play order (seat 0 = White, moves 24 -> 1; seat 1 = Black,
  /// moves 1 -> 24).
  final List<BackgammonPlayerState> players;

  /// The board: points 1..24, the bar and the borne-off trays.
  final BackgammonBoard board;
  final int turn;

  /// The two dice rolled this turn ([0, 0] before rolling).
  final List<int> dice;

  /// Dice values still to play (four entries on doubles).
  final List<int> remaining;
  final String phase;

  /// Doubling cube: value 1..64, owner -1 (nobody) or a seat.
  final int cubeValue;
  final int cubeOwner;

  /// Seat that offered a double and waits for an answer, or -1.
  final int doublePending;
  final bool hasRolled;
  final Map<String, dynamic> result;
  final Map<String, dynamic> lastEvent;
  final int ply;

  bool get isFinished => result.isNotEmpty;

  int? get winnerSeat =>
      result['winner'] is num ? (result['winner'] as num).toInt() : null;

  String get resultType => (result['type'] ?? '').toString();

  int get resultPoints => (result['points'] as num?)?.toInt() ?? 0;

  /// Legal moves for [seat] with the dice left, computed locally for
  /// display only — the server re-validates every move.
  List<BackgammonMove> legalMovesFor(int seat) =>
      backgammonLegalMoves(board, seat, remaining);
}

/// One seat in a server Backgammon state message.
class BackgammonPlayerState {
  BackgammonPlayerState({
    required this.id,
    required this.uid,
    required this.name,
    required this.color,
    required this.gone,
  });

  factory BackgammonPlayerState.fromJson(Map<String, dynamic> json) {
    return BackgammonPlayerState(
      id: (json['id'] ?? '').toString(),
      uid: (json['uid'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      color: (json['color'] as num?)?.toInt() ?? 0,
      gone: json['gone'] == true,
    );
  }

  final String id;
  final String uid;
  final String name;
  final int color;
  final bool gone;
}
