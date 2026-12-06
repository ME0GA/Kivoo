import 'package:socket_io_client/socket_io_client.dart' as socket_io;

import '../tarneeb/tarneeb_engine.dart';

/// Thin wrapper around the socket events the server uses for Tarneeb
/// (see Mega_Server/partyGames.js). The screen owns the game; this only
/// sends and receives messages — the same split DominoOnline and
/// JackarooOnline use.
///
/// Server state is authoritative: the client never deals, validates or
/// decides. It renders [TarneebServerState] and sends intents only
/// (sync / bid / trump / play / leave). Each player sees only their own
/// hand; everyone else's hand is absent and only their trick counts are
/// shown. Bids and the trump suit are public: every seat sees them.
class TarneebOnline {
  TarneebOnline({required this.roomCode, required this.socket});

  final String roomCode;
  final socket_io.Socket socket;

  void Function(TarneebServerState state)? onState;
  void Function(String message)? onError;

  static const List<String> _events = <String>[
    'tarneebState',
    'tarneebError',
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

  void _on(String event, void Function(dynamic) handler) {
    _handlers[event] = handler;
    socket.on(event, handler);
  }

  void attach() {
    _on(
      'tarneebState',
      (d) => onState?.call(TarneebServerState.fromJson(_map(d))),
    );
    _on('tarneebError', (d) {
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

  /// Asks the server for this room's state (also re-binds the seat to the
  /// current socket after a reconnect). Safe to call repeatedly.
  void sync() => socket.emit('tarneebSync', {'roomCode': roomCode});

  /// A bid of 7..13, or a pass.
  void bid({int? bid, bool pass = false}) {
    if (pass) {
      socket.emit('tarneebBid', {'roomCode': roomCode, 'pass': true});
    } else {
      socket.emit('tarneebBid', {'roomCode': roomCode, 'bid': bid});
    }
  }

  /// The trump suit: 'spades' | 'hearts' | 'diamonds' | 'clubs'.
  void trump(String suit) =>
      socket.emit('tarneebTrump', {'roomCode': roomCode, 'suit': suit});

  void play(String cardId) =>
      socket.emit('tarneebPlay', {'roomCode': roomCode, 'cardId': cardId});

  void leave() => socket.emit('tarneebLeave', {'roomCode': roomCode});
}

/// One card played in the current trick.
class TarneebTrickPlay {
  const TarneebTrickPlay({required this.seat, required this.card});

  factory TarneebTrickPlay.fromJson(Map<String, dynamic> json) {
    return TarneebTrickPlay(
      seat: (json['seat'] as num?)?.toInt() ?? -1,
      card: TarneebCard.fromId((json['card'] ?? '').toString()),
    );
  }

  final int seat;
  final TarneebCard card;
}

/// One server Tarneeb state message, parsed once so the screen never reads
/// raw keys.
class TarneebServerState {
  TarneebServerState({
    required this.roomCode,
    required this.gameId,
    required this.phase,
    required this.players,
    required this.dealer,
    required this.turn,
    required this.currentBid,
    required this.currentBidder,
    required this.trump,
    required this.currentTrick,
    required this.tricksTaken,
    required this.scores,
    required this.handResult,
    required this.result,
    required this.lastEvent,
    required this.nextHandInMs,
  });

  factory TarneebServerState.fromJson(Map<String, dynamic> json) {
    final playersRaw = json['players'] is List
        ? (json['players'] as List).map(TarneebOnline._map).toList()
        : <Map<String, dynamic>>[];
    final trickRaw = json['currentTrick'] is List
        ? (json['currentTrick'] as List).map(TarneebOnline._map).toList()
        : <Map<String, dynamic>>[];
    return TarneebServerState(
      roomCode: (json['roomCode'] ?? '').toString(),
      gameId: (json['gameId'] ?? '').toString(),
      phase: (json['phase'] ?? '').toString(),
      players: playersRaw.map(TarneebPlayerState.fromJson).toList(),
      dealer: (json['dealer'] as num?)?.toInt() ?? 0,
      turn: (json['turn'] as num?)?.toInt() ?? 0,
      currentBid: (json['currentBid'] as num?)?.toInt() ?? 0,
      currentBidder: (json['currentBidder'] as num?)?.toInt() ?? -1,
      trump: (json['trump'] ?? '').toString(),
      currentTrick: trickRaw.map(TarneebTrickPlay.fromJson).toList(),
      tricksTaken: TarneebOnline._intList(json['tricksTaken']),
      scores: TarneebOnline._intList(json['scores']),
      handResult: TarneebOnline._map(json['handResult']),
      result: TarneebOnline._map(json['result']),
      lastEvent: TarneebOnline._map(json['lastEvent']),
      nextHandInMs: (json['nextHandInMs'] as num?)?.toInt() ?? 0,
    );
  }

  final String roomCode;
  final String gameId;

  /// 'bidding' | 'trump-pick' | 'playing' | 'hand-over' | 'match-over'.
  final String phase;

  /// Seats in play order. Only my own entry carries
  /// [TarneebPlayerState.hand].
  final List<TarneebPlayerState> players;

  final int dealer;
  final int turn;

  /// Highest bid so far (0 = no bid yet) and the seat that made it (-1).
  final int currentBid;
  final int currentBidder;

  /// 'spades' | 'hearts' | 'diamonds' | 'clubs', '' before the pick.
  final String trump;

  /// Cards on the table this trick, in play order.
  final List<TarneebTrickPlay> currentTrick;

  /// Tricks taken this hand, per team.
  final List<int> tricksTaken;

  /// Match points, per team (first to 41 wins).
  final List<int> scores;

  /// The just-finished hand ({bidder, bid, tricksTaken, scoredTeam,
  /// points, forfeit, leftSeat}), empty while a hand is in progress.
  final Map<String, dynamic> handResult;

  /// The match result ({winnerTeam, winnerSeats, reason}), empty until
  /// the match is over.
  final Map<String, dynamic> result;

  final Map<String, dynamic> lastEvent;

  /// Milliseconds until the server auto-starts the next hand (0 unless
  /// the phase is 'hand-over').
  final int nextHandInMs;

  bool get isFinished => result.isNotEmpty;
  bool get isHandOver => phase == 'hand-over';
  bool get isMatchOver => phase == 'match-over';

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

  /// The trump suit as a one-letter card suit ('S'/'H'/'D'/'C'), '' when
  /// no trump has been picked yet.
  String get trumpLetter => tarneebSuitNameToLetter(trump);

  /// The led suit of the current trick (one letter), or null when the
  /// trick is empty and the leader may play anything.
  String? get ledSuit =>
      currentTrick.isEmpty ? null : currentTrick.first.card.suit;

  /// My hand, from the player entry that carries one.
  List<TarneebCard> get myHand {
    for (final p in players) {
      if (p.hand != null) return p.hand!;
    }
    return const <TarneebCard>[];
  }
}

/// One seat in a server Tarneeb state message. [hand] is only present
/// for the player the state was sent to; everyone else's hand is null
/// and their trick count is all the client ever sees.
class TarneebPlayerState {
  TarneebPlayerState({
    required this.id,
    required this.uid,
    required this.name,
    required this.color,
    required this.gone,
    required this.team,
    required this.tricks,
    required this.hand,
  });

  factory TarneebPlayerState.fromJson(Map<String, dynamic> json) {
    final handRaw = json['hand'] is List
        ? (json['hand'] as List).where((e) => e != null).map((e) => e.toString()).toList()
        : null;
    return TarneebPlayerState(
      id: (json['id'] ?? '').toString(),
      uid: (json['uid'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      color: (json['color'] as num?)?.toInt() ?? 0,
      gone: json['gone'] == true,
      team: (json['team'] as num?)?.toInt() ?? 0,
      tricks: (json['tricks'] as num?)?.toInt() ?? 0,
      hand: handRaw?.map(TarneebCard.fromId).toList(),
    );
  }

  final String id;
  final String uid;
  final String name;
  final int color;
  final bool gone;

  /// Team 0 (seats 0&2) or team 1 (seats 1&3).
  final int team;

  /// Tricks this seat has won in the current hand.
  final int tricks;

  /// My own hand, or null for every other seat.
  final List<TarneebCard>? hand;
}
