import 'package:socket_io_client/socket_io_client.dart' as socket_io;

import '../domino/domino_engine.dart';

/// Thin wrapper around the socket events the server uses for Domino
/// (see Mega_Server/partyGames.js). The screen owns the game; this only
/// sends and receives messages — the same split UnoOnline uses.
///
/// Server state is authoritative: the client never deals, validates or
/// decides. It renders [DominoServerState] and sends intents only
/// (sync / play / pass / leave). Each player sees only their own hand;
/// everyone else's hand is absent and only their tile count is shown.
class DominoOnline {
  DominoOnline({required this.roomCode, required this.socket});

  final String roomCode;
  final socket_io.Socket socket;

  void Function(DominoServerState state)? onState;
  void Function(String message)? onError;

  static const List<String> _events = <String>[
    'dominoState',
    'dominoError',
  ];

  /// Handlers registered by [attach], keyed by event, so [detach] can pass
  /// the specific handler to off(): off(event) with no handler clears every
  /// listener for that event on the shared socket, including other screens'.
  final Map<String, void Function(dynamic)> _handlers =
      <String, void Function(dynamic)>{};

  static Map<String, dynamic> _map(dynamic d) =>
      d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};

  static List<List<int>> _tileList(dynamic d) {
    if (d is! List) return const <List<int>>[];
    final out = <List<int>>[];
    for (final raw in d) {
      if (raw is List && raw.length == 2) {
        out.add(<int>[
          (raw[0] as num?)?.toInt() ?? 0,
          (raw[1] as num?)?.toInt() ?? 0,
        ]);
      }
    }
    return out;
  }

  void _on(String event, void Function(dynamic) handler) {
    _handlers[event] = handler;
    socket.on(event, handler);
  }

  void attach() {
    _on(
      'dominoState',
      (d) => onState?.call(DominoServerState.fromJson(_map(d))),
    );
    _on('dominoError', (d) {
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
  void sync() => socket.emit('dominoSync', {'roomCode': roomCode});

  void play(DominoTile tile, String end) => socket.emit('dominoPlay', {
    'roomCode': roomCode,
    'tile': tile.toList(),
    'end': end,
  });

  void pass() => socket.emit('dominoPass', {'roomCode': roomCode});

  void leave() => socket.emit('dominoLeave', {'roomCode': roomCode});
}

/// One server Domino state message, parsed once so the screen never reads
/// raw keys.
class DominoServerState {
  DominoServerState({
    required this.roomCode,
    required this.gameId,
    required this.players,
    required this.boardTiles,
    required this.left,
    required this.right,
    required this.turn,
    required this.passes,
    required this.legal,
    required this.result,
    required this.lastEvent,
  });

  factory DominoServerState.fromJson(Map<String, dynamic> json) {
    final playersRaw = json['players'] is List
        ? (json['players'] as List).map(DominoOnline._map).toList()
        : <Map<String, dynamic>>[];
    final boardRaw = DominoOnline._map(json['board']);
    final boardTiles = DominoOnline._tileList(boardRaw['tiles']);
    return DominoServerState(
      roomCode: (json['roomCode'] ?? '').toString(),
      gameId: (json['gameId'] ?? '').toString(),
      players: playersRaw.map(DominoPlayerState.fromJson).toList(),
      boardTiles: boardTiles,
      left: (boardRaw['left'] as num?)?.toInt() ?? 0,
      right: (boardRaw['right'] as num?)?.toInt() ?? 0,
      turn: (json['turn'] as num?)?.toInt() ?? 0,
      passes: (json['passes'] as num?)?.toInt() ?? 0,
      legal: json['legal'] is List
          ? (json['legal'] as List)
                .map((e) => (e as num?)?.toInt() ?? -1)
                .where((e) => e >= 0)
                .toList()
          : const <int>[],
      result: DominoOnline._map(json['result']),
      lastEvent: DominoOnline._map(json['lastEvent']),
    );
  }

  final String roomCode;
  final String gameId;

  /// Seats in play order. Only my own entry carries [DominoPlayerState.hand].
  final List<DominoPlayerState> players;

  /// Board tiles in order, left end first, each already oriented so the
  /// touching values face the board.
  final List<List<int>> boardTiles;
  final int left;
  final int right;
  final int turn;
  final int passes;

  /// Indices into my hand that fit an open end (only when it is my turn).
  final List<int> legal;
  final Map<String, dynamic> result;
  final Map<String, dynamic> lastEvent;

  bool get isFinished => result.isNotEmpty;

  int? get winnerSeat =>
      result['winner'] is num ? (result['winner'] as num).toInt() : null;

  String get reason => (result['reason'] ?? '').toString();

  /// My hand, from the player entry that carries one.
  List<DominoTile> get myHand {
    for (final p in players) {
      if (p.hand != null) return p.hand!;
    }
    return const <DominoTile>[];
  }
}

/// One seat in a server Domino state message. [hand] is only present for
/// the player the state was sent to; everyone else's hand is null and
/// their [tiles] count is all the client ever sees.
class DominoPlayerState {
  DominoPlayerState({
    required this.id,
    required this.uid,
    required this.name,
    required this.color,
    required this.gone,
    required this.tiles,
    required this.hand,
  });

  factory DominoPlayerState.fromJson(Map<String, dynamic> json) {
    final handRaw = json['hand'] is List
        ? DominoOnline._tileList(json['hand'])
        : null;
    return DominoPlayerState(
      id: (json['id'] ?? '').toString(),
      uid: (json['uid'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      color: (json['color'] as num?)?.toInt() ?? 0,
      gone: json['gone'] == true,
      tiles: (json['tiles'] as num?)?.toInt() ?? 0,
      hand: handRaw?.map(DominoTile.fromList).toList(),
    );
  }

  final String id;
  final String uid;
  final String name;
  final int color;
  final bool gone;

  /// Tiles left in this player's hand.
  final int tiles;

  /// My own hand, or null for every other seat.
  final List<DominoTile>? hand;
}
