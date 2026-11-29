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
  void Function(Map<String, dynamic> data)? onPlayerDone;
  void Function(Map<String, dynamic> data)? onWinner;
  void Function(List<Map<String, dynamic>> ranks)? onResult;
  void Function(String id, Map<String, dynamic>? snap)? onSnap;
  void Function(String message)? onError;
  void Function(Map<String, dynamic> data)? onLobby;
  void Function(Map<String, dynamic> data)? onStart;

  static const List<String> _events = <String>[
    'tileMatchLobby',
    'tileMatchStart',
    'tileMatchInit',
    'tileMatchGo',
    'tileMatchReadyCount',
    'tileMatchProgress',
    'tileMatchPlayerDone',
    'tileMatchWinner',
    'tileMatchResult',
    'tileMatchSnap',
    'tileMatchError',
  ];

  static Map<String, dynamic> _map(dynamic d) =>
      d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};

  void attach() {
    socket.on('tileMatchInit', (d) => onInit?.call(_map(d)));
    socket.on('tileMatchGo', (d) => onGo?.call(_map(d)));
    socket.on('tileMatchReadyCount', (d) => onReadyCount?.call(_map(d)));
    socket.on('tileMatchProgress', (d) {
      final m = _map(d);
      onProgress?.call(
        (m['id'] ?? '').toString(),
        ((m['progress'] ?? 0) as num).toDouble(),
      );
    });
    socket.on('tileMatchPlayerDone', (d) => onPlayerDone?.call(_map(d)));
    socket.on('tileMatchWinner', (d) => onWinner?.call(_map(d)));
    socket.on('tileMatchResult', (d) {
      final m = _map(d);
      final ranks = (m['ranks'] is List)
          ? (m['ranks'] as List).map(_map).toList()
          : <Map<String, dynamic>>[];
      onResult?.call(ranks);
    });
    socket.on('tileMatchSnap', (d) {
      final m = _map(d);
      final snap = m['snap'];
      onSnap?.call(
        (m['id'] ?? '').toString(),
        snap is Map ? Map<String, dynamic>.from(snap) : null,
      );
    });
    socket.on('tileMatchLobby', (d) => onLobby?.call(_map(d)));
    socket.on('tileMatchStart', (d) => onStart?.call(_map(d)));
    socket.on('tileMatchError', (d) {
      final m = _map(d);
      onError?.call((m['message'] ?? '').toString());
    });
  }

  void detach() {
    for (final e in _events) {
      socket.off(e);
    }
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

  void leave() => socket.emit('tileMatchLeave', {'roomCode': roomCode});
}
