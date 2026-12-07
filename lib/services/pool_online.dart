import 'package:socket_io_client/socket_io_client.dart' as socket_io;

import '../pool/pool_engine.dart';

/// Thin wrapper around the socket events the server uses for 8 Ball Pool
/// (see Mega_Server/poolPhysics.js + partyGames.js). The screen owns the
/// game; this only sends and receives messages — the same split
/// BackgammonOnline uses.
///
/// Server state is authoritative: the client never simulates a shot,
/// validates or decides. It renders [PoolServerState] and sends intents
/// only (sync / shoot / place / leave). Pool has no private information
/// — every ball is public — so the server broadcasts one state to the
/// whole room. The state that follows a shot carries the sampled
/// trajectory; the client plays it back and then snaps to the final
/// ball positions.
class PoolOnline {
  PoolOnline({required this.roomCode, required this.socket});

  final String roomCode;
  final socket_io.Socket socket;

  void Function(PoolServerState state)? onState;
  void Function(String message)? onError;

  static const List<String> _events = <String>[
    'poolState',
    'poolError',
  ];

  /// Handlers registered by [attach], keyed by event, so [detach] can
  /// pass the specific handler to off(): off(event) with no handler
  /// clears every listener for that event on the shared socket,
  /// including other screens'.
  final Map<String, void Function(dynamic)> _handlers =
      <String, void Function(dynamic)>{};

