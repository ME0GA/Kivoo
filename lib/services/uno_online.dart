import 'package:socket_io_client/socket_io_client.dart' as socket_io;

/// Thin wrapper around the socket events the server uses for UNO
/// (see Mega_Server/unoOnline.js). The screen owns the game; this only
/// sends and receives messages — the same split TileMatchOnline uses.
///
/// Server state is authoritative: the client never deals, draws or
/// validates. It renders [UnoServerState] and sends intents only
/// (sync / play / draw / leave / reaction / rematch). Each player sees
/// only their own hand; the turn, the order and the winner are stable
/// player keys (the verified Firebase uid, or the socket id for a guest).
class UnoOnline {
  UnoOnline({required this.roomCode, required this.socket});

  final String roomCode;
  final socket_io.Socket socket;

  void Function(UnoServerState state)? onState;
  void Function(String id, String name, String emoji)? onReaction;
  void Function(String roomCode)? onRematch;
  void Function(String message)? onError;

  static const List<String> _events = <String>[
    'unoState',
    'unoReaction',
    'unoRematch',
    'unoError',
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
    _on('unoState', (d) => onState?.call(UnoServerState.fromJson(_map(d))));
    _on('unoReaction', (d) {
      final m = _map(d);
      onReaction?.call(
        (m['id'] ?? '').toString(),
        (m['name'] ?? '').toString(),
        (m['emoji'] ?? '').toString(),
      );
    });
    _on(
      'unoRematch',
      (d) => onRematch?.call((_map(d)['roomCode'] ?? roomCode).toString()),
    );
    _on('unoError', (d) {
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
  void sync() => socket.emit('unoSync', {'roomCode': roomCode});

  void play(String cardId, {String? chosenColor}) {
    final payload = <String, dynamic>{
      'roomCode': roomCode,
      'cardId': cardId,
    };
    if (chosenColor != null) payload['chosenColor'] = chosenColor;
    socket.emit('unoPlay', payload);
  }

  void draw() => socket.emit('unoDraw', {'roomCode': roomCode});

  void leave() => socket.emit('unoLeave', {'roomCode': roomCode});

  void react(String emoji) =>
      socket.emit('unoReaction', {'roomCode': roomCode, 'emoji': emoji});

  void rematch() => socket.emit('unoRematch', {'roomCode': roomCode});
}

/// One server UNO state message, parsed once so the screen never reads raw
/// keys. Card maps keep the server shape ({id, color, value, chosenColor?}).
class UnoServerState {
  UnoServerState({
    required this.roomCode,
    required this.status,
    required this.playerOrder,
    required this.currentTurnUid,
    required this.direction,
    required this.currentColor,
    required this.currentValue,
    required this.topCard,
    required this.drawPileCount,
    required this.discardPile,
    required this.winnerUid,
    required this.players,
  });

  factory UnoServerState.fromJson(Map<String, dynamic> json) {
    final playersRaw = json['players'] is List
        ? (json['players'] as List).map(UnoOnline._map).toList()
        : <Map<String, dynamic>>[];
    final discardRaw = json['discardPile'] is List
        ? (json['discardPile'] as List).map(UnoOnline._map).toList()
        : <Map<String, dynamic>>[];
    return UnoServerState(
      roomCode: (json['roomCode'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      playerOrder: json['playerOrder'] is List
          ? (json['playerOrder'] as List).where((e) => e != null).map((e) => e.toString()).toList()
          : const <String>[],
      currentTurnUid: (json['currentTurnUid'] ?? '').toString(),
      direction: (json['direction'] as num?)?.toInt() ?? 1,
      currentColor: (json['currentColor'] ?? '').toString(),
      currentValue: (json['currentValue'] ?? '').toString(),
      topCard: UnoOnline._map(json['topCard']),
      drawPileCount: (json['drawPileCount'] as num?)?.toInt() ?? 0,
      discardPile: discardRaw,
      winnerUid: (json['winnerUid'] ?? '').toString(),
      players: playersRaw.map(UnoPlayerState.fromJson).toList(),
    );
  }

  final String roomCode;
  final String status;
  final List<String> playerOrder;
  final String currentTurnUid;
  final int direction;
  final String currentColor;
  final String currentValue;
  final Map<String, dynamic> topCard;
  final int drawPileCount;
  final List<Map<String, dynamic>> discardPile;
  final String winnerUid;
  final List<UnoPlayerState> players;

  /// The top card of the discard pile, falling back to the current colour
  /// and value when the pile is empty (same fallback the old Firestore
  /// screen used).
  Map<String, dynamic> get effectiveTopCard => discardPile.isNotEmpty
      ? discardPile.last
      : <String, dynamic>{'color': currentColor, 'value': currentValue};

  UnoPlayerState? playerByKey(String key) {
    for (final p in players) {
      if (p.key == key) return p;
    }
    return null;
  }
}

/// One seat in a server UNO state message. [hand] is only present for the
/// player the state was sent to; everyone else's hand is null and their
/// [cards] count is all the client ever sees.
class UnoPlayerState {
  UnoPlayerState({
    required this.key,
    required this.uid,
    required this.name,
    required this.gone,
    required this.cards,
    required this.hand,
  });

  factory UnoPlayerState.fromJson(Map<String, dynamic> json) {
    final handRaw = json['hand'] is List
        ? (json['hand'] as List).map(UnoOnline._map).toList()
        : null;
    return UnoPlayerState(
      key: (json['key'] ?? '').toString(),
      uid: (json['uid'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      gone: json['gone'] == true,
      cards: (json['cards'] as num?)?.toInt() ?? 0,
      hand: handRaw,
    );
  }

  final String key;
  final String uid;
  final String name;
  final bool gone;
  final int cards;
  final List<Map<String, dynamic>>? hand;
}
