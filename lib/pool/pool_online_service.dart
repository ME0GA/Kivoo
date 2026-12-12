import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as socket_io;

import '../services/socket_service.dart';

/// Pool online service (stage 3) — the socket.io client for every live
/// pool system: matchmaking, shot sync, presence, challenges, cheering,
/// spectating, and the request/response calls behind Events, Clubs,
/// Friends, Inbox, Venues, live leaderboards and VIP.
///
/// TRANSPORT: this service talks over the app's ONE shared socket
/// ([SocketService]), the same connection the voice rooms use — it does
/// NOT open a second socket. Every pool event is namespaced `pool:*` so
/// it can never collide with the room/game events.
///
/// TESTABILITY: [PoolOnlineService] talks to the socket through the tiny
/// [PoolSocket] interface, so tests inject a fake instead of a real
/// socket (see test/pool_gap_online_test.dart).
///
/// HONEST AI FALLBACK (hard rule): the server NEVER pretends an AI is a
/// human. If no human opponent is found within 15 seconds the server
/// sends `pool:queueTimeout`; the client then OFFERS "Play vs AI
/// instead" and any AI opponent is LABELLED as AI on the VS screen
/// ([PoolVsIntroScreen]). No `pool:matched` event ever carries an AI
/// opponent.
///
/// TRUST MODEL (until the Blaze server-side economy lands):
/// - Turn order + shot relay are server-checked (the server only relays
///   a shot from the player whose turn it is). Ball physics are simulated
///   by the SHOOTER locally and the final ball positions/events are sent
///   with the shot — the server validates the shape, not the physics.
/// - Coins/cash are NOT moved by the server yet: entry fees and pots are
///   agreed in the match record, and the client applies the grant
///   locally through [PoolWalletService] (see PoolVsIntroScreen). The
///   server is the record of gifts/matches; the client is the granter.
///   That boundary is stated plainly on every screen that touches it.
///
/// OFFLINE: every screen that uses this service shows a labelled local
/// preview when [isOnline] is false — never fake live data.
abstract class PoolSocket {
  bool get connected;
  void emit(String event, [dynamic data]);
  void on(String event, void Function(dynamic data) handler);
  void off(String event, [void Function(dynamic data)? handler]);
}

/// Adapter over the real socket.io [socket_io.Socket].
class SocketIoPoolSocket implements PoolSocket {
  SocketIoPoolSocket(this._socket);

  final socket_io.Socket _socket;

  @override
  bool get connected => _socket.connected;

  @override
  void emit(String event, [dynamic data]) => _socket.emit(event, data);

  @override
  void on(String event, void Function(dynamic data) handler) =>
      _socket.on(event, handler);

  @override
  void off(String event, [void Function(dynamic data)? handler]) {
    if (handler == null) {
      _socket.off(event);
    } else {
      _socket.off(event, handler);
    }
  }
}

/// One player in a live match / leaderboard row, as the server sends it.
class PoolOnlinePlayer {
  const PoolOnlinePlayer({
    required this.uid,
    required this.name,
    this.trophies = 0,
    this.cueId = 'maple',
    this.isAi = false,
    this.country = '',
    this.clubName = '',
  });

  factory PoolOnlinePlayer.fromJson(Map<String, dynamic> json) =>
      PoolOnlinePlayer(
        uid: json['uid']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Player',
        trophies: (json['trophies'] as num?)?.toInt() ?? 0,
        cueId: json['cueId']?.toString() ?? 'maple',
        isAi: json['isAi'] == true,
        country: json['country']?.toString() ?? '',
        clubName: json['clubName']?.toString() ?? '',
      );

  final String uid;
  final String name;
  final int trophies;
  final String cueId;

  /// True ONLY for a local AI opponent. A matched human always has
  /// isAi == false — the server never sends an AI as a human.
  final bool isAi;
  final String country;
  final String clubName;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'uid': uid,
    'name': name,
    'trophies': trophies,
    'cueId': cueId,
    'isAi': isAi,
    'country': country,
    'clubName': clubName,
  };
}

/// A live (in-progress) match a spectator can watch.
class PoolLiveMatch {
  const PoolLiveMatch({
    required this.matchId,
    required this.playerA,
    required this.playerB,
    required this.venueId,
    required this.entryFee,
    this.spectators = 0,
  });

