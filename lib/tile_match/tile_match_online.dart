import 'package:socket_io_client/socket_io_client.dart' as socket_io;

/// Thin wrapper around the socket events the server uses for the Tile Match
/// race (see Mega_Server/tileMatchOnline.js). The screen owns the game; this
/// only sends and receives messages.
class TileMatchOnline {
  TileMatchOnline({required this.roomCode, required this.socket});

  final String roomCode;
  final socket_io.Socket socket;

  void Function(Map<String, dynamic> data)? onInit;
  void Function(Map<String, dynamic> data)? onGo;
  void Function(Map<String, dynamic> data)? onReadyCount;
  void Function(String id, double progress)? onProgress;
  /// The whole tileMatchProgress message: it also carries the sender's side
  /// and both teams' scores, so the screen can fill the team HUD from it.
  void Function(Map<String, dynamic> data)? onProgressData;
  void Function(Map<String, dynamic> data)? onPlayerDone;
  void Function(Map<String, dynamic> data)? onWinner;
  void Function(List<Map<String, dynamic>> ranks)? onResult;
  /// The whole tileMatchResult message, so the screen can read fields that
  /// ride along with the ranks (for example whether a rematch is supported).
  void Function(Map<String, dynamic> data)? onResultData;
  void Function(String id, Map<String, dynamic>? snap)? onSnap;
  void Function(String message)? onError;
  void Function(Map<String, dynamic> data)? onLobby;
  void Function(Map<String, dynamic> data)? onEmote;
  void Function(Map<String, dynamic> data)? onStart;
  /// Room-wide notices: a player left the room, or the host moved on to the
  /// next player in join order.
  void Function(Map<String, dynamic> data)? onNotice;
  /// The team order cards, server-owned: one card per side, the same on every
  /// phone of that side.
  void Function(Map<String, dynamic> data)? onOrder;
  /// A side finished its card (the reward is already paid locally).
  void Function(Map<String, dynamic> data)? onOrderComplete;
  /// A help handed to a teammate: relayed so both sides see it.
  void Function(Map<String, dynamic> data)? onGift;
  /// A teammate's box deposit brought an out player back in.
  void Function(Map<String, dynamic> data)? onResume;
  /// A player's state changed mid-race (for example: back in after a gift).
  void Function(Map<String, dynamic> data)? onPlayerState;

  static const List<String> _events = <String>[
    'tileMatchLobby',
    'tileMatchStart',
    'tileMatchEmote',
    'tileMatchNotice',
    'tileMatchInit',
    'tileMatchGo',
    'tileMatchReadyCount',
    'tileMatchProgress',
    'tileMatchPlayerDone',
    'tileMatchWinner',
    'tileMatchResult',
    'tileMatchSnap',
    'tileMatchError',
    'tileMatchOrder',
    'tileMatchOrderComplete',
    'tileMatchGift',
    'tileMatchResume',
    'tileMatchPlayerState',
  ];