  static Map<String, dynamic> _map(dynamic d) =>
      d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};

  static List<dynamic> _list(dynamic d) => d is List ? d : const <dynamic>[];

  static double _num(dynamic d) => (d as num?)?.toDouble() ?? 0;

  void _on(String event, void Function(dynamic) handler) {
    _handlers[event] = handler;
    socket.on(event, handler);
  }

  void attach() {
    _on(
      'poolState',
      (d) => onState?.call(PoolServerState.fromJson(_map(d))),
    );
    _on('poolError', (d) {
      final m = _map(d);
      onError?.call((m['message'] ?? m['code'] ?? '').toString());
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

  /// Asks the server for this room's state (also re-binds the seat to
  /// the current socket after a reconnect). Safe to call repeatedly.
  void sync() => socket.emit('poolSync', {'roomCode': roomCode});

  /// Shoots: [angle] in radians, [power] 0..1, [spin] english -1..1.
  /// [calledPocket] is the pocket the shooter called (index into
  /// [poolPockets]) — sent when the shooter is on the 8 (or under the
  /// call-pocket event variant). The server does not adjudicate it yet;
  /// it is forwarded so Mega_Server can enforce it without a client
  /// change, and ignored until then.
  void shoot({
    required double angle,
    required double power,
    PoolSpin spin = const PoolSpin(),
    int? calledPocket,
  }) {
    final payload = <String, dynamic>{
      'roomCode': roomCode,
      'angle': angle,
      'power': power,
      'spin': {'x': spin.x, 'y': spin.y},
    };
    if (calledPocket != null) payload['calledPocket'] = calledPocket;
    socket.emit('poolShoot', payload);
  }

  /// Places the cue ball (ball in hand) at table coordinates [x], [y].
  void placeCue(double x, double y) => socket.emit('poolPlace', {
    'roomCode': roomCode,
    'x': x,
    'y': y,
  });

  void leave() => socket.emit('poolLeave', {'roomCode': roomCode});
}

/// One server Pool state message, parsed once so the screen never reads
/// raw keys.
class PoolServerState {
  PoolServerState({
    required this.roomCode,
    required this.gameId,
    required this.players,
    required this.balls,
    required this.groups,
    required this.turn,
    required this.phase,
    required this.ballInHandSeat,
    required this.trajectory,
    required this.shotEvents,
    required this.result,
    required this.lastEvent,
    required this.ply,
    this.venueId = '',
    this.callPocketAllShots = false,
  });

  factory PoolServerState.fromJson(Map<String, dynamic> json) {
    final playersRaw = json['players'] is List
        ? (json['players'] as List).map(PoolOnline._map).toList()
        : <Map<String, dynamic>>[];
    final ballsRaw = PoolOnline._list(json['balls']);
    final balls = <PoolBall>[];
    for (final raw in ballsRaw) {
      final m = PoolOnline._map(raw);
      balls.add(
        PoolBall(
          n: (m['n'] as num?)?.toInt() ?? 0,
          x: PoolOnline._num(m['x']),
          y: PoolOnline._num(m['y']),
          pocketed: m['pocketed'] == true,
        ),
      );
    }
    balls.sort((a, b) => a.n.compareTo(b.n));
    final groupsRaw = PoolOnline._map(json['groups']);
    // Trajectory: frames of [x, y] per ball (cue first), only present
    // on the state that follows a shot.
    final trajectory = <List<List<double>>>[];
    for (final frameRaw in PoolOnline._list(json['trajectory'])) {
      final frame = <List<double>>[];
      for (final posRaw in PoolOnline._list(frameRaw)) {
        final pos = PoolOnline._list(posRaw);
        frame.add(<double>[
          pos.isNotEmpty ? PoolOnline._num(pos[0]) : 0,
          pos.length > 1 ? PoolOnline._num(pos[1]) : 0,
        ]);
      }
      trajectory.add(frame);
    }
    return PoolServerState(
      roomCode: (json['roomCode'] ?? '').toString(),
      gameId: (json['gameId'] ?? '').toString(),
      players: playersRaw.map(PoolPlayerState.fromJson).toList(),
      balls: balls,
      groups: <String, String?>{
        'seat0': _groupString(groupsRaw['seat0']),
        'seat1': _groupString(groupsRaw['seat1']),
      },
      turn: (json['turn'] as num?)?.toInt() ?? 0,
      phase: (json['phase'] ?? '').toString(),
      ballInHandSeat: (json['ballInHandSeat'] as num?)?.toInt() ?? -1,
      trajectory: trajectory,
      shotEvents: PoolOnline._map(json['shotEvents']),
      result: PoolOnline._map(json['result']),
      lastEvent: PoolOnline._map(json['lastEvent']),
      ply: (json['ply'] as num?)?.toInt() ?? 0,
      // INTEGRATION (§6): ranked venue id, '' when the room has none.
      venueId: (json['venueId'] ?? '').toString(),
      // Event variant: this room plays "Call Pocket on All Shots".
      callPocketAllShots: json['callPocketAllShots'] == true,
    );
  }

  static String? _groupString(dynamic v) {
    final s = (v ?? '').toString();
    return s == 'solids' || s == 'stripes' ? s : null;
  }

  final String roomCode;
  final String gameId;

  /// Seats in play order.
  final List<PoolPlayerState> players;

  /// Balls in number order (cue ball first, n = 0).
  final List<PoolBall> balls;

  /// Assigned groups per seat: 'solids' / 'stripes' / null (open).
  final Map<String, String?> groups;
  final int turn;

  /// 'break' | 'playing' | 'ball-in-hand' | 'over'.
  final String phase;

  /// Seat placing the cue ball, or -1.
  final int ballInHandSeat;

  /// Sampled trajectory of the last shot (empty on other states).
  final List<List<List<double>>> trajectory;

  /// Last shot's events: {firstContact, pocketed, foul, foulReason}.
  final Map<String, dynamic> shotEvents;
  final Map<String, dynamic> result;
  final Map<String, dynamic> lastEvent;
  final int ply;

  /// Ranked venue id from the server ('london', 'sydney', ...), or ''
  /// when the room has no venue. Used for Rings at match end.
  final String venueId;

  /// True when this room plays the "Call Pocket on All Shots" event
  /// variant. The server sends the flag and adjudicates the calls; the
  /// screen asks for a call on every shot, not only on the 8.
  final bool callPocketAllShots;

  bool get isFinished => result.isNotEmpty;

  int? get winnerSeat =>
      result['winner'] is num ? (result['winner'] as num).toInt() : null;

  String get resultReason => (result['reason'] ?? '').toString();

  String? groupOf(int seat) => groups['seat$seat'];

  PoolBall? ball(int n) {
    for (final b in balls) {
      if (b.n == n) return b;
    }
    return null;
  }

  PoolBall? get cueBall => ball(0);

  /// Is [seat] on the 8 (group assigned and cleared)?
  bool isOnEight(int seat) =>
      poolIsOnEight(group: groupOf(seat), balls: balls);

  /// Balls of [seat]'s group still on the table.
  int ballsRemaining(int seat) => poolBallsRemaining(groupOf(seat), balls);
}

/// One seat in a server Pool state message.
class PoolPlayerState {
  PoolPlayerState({
    required this.id,
    required this.uid,
    required this.name,
    required this.color,
    required this.gone,
  });

  factory PoolPlayerState.fromJson(Map<String, dynamic> json) {
    return PoolPlayerState(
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