  factory PoolLiveMatch.fromJson(Map<String, dynamic> json) => PoolLiveMatch(
    matchId: json['matchId']?.toString() ?? '',
    playerA: PoolOnlinePlayer.fromJson(
      (json['playerA'] as Map?)?.cast<String, dynamic>() ?? const {},
    ),
    playerB: PoolOnlinePlayer.fromJson(
      (json['playerB'] as Map?)?.cast<String, dynamic>() ?? const {},
    ),
    venueId: json['venueId']?.toString() ?? 'alexandria',
    entryFee: (json['entryFee'] as num?)?.toInt() ?? 0,
    spectators: (json['spectators'] as num?)?.toInt() ?? 0,
  );

  final String matchId;
  final PoolOnlinePlayer playerA;
  final PoolOnlinePlayer playerB;
  final String venueId;
  final int entryFee;
  final int spectators;
}

/// A shot as it travels over the wire. The shooter simulates locally and
/// sends the shot inputs + the FINAL ball positions and events; the
/// opponent applies the result (no second physics run, no desync).
///
/// CALL-POCKET: [calledPocket] is the pocket index the shooter called
/// (into `poolPockets`), [pocketedIn] maps each pocketed ball to the
/// pocket it dropped into ({ballNumber: pocketIndex}, from the sim's
/// `pocketedPockets`), and [callPocketAllShots] is the variant flag for
/// this match. The server adjudicates them (see poolOnline.js): the 8
/// in the wrong pocket ends the match as a loss; a wrong pocket on
/// other balls is a foul when the variant is on. A missing call is
/// never punished (old clients never send one). The queue carries no
/// match settings, so the match screen sends the flag it plays under
/// with every shot.
class PoolShotPacket {
  const PoolShotPacket({
    required this.matchId,
    required this.fromUid,
    required this.angle,
    required this.power,
    required this.spin,
    required this.ballPositions,
    required this.events,
    this.foul = '',
    this.calledPocket,
    this.pocketedIn = const {},
    this.callPocketAllShots = false,
    this.continues,
  });

  factory PoolShotPacket.fromJson(Map<String, dynamic> json) {
    final pocketedIn = <int, int>{};
    final rawPockets = json['pocketedIn'];
    if (rawPockets is Map) {
      for (final entry in rawPockets.entries) {
        final ball = int.tryParse(entry.key.toString());
        final pocket = (entry.value as num?)?.toInt();
        if (ball != null && pocket != null) pocketedIn[ball] = pocket;
      }
    }
    return PoolShotPacket(
      matchId: json['matchId']?.toString() ?? '',
      fromUid: json['fromUid']?.toString() ?? '',
      angle: (json['angle'] as num?)?.toDouble() ?? 0,
      power: (json['power'] as num?)?.toDouble() ?? 0,
      spin: (json['spin'] as num?)?.toDouble() ?? 0,
      ballPositions:
          (json['ballPositions'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          const [],
      events:
          (json['events'] as List?)?.where((e) => e != null).map((e) => e.toString()).toList() ??
          const [],
      foul: json['foul']?.toString() ?? '',
      calledPocket: (json['calledPocket'] as num?)?.toInt(),
      pocketedIn: pocketedIn,
      callPocketAllShots: json['callPocketAllShots'] == true,
      continues: json['continues'] is bool ? json['continues'] as bool : null,
    );
  }

  final String matchId;
  final String fromUid;

  /// Aim angle (radians), shot power 0..1, cue-ball spin -1..1.
  final double angle;
  final double power;
  final double spin;

  /// Final positions: [{id, x, y, potted}] in table units.
  final List<Map<String, dynamic>> ballPositions;

  /// What happened: 'potted:3', 'scratch', 'no-contact', 'eight-win', …
  final List<String> events;
  final String foul;

  /// Called pocket index (0-5), or null when no call was made.
  final int? calledPocket;

  /// Pocket each pocketed ball dropped into: {ballNumber: pocketIndex}.
  final Map<int, int> pocketedIn;

  /// True when this match plays "Call Pocket on All Shots".
  final bool callPocketAllShots;

  /// The shooter's turn after this shot, as the server ruled it (null
  /// when the packet came from a server that does not send it). The
  /// server's turn check is the authority, so the receiver applies
  /// this instead of its own reading of the shot when it is present.
  final bool? continues;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'matchId': matchId,
    'fromUid': fromUid,
    'angle': angle,
    'power': power,
    'spin': spin,
    'ballPositions': ballPositions,
    'events': events,
    'foul': foul,
    'calledPocket': ?calledPocket,
    'pocketedIn': pocketedIn.map(
      (ball, pocket) => MapEntry(ball.toString(), pocket),
    ),
    'callPocketAllShots': callPocketAllShots,
    if (continues != null) 'continues': continues,
  };
}

class PoolOnlineService {
  PoolOnlineService({PoolSocket? socket}) : _injectedSocket = socket;