  static Map<String, dynamic> _map(dynamic d) =>
      d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};

  /// Handlers registered by [attach], keyed by event, so [detach] can pass
  /// the specific handler to off(): off(event) with no handler clears every
  /// listener for that event on the shared socket, including other screens'.
  final Map<String, void Function(dynamic)> _handlers =
      <String, void Function(dynamic)>{};

  void _on(String event, void Function(dynamic) handler) {
    _handlers[event] = handler;
    socket.on(event, handler);
  }

  void attach() {
    _on('tileMatchInit', (d) => onInit?.call(_map(d)));
    _on('tileMatchGo', (d) => onGo?.call(_map(d)));
    _on('tileMatchReadyCount', (d) => onReadyCount?.call(_map(d)));
    _on('tileMatchProgress', (d) {
      final m = _map(d);
      onProgress?.call(
        (m['id'] ?? '').toString(),
        ((m['progress'] ?? 0) as num).toDouble(),
      );
      onProgressData?.call(m);
    });
    _on('tileMatchPlayerDone', (d) => onPlayerDone?.call(_map(d)));
    _on('tileMatchWinner', (d) => onWinner?.call(_map(d)));
    _on('tileMatchResult', (d) {
      final m = _map(d);
      final ranks = (m['ranks'] is List)
          ? (m['ranks'] as List).map(_map).toList()
          : <Map<String, dynamic>>[];
      onResult?.call(ranks);
      onResultData?.call(m);
    });
    _on('tileMatchSnap', (d) {
      final m = _map(d);
      final snap = m['snap'];
      onSnap?.call(
        (m['id'] ?? '').toString(),
        snap is Map ? Map<String, dynamic>.from(snap) : null,
      );
    });
    _on('tileMatchLobby', (d) => onLobby?.call(_map(d)));
    _on('tileMatchEmote', (d) => onEmote?.call(_map(d)));
    _on('tileMatchNotice', (d) => onNotice?.call(_map(d)));
    _on('tileMatchOrder', (d) => onOrder?.call(_map(d)));
    _on('tileMatchOrderComplete', (d) => onOrderComplete?.call(_map(d)));
    _on('tileMatchGift', (d) => onGift?.call(_map(d)));
    _on('tileMatchResume', (d) => onResume?.call(_map(d)));
    _on('tileMatchPlayerState', (d) => onPlayerState?.call(_map(d)));
    _on('tileMatchStart', (d) => onStart?.call(_map(d)));
    _on('tileMatchError', (d) {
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

  void join() => socket.emit('tileMatchJoin', {'roomCode': roomCode});

  /// Asks the server for the lobby state. Safe to call repeatedly: while the
  /// lobby is still open it answers with the player list, and once the host
  /// has started it answers with tileMatchStart, so a missed event never
  /// leaves a player stuck outside the game.
  void lobbyJoin() => socket.emit('tileMatchLobbyJoin', {'roomCode': roomCode});

  void lobbyReady({bool ready = true}) =>
      socket.emit('tileMatchLobbyReady', {'roomCode': roomCode, 'ready': ready});

  void lobbyStart() => socket.emit('tileMatchLobbyStart', {'roomCode': roomCode});

  /// Rematch: puts the room back in its lobby (the pre-game page) instead of
  /// starting another race. Every player in the room follows it there.
  void lobbyReset() => socket.emit('tileMatchLobbyReset', {'roomCode': roomCode});

  /// Quick reaction to everyone in the room during a race.
  void emote(String emoji) =>
      socket.emit('tileMatchEmote', {'roomCode': roomCode, 'emoji': emoji});

  void lobbyLeave() => socket.emit('tileMatchLobbyLeave', {'roomCode': roomCode});

  void ready() => socket.emit('tileMatchReady', {'roomCode': roomCode});

  void sendState({
    required int cleared,
    required int total,
    required Map<String, dynamic> snap,
  }) {
    socket.emit('tileMatchState', {
      'roomCode': roomCode,
      'cleared': cleared,
      'total': total,
      'snap': snap,
    });
  }

  void finished({required bool won, required int cleared, required int total}) {
    socket.emit('tileMatchFinished', {
      'roomCode': roomCode,
      'won': won,
      'cleared': cleared,
      'total': total,
    });
  }

  void watch(String targetId) =>
      socket.emit('tileMatchWatch', {'roomCode': roomCode, 'targetId': targetId});

  /// Publishes the card my side is working on. The server only accepts it
  /// while that side has no open card, so teammates cannot overwrite the card
  /// somebody is already collecting.
  void orderSet({
    required String symbol,
    required int target,
    required int reward,
  }) {
    socket.emit('tileMatchOrderSet', {
      'roomCode': roomCode,
      'symbol': symbol,
      'target': target,
      'reward': reward,
    });
  }

  /// Adds my match to the shared card: the server keeps the total for the
  /// side and sends it back to everyone on it.
  void orderBump({required String symbol, required int amount}) {
    socket.emit('tileMatchOrderBump', {
      'roomCode': roomCode,
      'symbol': symbol,
      'amount': amount,
    });
  }

  /// Hands a help (or a box deposit) to a teammate.
  void gift({required String toId, String kind = 'help', int amount = 1}) {
    socket.emit('tileMatchGift', {
      'roomCode': roomCode,
      'toId': toId,
      'kind': kind,
      'amount': amount,
    });
  }

  void leave() => socket.emit('tileMatchLeave', {'roomCode': roomCode});
}