  /// The shared instance screens use.
  static final PoolOnlineService instance = PoolOnlineService();

  final PoolSocket? _injectedSocket;

  PoolSocket? _liveSocket;
  bool _listenersBound = false;

  final _matchedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _queueUpdateController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _queueTimeoutController = StreamController<void>.broadcast();
  final _shotController = StreamController<PoolShotPacket>.broadcast();
  final _matchEndController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _presenceController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _challengeController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _challengeAcceptedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _cheerController = StreamController<Map<String, dynamic>>.broadcast();
  final _liveMatchesController =
      StreamController<List<PoolLiveMatch>>.broadcast();
  final _spectateShotController =
      StreamController<PoolShotPacket>.broadcast();
  final _clubMessageController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _inboxController = StreamController<Map<String, dynamic>>.broadcast();
  final _chatController = StreamController<Map<String, dynamic>>.broadcast();

  /// A human match was found. Payload: {matchId, opponent, entryFee,
  /// pot, venueId, yourSeat}. `opponent.isAi` is always false here.
  Stream<Map<String, dynamic>> get onMatched => _matchedController.stream;

  /// Queue position updates while waiting: {position, waiting}.
  Stream<Map<String, dynamic>> get onQueueUpdate =>
      _queueUpdateController.stream;

  /// Fired when 15s pass with no human opponent. The UI must then OFFER
  /// "Play vs AI instead" — never auto-start an AI match as if human.
  Stream<void> get onQueueTimeout => _queueTimeoutController.stream;

  /// An opponent's shot (relay from the server, turn-checked).
  Stream<PoolShotPacket> get onShot => _shotController.stream;

  /// Match over: {matchId, winnerUid, reason}.
  Stream<Map<String, dynamic>> get onMatchEnd => _matchEndController.stream;

  /// Friend presence: {uid, name, status, lastSeenMs}.
  Stream<Map<String, dynamic>> get onPresence => _presenceController.stream;

  /// An incoming challenge: {challengeId, fromUid, fromName, venueId,
  /// entryFee}.
  Stream<Map<String, dynamic>> get onChallenge => _challengeController.stream;

  /// A challenge you sent was accepted: {challengeId, matchId, opponent}.
  Stream<Map<String, dynamic>> get onChallengeAccepted =>
      _challengeAcceptedController.stream;

  /// Someone cheered you / a match you watch: {fromUid, fromName, matchId}.
  Stream<Map<String, dynamic>> get onCheer => _cheerController.stream;

  /// Current live matches (answer to [requestLiveMatches]).
  Stream<List<PoolLiveMatch>> get onLiveMatches =>
      _liveMatchesController.stream;

  /// A shot in a match you spectate.
  Stream<PoolShotPacket> get onSpectateShot => _spectateShotController.stream;

  /// A message in a club chat room you joined.
  Stream<Map<String, dynamic>> get onClubMessage =>
      _clubMessageController.stream;

  /// Inbox changes (new gift / gift claimed).
  Stream<Map<String, dynamic>> get onInbox => _inboxController.stream;

  /// In-match chat from the opponent or a spectator:
  /// {matchId, fromUid, fromName, phrase}.
  Stream<Map<String, dynamic>> get onChat => _chatController.stream;

  PoolSocket? get _socket {
    if (_injectedSocket != null) return _injectedSocket;
    final s = SocketService.maybeSocket;
    if (s == null) return null;
    _liveSocket ??= SocketIoPoolSocket(s);
    return _liveSocket;
  }

  bool get isOnline => _socket?.connected ?? false;

  /// True when the server honours the real 8-ball turn rule on this
  /// queue path — a legal pot of your own ball keeps you at the table.
  /// Set from `continuesOnPot` on `pool:matched`; false against a
  /// server that still flips the turn after every shot (old builds),
  /// in which case the match screen keeps alternating turns so the
  /// server's turn check never drops a shot.
  bool serverContinuesOnPot = false;

  /// Bind the pool:* listeners once. Safe to call repeatedly.
  void ensureListening() {
    final socket = _socket;
    if (socket == null || _listenersBound) return;
    _listenersBound = true;
    socket.on('pool:matched', (d) {
      if (d is Map) {
        final payload = Map<String, dynamic>.from(d);
        serverContinuesOnPot = payload['continuesOnPot'] == true;
        _matchedController.add(payload);
      }
    });
    socket.on('pool:queueUpdate', (d) {
      if (d is Map) _queueUpdateController.add(Map<String, dynamic>.from(d));
    });
    socket.on('pool:queueTimeout', (_) => _queueTimeoutController.add(null));
    socket.on('pool:shot', (d) {
      if (d is Map) {
        _shotController.add(
          PoolShotPacket.fromJson(Map<String, dynamic>.from(d)),
        );
      }
    });
    socket.on('pool:matchEnd', (d) {
      if (d is Map) _matchEndController.add(Map<String, dynamic>.from(d));
    });
    socket.on('pool:presenceUpdate', (d) {
      if (d is Map) _presenceController.add(Map<String, dynamic>.from(d));
    });
    socket.on('pool:challengeReceived', (d) {
      if (d is Map) _challengeController.add(Map<String, dynamic>.from(d));
    });
    socket.on('pool:challengeAccepted', (d) {
      if (d is Map) {
        _challengeAcceptedController.add(Map<String, dynamic>.from(d));
      }
    });
    socket.on('pool:cheered', (d) {
      if (d is Map) _cheerController.add(Map<String, dynamic>.from(d));
    });
    socket.on('pool:liveMatches', (d) {
      if (d is Map) {
        final list = (d['matches'] as List?) ?? const [];
        _liveMatchesController.add(
          list
              .map(
                (e) => PoolLiveMatch.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList(),
        );
      }
    });
    socket.on('pool:spectateShot', (d) {
      if (d is Map) {
        _spectateShotController.add(
          PoolShotPacket.fromJson(Map<String, dynamic>.from(d)),
        );
      }
    });
    socket.on('pool:clubMessage', (d) {
      if (d is Map) _clubMessageController.add(Map<String, dynamic>.from(d));
    });
    socket.on('pool:inboxUpdate', (d) {
      if (d is Map) _inboxController.add(Map<String, dynamic>.from(d));
    });
    socket.on('pool:chat', (d) {
      if (d is Map) _chatController.add(Map<String, dynamic>.from(d));
    });
  }

  /// One-shot request/response over the socket. The server answers with
  /// `pool:response` {requestId, ok, data, error}. Times out after 10s.
  ///
  /// ENVELOPE RULE: the envelope keys (`requestId`, `kind`) are spread
  /// AFTER the payload, so a payload field can never shadow them. Two
  /// real collisions forced this: `sendGift`'s gift `kind` ('coins')
  /// used to overwrite the request kind ('giftSend', so the server
  /// answered `unknown-kind`), and `friendAccept`'s friend-request id
  /// used to overwrite the envelope `requestId` (so the reply never
  /// matched this completer and the call timed out). Payload fields
  /// that would collide are renamed instead — see `giftKind` in
  /// [sendGift] and `friendRequestId` in [friendAccept].
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> payload = const {},
  ]) async {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      return <String, dynamic>{'ok': false, 'error': 'offline'};
    }
    ensureListening();
    final requestId =
        'pool_${DateTime.now().microsecondsSinceEpoch}_${kind.hashCode}';
    final completer = Completer<Map<String, dynamic>>();
    void onResponse(dynamic d) {
      if (d is Map && d['requestId'] == requestId && !completer.isCompleted) {
        completer.complete(Map<String, dynamic>.from(d));
      }
    }

    socket.on('pool:response', onResponse);
    socket.emit('pool:request', <String, dynamic>{
      ...payload,
      'requestId': requestId,
      'kind': kind,
    });
    try {
      return await completer.future.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      return <String, dynamic>{'ok': false, 'error': 'timeout'};
    } finally {
      socket.off('pool:response', onResponse);
    }
  }

  // ---- Matchmaking -------------------------------------------------------

  /// Join the 1v1 queue for [venueId] at [entryFee] coins. The server
  /// answers with `pool:queueUpdate` and then either `pool:matched` or,
  /// after 15s with no human, `pool:queueTimeout`.
  ///
  /// [country] is the player's ISO country code (from the profile) —
  /// the server stores it on the player record so the live leaderboard
  /// can filter by country (see [PoolLiveLeaderboard]).
  void joinQueue({
    required String myUid,
    required String myName,
    required int entryFee,
    String venueId = 'alexandria',
    int trophies = 0,
    String country = '',
  }) {
    ensureListening();
    _socket?.emit('pool:joinQueue', <String, dynamic>{
      'uid': myUid,
      'name': myName,
      'entryFee': entryFee,
      'venueId': venueId,
      'trophies': trophies,
      'country': country,
    });
  }

  void leaveQueue() => _socket?.emit('pool:leaveQueue', <String, dynamic>{});

  /// Send your shot. Only valid on your turn — the server drops shots
  /// from the player whose turn it is NOT, and relays the rest.
  void sendShot(PoolShotPacket shot) {
    ensureListening();
    _socket?.emit('pool:shot', shot.toJson());
  }

  void reportMatchEnd({
    required String matchId,
    required String winnerUid,
    required String reason,
  }) {
    _socket?.emit('pool:matchEnd', <String, dynamic>{
      'matchId': matchId,
      'winnerUid': winnerUid,
      'reason': reason,
    });
  }

  // ---- Presence + challenges --------------------------------------------

  void setPresence(String status) {
    ensureListening();
    _socket?.emit('pool:presence', <String, dynamic>{'status': status});
  }

  void sendChallenge({
    required String toUid,
    String venueId = 'alexandria',
    int entryFee = 0,
  }) {
    ensureListening();
    _socket?.emit('pool:challenge', <String, dynamic>{
      'toUid': toUid,
      'venueId': venueId,
      'entryFee': entryFee,
    });
  }

  void respondChallenge({required String challengeId, required bool accept}) {
    _socket?.emit('pool:challengeRespond', <String, dynamic>{
      'challengeId': challengeId,
      'accept': accept,
    });
  }

  // ---- Cheering ----------------------------------------------------------

  /// Cheer a live match (or a player). The server stores the counters;
  /// see [PoolCheering] for the read side.
  void cheer({String? matchId, String? toUid}) {
    ensureListening();
    _socket?.emit('pool:cheer', <String, dynamic>{
      'matchId': ?matchId,
      'toUid': ?toUid,
    });
  }

  // ---- In-match chat -----------------------------------------------------

  /// Send a quick-chat phrase to everyone in [matchId] (opponent +
  /// spectators). A dedicated channel — NOT the shot channel — so chat
  /// is never dropped by the server's turn check.
  void sendChat({required String matchId, required String phrase}) {
    ensureListening();
    _socket?.emit('pool:chat', <String, dynamic>{
      'matchId': matchId,
      'phrase': phrase,
    });
  }

  // ---- Spectating --------------------------------------------------------

  void requestLiveMatches() {
    ensureListening();
    _socket?.emit('pool:liveMatches', <String, dynamic>{});
  }

  void spectate(String matchId) {
    ensureListening();
    _socket?.emit('pool:spectate', <String, dynamic>{'matchId': matchId});
  }

  void stopSpectating(String matchId) {
    _socket?.emit(
      'pool:stopSpectate',
      <String, dynamic>{'matchId': matchId},
    );
  }

  // ---- Data requests (server-driven lists) -------------------------------

  Future<Map<String, dynamic>> fetchEvents() => request('events');

  /// Tournaments: no endpoint on Mega_Server yet — the request answers
  /// `unknown-kind` until one lands, and the tournament screen keeps its
  /// offline preview until then.
  Future<Map<String, dynamic>> fetchTournaments() => request('tournaments');

  Future<Map<String, dynamic>> fetchVenues() => request('venues');

  // ---- Minigames (the server owns the outcome, the counts and the day) ----

  /// The wheel's state: the segments, the free/banked spins, the paid price,
  /// the next free spin and the server's own ledger. Every number the screen
  /// draws comes from here.
  Future<Map<String, dynamic>> spinState() => request('spinState');

  /// Spins the wheel. The server picks the segment; [paid] only says the
  /// player accepts the price when the free and banked spins are gone.
  Future<Map<String, dynamic>> spin({bool paid = false}) =>
      request('spin', <String, dynamic>{'paid': paid});

  /// The card's state: how many free cards are left today and the next reset.
  Future<Map<String, dynamic>> scratchState() => request('scratchState');

  /// Takes a card. The server builds the board and picks the prize; [paid]
  /// says the player accepts the price once the free cards are gone.
  Future<Map<String, dynamic>> scratch({bool paid = false}) =>
      request('scratch', <String, dynamic>{'paid': paid});

  Future<Map<String, dynamic>> fetchLeaderboard(String scope) =>
      request('leaderboard', <String, dynamic>{'scope': scope});

  Future<Map<String, dynamic>> fetchFriends() => request('friends');

  Future<Map<String, dynamic>> searchUsers(String query) =>
      request('searchUsers', <String, dynamic>{'query': query});

  Future<Map<String, dynamic>> fetchInbox() => request('inbox');

  Future<Map<String, dynamic>> fetchClubs() => request('clubs');

  Future<Map<String, dynamic>> fetchMyClub() => request('myClub');

  /// One page of a club's member roster. The server sends only what the member
  /// row draws: name, level, trophies, role and online.
  Future<Map<String, dynamic>> fetchClubMembers({
    String? clubId,
    int page = 0,
    int pageSize = 20,
  }) => request('clubMembers', <String, dynamic>{
    if (clubId != null && clubId.isNotEmpty) 'clubId': clubId,
    'page': page,
    'pageSize': pageSize,
  });

  /// Tell the server the level this device holds. The level is computed
  /// locally from XP, so the server can only repeat it back: it is display-only
  /// on the roster and never feeds a payout or a match result.
  Future<Map<String, dynamic>> reportProfile({required int level}) =>
      request('profile', <String, dynamic>{'level': level});

  Future<Map<String, dynamic>> fetchVip() => request('vip');

  Future<Map<String, dynamic>> fetchCheers() => request('cheers');

  Future<Map<String, dynamic>> addVipPoints(int points) =>
      request('vipAdd', <String, dynamic>{'points': points});

  Future<Map<String, dynamic>> sendGift({
    required String toUid,
    required String kind,
    int amount = 0,
  }) => request('giftSend', <String, dynamic>{
    'toUid': toUid,
    // NOTE: 'giftKind', not 'kind' — 'kind' is the envelope's request
    // kind (see [request]).
    'giftKind': kind,
    'amount': amount,
  });

  Future<Map<String, dynamic>> claimGift(String giftId) =>
      request('giftClaim', <String, dynamic>{'giftId': giftId});

  Future<Map<String, dynamic>> friendRequest(String toUid) =>
      request('friendRequest', <String, dynamic>{'toUid': toUid});

  Future<Map<String, dynamic>> friendAccept(String requestId) =>
      request('friendAccept', <String, dynamic>{
        // NOTE: 'friendRequestId', not 'requestId' — that is the
        // envelope's id (see [request]).
        'friendRequestId': requestId,
      });

  Future<Map<String, dynamic>> friendDecline(String requestId) =>
      request('friendDecline', <String, dynamic>{
        'friendRequestId': requestId,
      });

  Future<Map<String, dynamic>> createClub(String name) =>
      request('clubCreate', <String, dynamic>{'name': name});

  Future<Map<String, dynamic>> joinClub(String clubId) =>
      request('clubJoin', <String, dynamic>{'clubId': clubId});

  Future<Map<String, dynamic>> leaveClub() => request('clubLeave');

  void sendClubChat(String clubId, String text) {
    ensureListening();
    _socket?.emit('pool:clubChat', <String, dynamic>{
      'clubId': clubId,
      'text': text,
    });
  }

  void dispose() {
    _matchedController.close();
    _queueUpdateController.close();
    _queueTimeoutController.close();
    _shotController.close();
    _matchEndController.close();
    _presenceController.close();
    _challengeController.close();
    _challengeAcceptedController.close();
    _cheerController.close();
    _liveMatchesController.close();
    _spectateShotController.close();
    _clubMessageController.close();
    _inboxController.close();
    _chatController.close();
  }
}
