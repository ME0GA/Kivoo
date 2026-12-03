import 'uno_table.dart';
import 'uno_card_face.dart';
import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:kivoo/sound_manager.dart';
import 'firebase_database_service.dart';
import 'kivoo_log.dart';
import 'weplay.dart';
import 'player_stats.dart';
import 'socket_service.dart';
import 'tile_match/tile_match_lobby_screen.dart';
import 'uno_room_cleanup.dart';
import 'app_theme.dart';

class UnoGameScreen extends StatefulWidget {
  final String roomCode;
  final List<dynamic> initialPlayers;
  final String currentLanguage;
  final bool isDarkMode;
  final bool isHost;

  const UnoGameScreen({
    super.key,
    required this.roomCode,
    required this.initialPlayers,
    required this.currentLanguage,
    required this.isDarkMode,
    required this.isHost,
  });

  @override
  State<UnoGameScreen> createState() => _UnoGameScreenState();
}

class _UnoGameScreenState extends State<UnoGameScreen> {
  static const String _roomsCollection = 'uno_rooms';
  // KIVOO_SECFIX (S3): KNOWN RESIDUAL — UNO hands live in Firestore
  // (uno_rooms/{code}/players/{uid}.hand), so any signed-in player can read
  // every hand and the rules let players in the room write them. The real
  // fix is server-side UNO; this client cannot close it. What this file
  // does instead: every routine write touches ONLY the current player's own
  // hand doc, except the two marked sites below (the host's initial deal
  // and the draw2/wild_draw4 penalty), which write another player's hand
  // because the game cannot function without them — deleting them would
  // leave players with no cards / make penalty cards vanish. Those two
  // sites are marked, not removed.
  static const String _playersCollection = 'players';

  final _db = FirebaseFirestore.instance;
  bool _initializing = true;
  bool _leavingRoom = false;
  bool _hasLeftRoom = false;

  /// True while a rematch is taking this player back to the room's waiting
  /// page, so dispose() does not treat it as leaving the room.
  bool _rematchOpening = false;

  /// Opponent-left end state (see _confirmOpponentLeft). The players
  /// stream can briefly show fewer than two docs while the host is still
  /// seeding the room, so "opponent left" is only confirmed after this
  /// client has once seen two or more players AND the shortfall survives
  /// a grace timer. Guards the overlay against flashing at game start.
  bool _sawTwoPlayers = false;
  bool _opponentLeftConfirmed = false;
  bool _opponentLeftNow = false;
  Timer? _opponentLeftTimer;
  bool _abandonWriteDone = false;

  /// Becomes true once the room shows a real game state. A rematch writes
  /// status 'lobby' to the room doc, and a client that arrives for the next
  /// game must not read the previous 'lobby' value as a fresh rematch.
  bool _sawPlayState = false;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _rematchSub;

  /// Quick reactions: whoever reacted last is shown for a couple of seconds
  /// on every screen in the room. The room doc carries the last reaction, so
  /// this needs no extra listener and no extra collection.
  String _lastReactionId = '';
  String _reactionEmoji = '';
  String _reactionName = '';
  bool _reactionVisible = false;
  Timer? _reactionTimer;
  String _myName = '';

  /// The finished game is recorded once per game on each device.
  bool _recordedResult = false;

  CollectionReference<Map<String, dynamic>> get _roomsRef =>
      _db.collection(_roomsCollection);
  DocumentReference<Map<String, dynamic>> get _roomRef =>
      _roomsRef.doc(widget.roomCode);
  CollectionReference<Map<String, dynamic>> get _playersRef =>
      _roomRef.collection(_playersCollection);

  /// Rolling 48-hour expiry for room cleanup. Every write to the room or a
  /// player doc pushes expires_at 48 hours ahead, so a finished, abandoned or
  /// crashed game becomes deletable about 48 hours after its last move.
  /// The deletion itself is done by UnoRoomCleanup, which sweeps expired rooms
  /// when someone opens a UNO room or the lobby (Firebase's own TTL deletion
  /// needs the paid Blaze plan, and this project stays on the free Spark plan).
  static Timestamp _expiresAt48h() =>
      Timestamp.fromDate(DateTime.now().add(const Duration(hours: 48)));

  @override
  void initState() {
    super.initState();
    SoundManager.stopMusic();
    // Opening a UNO room is a good moment to delete rooms whose 48 hours are
    // up (see UnoRoomCleanup).
    unawaited(UnoRoomCleanup.sweep());
    _ensureRoomInitialized();
    // Rematch: any player can send the room back to its waiting page, and
    // everyone still in the game follows them there.
    FirebaseDatabaseService.getUsernameForUid(SocketService.myFirebaseUid).then(
      (name) {
        if (mounted && name.trim().isNotEmpty) _myName = name.trim();
      },
    ).catchError((e) {
      kivooLogError('UnoGameScreen username lookup', e);
    });
    _rematchSub = _roomRef.snapshots().listen((snapshot) {
      final data = snapshot.data();
      if (data == null) return;
      final reaction = data['reaction'];
      if (reaction is Map) {
        final id = (reaction['id'] ?? '').toString();
        if (id.isNotEmpty && id != _lastReactionId) {
          _lastReactionId = id;
          _showReaction(
            (reaction['emoji'] ?? '').toString(),
            (reaction['name'] ?? '').toString(),
          );
        }
      }
      final status = data['status']?.toString() ?? '';
      if (status == 'playing' ||
          status == 'finished' ||
          status == 'abandoned') {
        _sawPlayState = true;
        if (status == 'finished') {
          final winner = data['winnerUid']?.toString() ?? '';
          if (winner.isNotEmpty && !_recordedResult) {
            _recordedResult = true;
            // KIVOO_SECFIX (S1): the win is client-declared from the room
            // state — see PlayerStats.recordCurrentGame. Untrusted until
            // the server verifies UNO outcomes.
            PlayerStats.recordCurrentGame(won: winner == _myUid, game: 'uno');
          }
        }
        return;
      }
      if (status == 'lobby' && _sawPlayState) _openRoomLobby();
    });
  }

  @override
  void dispose() {
    // Local resources only. The Firestore leave is started earlier — the
    // AppBar back button awaits it, and the PopScope below fires it on a
    // system back — so dispose must not start async work that may not
    // complete once the widget is gone. (The rematch path sets
    // _hasLeftRoom, so _leaveRoom would have been a no-op here anyway.)
    _rematchSub?.cancel();
    _reactionTimer?.cancel();
    _opponentLeftTimer?.cancel();
    // The music stays off here: it only comes back on the home screen, which
    // resumes it when the screens above it have closed.
    super.dispose();
  }

  /// Firestore identifies UNO players by Firebase uid: hostUid, playerOrder
  /// and the players doc keys are all uids, and the security rules check them
  /// against request.auth.uid. The socket lobby only knows socket ids, so those
  /// are translated in [_resolveUid] when the room is seeded.
  String get _myUid => SocketService.myFirebaseUid;

  /// Firebase uid of a lobby player.
  ///
  /// Prefers a uid the payload already carries, then my own uid for my own
  /// entry, then the account that reserved that username (the lobby only sends
  /// names and socket ids). A player we cannot translate keeps the socket id,
  /// so the room still opens even if that player cannot take their turn.
  Future<String> _resolveUid(dynamic player, {required int index}) async {
    final direct =
        (player['firebaseUid'] ?? player['firebase_uid'] ?? player['uid'] ?? '')
            .toString()
            .trim();
    if (direct.isNotEmpty) return direct;

    final socketId = (player['id'] ?? '').toString().trim();
    final myUid = SocketService.myFirebaseUid;
    if (socketId.isNotEmpty &&
        socketId == SocketService.socket.id &&
        myUid.isNotEmpty) {
      return myUid;
    }

    final name = (player['name'] ?? '').toString().trim();
    if (name.isNotEmpty) {
      final uid = await FirebaseDatabaseService.findUidByUsername(name);
      if (uid.isNotEmpty) return uid;
    }

    if (socketId.isNotEmpty) return socketId;
    if (myUid.isNotEmpty) return myUid;
    return 'player_$index';
  }

  String _nameFromPlayer(dynamic player, {required String uid}) {
    final name = (player['name'] ?? '').toString().trim();
    if (name.isNotEmpty) return name;
    return uid.isNotEmpty ? uid : 'Player';
  }

  Future<void> _ensureRoomInitialized() async {
    if (!widget.isHost) {
      if (!mounted) return;
      setState(() => _initializing = false);
      return;
    }

    if (_myUid.isEmpty) {
      // Not signed in: the rules do not let this device write the room.
      if (!mounted) return;
      setState(() => _initializing = false);
      return;
    }

    final roomSnapshot = await _roomRef.get();
    if (roomSnapshot.exists &&
        (roomSnapshot.data()?['status']?.toString() == 'playing')) {
      if (!mounted) return;
      setState(() => _initializing = false);
      return;
    }

    final players = widget.initialPlayers.isNotEmpty
        ? List<dynamic>.from(widget.initialPlayers)
        : [
            {
              'uid': _myUid,
              'name': await FirebaseDatabaseService.getUsernameForUid(
                SocketService.myFirebaseUid,
              ),
              'player_id': SocketService.myPlayerId,
              'isHost': true,
            },
          ];

    final playerOrder = <String>[];
    final playerDocs = <String, Map<String, dynamic>>{};
    for (var i = 0; i < players.length; i++) {
      final p = players[i] as dynamic;
      final uid = await _resolveUid(p, index: i);
      final name = _nameFromPlayer(p, uid: uid);
      playerOrder.add(uid);
      playerDocs[uid] = <String, dynamic>{
        'uid': uid,
        'name': name,
        'playerId': (p['playerId'] ?? p['player_id'] ?? '').toString().trim(),
        'isHost': p['isHost'] == true,
        'joinedAt': FieldValue.serverTimestamp(),
        'hand': const <Map<String, dynamic>>[],
      };
    }

    if (playerOrder.isEmpty) {
      playerOrder.add(_myUid);
      playerDocs[_myUid] = <String, dynamic>{
        'uid': _myUid,
        'name': await FirebaseDatabaseService.getUsernameForUid(
          SocketService.myFirebaseUid,
        ),
        'playerId': SocketService.myPlayerId,
        'isHost': true,
        'joinedAt': FieldValue.serverTimestamp(),
        'hand': const <Map<String, dynamic>>[],
      };
    }

    final deck = _buildDeck();
    deck.shuffle(Random());
    Map<String, dynamic> topCard = deck.removeLast();
    while (_isWild(topCard)) {
      deck.insert(0, topCard);
      deck.shuffle(Random());
      topCard = deck.removeLast();
    }

    final hands = <String, List<Map<String, dynamic>>>{};
    for (final uid in playerOrder) {
      hands[uid] = <Map<String, dynamic>>[];
      for (var i = 0; i < 7; i++) {
        hands[uid]!.add(deck.removeLast());
      }
    }

    // KIVOO_SECFIX (S3) RESIDUAL: the host deals every player's opening
    // hand here, writing other players' hand docs in the same batch. This
    // is the only way the current client-owned UNO can start a game — the
    // deal cannot be restricted to the host's own hand without breaking
    // setup. Server-side UNO must own the deal to close this.
    final batch = _db.batch();
    batch.set(_roomRef, <String, dynamic>{
      'roomCode': widget.roomCode,
      'gameType': 'UNO',
      'status': 'playing',
      'hostUid': _myUid,
      'playerOrder': playerOrder,
      'currentTurnUid': playerOrder.first,
      'direction': 1,
      'currentColor': topCard['color'],
      'currentValue': topCard['value'],
      'topCard': topCard,
      'drawPile': deck,
      'discardPile': [topCard],
      'winnerUid': '',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'expires_at': _expiresAt48h(),
    });

    for (final entry in playerDocs.entries) {
      batch.set(_playersRef.doc(entry.key), <String, dynamic>{
        ...entry.value,
        'hand': hands[entry.key] ?? const <Map<String, dynamic>>[],
        'updatedAt': FieldValue.serverTimestamp(),
        'expires_at': _expiresAt48h(),
      });
    }

    await batch.commit();

    if (!mounted) return;
    setState(() => _initializing = false);
  }

  List<Map<String, dynamic>> _buildDeck() {
    final colors = ['red', 'yellow', 'green', 'blue'];
    final deck = <Map<String, dynamic>>[];
    var id = 0;

    for (final color in colors) {
      deck.add(_card(id++, color, '0'));
      for (var n = 1; n <= 9; n++) {
        deck.add(_card(id++, color, '$n'));
        deck.add(_card(id++, color, '$n'));
      }
      for (var i = 0; i < 2; i++) {
        deck.add(_card(id++, color, 'skip'));
        deck.add(_card(id++, color, 'reverse'));
        deck.add(_card(id++, color, 'draw2'));
      }
    }

    for (var i = 0; i < 4; i++) {
      deck.add(_card(id++, 'wild', 'wild'));
      deck.add(_card(id++, 'wild', 'wild_draw4'));
    }

    return deck;
  }

  Map<String, dynamic> _card(int id, String color, String value) =>
      <String, dynamic>{'id': 'c$id', 'color': color, 'value': value};

  bool _isWild(Map<String, dynamic> card) {
    final color = card['color']?.toString() ?? '';
    return color == 'wild';
  }

  bool _isPlayable({
    required Map<String, dynamic> card,
    required Map<String, dynamic> room,
  }) {
    final color = card['color']?.toString() ?? '';
    final value = card['value']?.toString() ?? '';
    final currentColor = room['currentColor']?.toString() ?? '';
    final currentValue = room['currentValue']?.toString() ?? '';

    if (color == 'wild') return true;
    return color == currentColor || value == currentValue;
  }

  Future<String?> _chooseColor() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: widget.isDarkMode
              ? KivooTheme.panelDark
              : KivooTheme.inkOnDark,
          title: const Text('Choose a color'),
          content: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _colorButton(dialogContext, 'red', KivooTheme.errorMaterial),
              _colorButton(dialogContext, 'yellow', KivooTheme.amberMaterial),
              _colorButton(dialogContext, 'green', KivooTheme.successMaterial),
              _colorButton(dialogContext, 'blue', KivooTheme.blueMaterial),
            ],
          ),
        );
      },
    );
    return selected;
  }

  Widget _colorButton(BuildContext context, String value, Color color) {
    return InkWell(
      onTap: () => Navigator.pop(context, value),
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(KivooTheme.rMd),
        ),
        child: Center(
          child: Text(
            value.toUpperCase(),
            style: const TextStyle(
              color: KivooTheme.inkOnDark,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }

  int _nextIndex(int currentIndex, int step, int direction, int length) {
    final raw = currentIndex + (step * direction);
    final result = raw % length;
    return result < 0 ? result + length : result;
  }

  Future<void> _drawAndEndTurn(
    Map<String, dynamic> room,
    Map<String, dynamic> myPlayerDoc,
  ) async {
    final myUid = _myUid;
    final order = List<String>.from(room['playerOrder'] ?? const []);
    if (order.isEmpty || room['currentTurnUid']?.toString() != myUid) {
      return;
    }

    final myIndex = order.indexOf(myUid);
    if (myIndex < 0) return;

    await _db.runTransaction((transaction) async {
      final roomSnap = await transaction.get(_roomRef);
      final roomData = roomSnap.data() ?? <String, dynamic>{};
      if (roomData['status']?.toString() != 'playing') return;
      if (roomData['currentTurnUid']?.toString() != myUid) return;

      final playerRef = _playersRef.doc(myUid);
      final playerSnap = await transaction.get(playerRef);
      final playerData = playerSnap.data() ?? <String, dynamic>{};
      final hand = List<Map<String, dynamic>>.from(
        (playerData['hand'] ?? const <dynamic>[]).cast<dynamic>(),
      );
      final drawPile = List<Map<String, dynamic>>.from(
        (roomData['drawPile'] ?? const <dynamic>[]).cast<dynamic>(),
      );
      final discardPile = List<Map<String, dynamic>>.from(
        (roomData['discardPile'] ?? const <dynamic>[]).cast<dynamic>(),
      );

      if (drawPile.isEmpty) {
        if (discardPile.length <= 1) return;
        final top = discardPile.removeLast();
        drawPile.addAll(discardPile);
        drawPile.shuffle(Random());
        discardPile
          ..clear()
          ..add(top);
      }

      if (drawPile.isEmpty) return;

      hand.add(drawPile.removeLast());
      final orderList = List<String>.from(roomData['playerOrder'] ?? const []);
      final direction = ((roomData['direction'] as num?)?.toInt() ?? 1);
      final nextTurnUid = orderList.isNotEmpty
          ? orderList[_nextIndex(myIndex, 1, direction, orderList.length)]
          : myUid;

      // KIVOO_SECFIX (S3): this write touches ONLY the current player's
      // own hand doc (playerRef is _playersRef.doc(myUid)).
      transaction.update(playerRef, {
        'hand': hand,
        'updatedAt': FieldValue.serverTimestamp(),
        'expires_at': _expiresAt48h(),
      });
      transaction.update(_roomRef, {
        'drawPile': drawPile,
        'discardPile': discardPile,
        'currentTurnUid': nextTurnUid,
        'updatedAt': FieldValue.serverTimestamp(),
        'expires_at': _expiresAt48h(),
      });
    });
  }

  Future<void> _playCard(Map<String, dynamic> card) async {
    final roomSnap = await _roomRef.get();
    if (!roomSnap.exists) return;
    final room = roomSnap.data() ?? <String, dynamic>{};
    if (room['status']?.toString() != 'playing') return;
    if (room['currentTurnUid']?.toString() != _myUid) return;
    if (!_isPlayable(card: card, room: room)) return;

    String? chosenColor;
    if (_isWild(card)) {
      chosenColor = await _chooseColor();
      if (chosenColor == null) return;
    }

    await _db.runTransaction((transaction) async {
      final roomDoc = await transaction.get(_roomRef);
      final roomData = roomDoc.data() ?? <String, dynamic>{};
      if (roomData['status']?.toString() != 'playing') return;
      if (roomData['currentTurnUid']?.toString() != _myUid) return;

      final playerRef = _playersRef.doc(_myUid);
      final playerDoc = await transaction.get(playerRef);
      final playerData = playerDoc.data() ?? <String, dynamic>{};
      final hand = List<Map<String, dynamic>>.from(
        (playerData['hand'] ?? const <dynamic>[]).cast<dynamic>(),
      );
      final handIndex = hand.indexWhere((c) => c['id'] == card['id']);
      if (handIndex < 0) return;

      final order = List<String>.from(roomData['playerOrder'] ?? const []);
      if (order.isEmpty) return;
      final currentIndex = order.indexOf(_myUid);
      if (currentIndex < 0) return;

      final drawPile = List<Map<String, dynamic>>.from(
        (roomData['drawPile'] ?? const <dynamic>[]).cast<dynamic>(),
      );
      final discardPile = List<Map<String, dynamic>>.from(
        (roomData['discardPile'] ?? const <dynamic>[]).cast<dynamic>(),
      );
      final direction = ((roomData['direction'] as num?)?.toInt() ?? 1);
      var nextDirection = direction;
      var steps = 1;

      hand.removeAt(handIndex);

      final playedCard = Map<String, dynamic>.from(card);
      if (_isWild(playedCard)) {
        playedCard['chosenColor'] = chosenColor;
        playedCard['color'] = 'wild';
      }
      discardPile.add(playedCard);

      final value = playedCard['value']?.toString() ?? '';
      final currentColor = _isWild(playedCard)
          ? (chosenColor ?? 'red')
          : playedCard['color']?.toString() ?? 'red';

      if (value == 'reverse') {
        nextDirection = -direction;
      } else if (value == 'skip' || value == 'draw2' || value == 'wild_draw4') {
        steps = 2;
      }

      final nextIndex = _nextIndex(
        currentIndex,
        steps,
        nextDirection,
        order.length,
      );
      final nextTurnUid = order[nextIndex];

      if (value == 'draw2' || value == 'wild_draw4') {
        final drawCount = value == 'wild_draw4' ? 4 : 2;
        // KIVOO_UNO_DRAW_TARGET_FIX: in a two-player game stepping 2 lands
        // back on the player who played the card, so the penalty went to their
        // own hand and was then overwritten by their own hand write - the
        // cards left the draw pile and reached nobody. The penalty always goes
        // to the next player in turn order; only the turn itself skips.
        final targetUid =
            order[_nextIndex(currentIndex, 1, nextDirection, order.length)];
        final targetRef = _playersRef.doc(targetUid);
        final targetDoc = await transaction.get(targetRef);
        final targetData = targetDoc.data() ?? <String, dynamic>{};
        final targetHand = List<Map<String, dynamic>>.from(
          (targetData['hand'] ?? const <dynamic>[]).cast<dynamic>(),
        );

        for (var i = 0; i < drawCount; i++) {
          if (drawPile.isEmpty) {
            if (discardPile.length > 1) {
              final top = discardPile.removeLast();
              drawPile.addAll(discardPile);
              drawPile.shuffle(Random());
              discardPile
                ..clear()
                ..add(top);
            }
          }
          if (drawPile.isEmpty) break;
          targetHand.add(drawPile.removeLast());
        }

        // KIVOO_SECFIX (S3) RESIDUAL: this writes the NEXT player's hand
        // doc (the draw2/wild_draw4 penalty). It is required for the
        // penalty cards to land anywhere — restricting it to the current
        // player's own hand would make the drawn cards vanish (the earlier
        // KIVOO_UNO_DRAW_TARGET_FIX). Only server-side UNO removes this.
        transaction.update(targetRef, {
          'hand': targetHand,
          'updatedAt': FieldValue.serverTimestamp(),
          'expires_at': _expiresAt48h(),
        });
      }

      // KIVOO_SECFIX (S3): this write touches ONLY the current player's
      // own hand doc (playerRef is _playersRef.doc(_myUid)).
      transaction.update(playerRef, {
        'hand': hand,
        'updatedAt': FieldValue.serverTimestamp(),
        'expires_at': _expiresAt48h(),
      });

      final finished = hand.isEmpty;
      transaction.update(_roomRef, {
        'drawPile': drawPile,
        'discardPile': discardPile,
        'currentColor': currentColor,
        'currentValue': value,
        'currentTurnUid': finished ? _myUid : nextTurnUid,
        'direction': nextDirection,
        'status': finished ? 'finished' : 'playing',
        'winnerUid': finished ? _myUid : '',
        'updatedAt': FieldValue.serverTimestamp(),
        if (finished) 'ended_at': FieldValue.serverTimestamp(),
        'expires_at': _expiresAt48h(),
      });
    });
  }

  static const List<String> _reactionChoices = <String>[
    '👍',
    '😂',
    '😮',
    '😡',
    '😭',
    '🔥',
  ];

  void _showReaction(String emoji, String name) {
    if (!mounted || emoji.isEmpty) return;
    _reactionTimer?.cancel();
    setState(() {
      _reactionEmoji = emoji;
      _reactionName = name;
      _reactionVisible = true;
    });
    _reactionTimer = Timer(const Duration(milliseconds: 2200), () {
      if (!mounted) return;
      setState(() => _reactionVisible = false);
    });
  }

  /// Sends a quick reaction to everyone in the room. It is a normal room
  /// write, so it also refreshes the room's 48 hour expiry.
  Future<void> _sendReaction(String emoji) async {
    _showReaction(emoji, _myName);
    WePlayService.record('react');
    try {
      await _roomRef.update(<String, dynamic>{
        'reaction': <String, dynamic>{
          'id': '${_myUid}_${DateTime.now().millisecondsSinceEpoch}',
          'uid': _myUid,
          'name': _myName,
          'emoji': emoji,
          'at': FieldValue.serverTimestamp(),
        },
        'expires_at': _expiresAt48h(),
      });
    } catch (_) {
      // A reaction is decoration: if the write fails, nothing else breaks.
    }
  }

  void _toast(String message) {
    if (!mounted || message.trim().isEmpty) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  static const List<String> _reportReasonsAr = <String>[
    'اسم أو كلام مسيء',
    'غش أو تلاعب في اللعبة',
    'مضايقة',
    'حاجة تانية',
  ];
  static const List<String> _reportReasonsEn = <String>[
    'Offensive name or language',
    'Cheating in the game',
    'Harassment',
    'Something else',
  ];

  /// Report or block another player. Blocking keeps the uid in my own profile,
  /// so it needs no extra collection; reports go to the reports collection
  /// that only the owner reads from the console.
  Future<void> _openPlayerActions(String uid, String name) async {
    if (uid.isEmpty || uid == _myUid) return;
    final isArabic = widget.currentLanguage != 'English';
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? UnoPalette.tableStart
          : KivooTheme.inkOnDark,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                name.isEmpty ? (isArabic ? 'لاعب' : 'Player') : name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              leading: const Icon(
                Icons.flag_rounded,
                color: KivooTheme.warningMaterial,
              ),
              title: Text(isArabic ? 'بلّغ عن اللاعب' : 'Report player'),
              onTap: () => Navigator.pop(sheetContext, 'report'),
            ),
            ListTile(
              leading: const Icon(
                Icons.block_rounded,
                color: KivooTheme.errorAccent,
              ),
              title: Text(isArabic ? 'احظر اللاعب' : 'Block player'),
              onTap: () => Navigator.pop(sheetContext, 'block'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final myUid = SocketService.myFirebaseUid;
    if (action == 'block') {
      await FirebaseDatabaseService.blockUser(myUid, uid);
      _toast(isArabic ? 'اللاعب اتحظر' : 'Player blocked');
      return;
    }
    if (action != 'report') return;
    final reasons = isArabic ? _reportReasonsAr : _reportReasonsEn;
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(isArabic ? 'سبب البلاغ' : 'Why are you reporting?'),
        children: [
          for (final r in reasons)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, r),
              child: Text(r),
            ),
        ],
      ),
    );
    if (!mounted || reason == null || reason.trim().isEmpty) return;
    await FirebaseDatabaseService.reportPlayer(
      reporterUid: myUid,
      reportedUid: uid,
      reportedName: name,
      reason: reason,
    );
    _toast(isArabic ? 'شكرًا، البلاغ وصل' : 'Thanks, report sent');
  }

  /// Rematch: puts the room back into its waiting state so the host can press
  /// Start again. Nothing here starts a game; every player's screen returns to
  /// the room lobby and waits for the host.
  Future<void> _requestRematch() async {
    if (_rematchOpening) return;
    _rematchOpening = true;
    try {
      await _roomRef.update(<String, dynamic>{
        'status': 'lobby',
        'winnerUid': '',
        'currentTurnUid': '',
        'updatedAt': FieldValue.serverTimestamp(),
        'expires_at': _expiresAt48h(),
      });
    } catch (_) {
      // The room may already be gone (or the player lost write access):
      // fall through to the lobby anyway, nothing is lost by trying.
    }
    _openRoomLobby();
  }

  /// Arms (or cancels) the opponent-left grace timer. Called once per
  /// players snapshot, after the frame, so the build stays side-effect
  /// free. The timer only starts once this client has seen two or more
  /// players, so the host's seeding moment cannot trip it.
  void _armOpponentLeftTimer({
    required bool opponentLeftNow,
    required bool sawTwoPlayers,
  }) {
    if (opponentLeftNow) _opponentLeftNow = true;
    if (sawTwoPlayers) _sawTwoPlayers = true;
    if (_opponentLeftConfirmed) return;
    if (opponentLeftNow && _sawTwoPlayers) {
      _opponentLeftTimer ??= Timer(
        const Duration(seconds: 3),
        _confirmOpponentLeft,
      );
    } else {
      _opponentLeftTimer?.cancel();
      _opponentLeftTimer = null;
      _opponentLeftNow = false;
    }
  }

  /// The opponent leaving is confirmed: the shortfall survived the grace
  /// timer, so the board is replaced by the end-state overlay instead of
  /// sitting stuck on "Your turn". Best effort, the room doc is also
  /// marked 'abandoned' so every client (and a fresh joiner) sees a
  /// terminal state instead of a 'playing' room with one player. A guest
  /// cannot write the room doc, so the write may fail silently; the
  /// overlay shows either way.
  void _confirmOpponentLeft() {
    _opponentLeftTimer = null;
    if (!mounted || _opponentLeftConfirmed) return;
    if (!_opponentLeftNow || !_sawTwoPlayers) return;
    setState(() => _opponentLeftConfirmed = true);
    if (!_abandonWriteDone) {
      _abandonWriteDone = true;
      unawaited(
        _roomRef
            .update(<String, dynamic>{
              'status': 'abandoned',
              'currentTurnUid': '',
              'updatedAt': FieldValue.serverTimestamp(),
              'expires_at': _expiresAt48h(),
            })
            .catchError((_) {}),
      );
    }
  }

  /// Find a new opponent: leave this room, then pop back to the home
  /// screen, where Create / Join starts a fresh room. The lobby was
  /// replaced by this screen (pushReplacement), so one pop lands on home.
  Future<void> _findNewOpponent() async {
    await _leaveRoom();
    if (mounted) Navigator.of(context).pop();
  }

  final Map<String, String> _knownNames = <String, String>{};

  /// Leaving mid-game is a resignation: ask first, then drop the player so the
  /// room drops below two players and the opponent's screen ends the game
  /// instead of waiting forever on someone who is already gone.
  Future<void> _confirmLeave() async {
    final isArabic = widget.currentLanguage != 'English';
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(isArabic ? 'تطلع من اللعبة؟' : 'Leave the game?'),
        content: Text(
          isArabic ? 'الخروج يُحسب انسحاب.' : 'Leaving counts as resignation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(isArabic ? 'إلغاء' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(isArabic ? 'اطلع' : 'Leave'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _leaveRoom();
    if (mounted) Navigator.pop(context);
  }

  bool _repairingTurn = false;

  /// Keeps the turn on a player who is actually in the room. Runs on the
  /// clients that are still there, because the client that left is the one that
  /// cannot be trusted to finish the job.
  Future<void> _ensureTurnOwner(
    List<Map<String, dynamic>> players, {
    required String status,
    required String currentTurnUid,
  }) async {
    if (status != 'playing' || players.length < 2 || _repairingTurn) return;
    final ids = players
        .map((p) => p['id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toList();
    if (ids.length < 2 || ids.contains(currentTurnUid)) return;
    _repairingTurn = true;
    try {
      await _db.runTransaction((transaction) async {
        final snapshot = await transaction.get(_roomRef);
        final room = snapshot.data();
        if (room == null) return;
        if ((room['status']?.toString() ?? '') != 'playing') return;
        final turn = room['currentTurnUid']?.toString() ?? '';
        final order = List<String>.from(
          (room['playerOrder'] ?? const <dynamic>[]).cast<dynamic>(),
        ).where(ids.contains).toList();
        if (order.isEmpty || order.contains(turn)) return;
        transaction.update(_roomRef, {
          'currentTurnUid': order.first,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (_) {
      // Best effort: a guest may not be allowed to write the room doc. The host
      // client runs the same repair, and its write is allowed.
    } finally {
      _repairingTurn = false;
    }
  }

  String _colorLabel(String color, {required bool isArabic}) {
    switch (color.toLowerCase()) {
      case 'red':
        return isArabic ? 'أحمر' : 'Red';
      case 'blue':
        return isArabic ? 'أزرق' : 'Blue';
      case 'green':
        return isArabic ? 'أخضر' : 'Green';
      case 'yellow':
        return isArabic ? 'أصفر' : 'Yellow';
      default:
        return color;
    }
  }

  /// Leaves the game screen for the room's waiting page without leaving the
  /// room: the player doc and the socket room membership stay as they are.
  void _openRoomLobby() {
    if (!mounted) return;
    _rematchOpening = true;
    _hasLeftRoom = true; // keep the room and the player doc intact
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => GameLobbyScreen(
          roomCode: widget.roomCode,
          game: 'UNO',
          playerName: _myName,
          isHost: widget.isHost,
          initialPlayers: widget.initialPlayers
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList(),
          initialRoomConfig: const <String, dynamic>{
            'gameType': 'UNO',
            'maxPlayers': 4,
          },
          initialMaxPlayers: 4,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  Future<void> _leaveRoom() async {
    if (_myUid.isEmpty || _leavingRoom || _hasLeftRoom) return;
    _leavingRoom = true;
    try {
      await _db.runTransaction((transaction) async {
        final roomSnapshot = await transaction.get(_roomRef);
        final room = roomSnapshot.data();
        final playerRef = _playersRef.doc(_myUid);

        if (room == null) {
          transaction.delete(playerRef);
          return;
        }

        final order = List<String>.from(
          (room['playerOrder'] ?? const <dynamic>[]).cast<dynamic>(),
        )..remove(_myUid);
        final currentTurn = room['currentTurnUid']?.toString() ?? '';
        final nextTurn = currentTurn == _myUid && order.length >= 2
            ? order.first
            : currentTurn;

        transaction.delete(playerRef);
        transaction.update(_roomRef, {
          'playerOrder': order,
          'currentTurnUid': order.length >= 2 ? nextTurn : '',
          'status': order.length >= 2 ? 'playing' : 'abandoned',
          'winnerUid': '',
          'updatedAt': FieldValue.serverTimestamp(),
          'expires_at': _expiresAt48h(),
        });
      });
      _hasLeftRoom = true;
    } finally {
      _leavingRoom = false;
    }
  }

  String _playerName(
    List<Map<String, dynamic>> players,
    String uid, {
    required bool isArabic,
  }) {
    if (uid == _myUid) return isArabic ? 'أنت' : 'You';
    for (final player in players) {
      if (player['id']?.toString() == uid) {
        final name = player['name']?.toString().trim() ?? '';
        if (name.isNotEmpty) return name;
      }
    }
    final known = _knownNames[uid];
    if (known != null && known.isNotEmpty) return known;
    return isArabic ? 'لاعب آخر' : 'Another player';
  }

  String _cardLabel(Map<String, dynamic> card) {
    final value = card['value']?.toString() ?? '';
    switch (value) {
      case 'skip':
        return 'SKIP';
      case 'reverse':
        return 'REV';
      case 'draw2':
        return '+2';
      case 'wild':
        return 'WILD';
      case 'wild_draw4':
        return '+4';
      default:
        return value.toUpperCase();
    }
  }

  Color _cardColor(Map<String, dynamic> card) {
    switch (card['color']?.toString()) {
      case 'red':
        return KivooTheme.errorMaterial;
      case 'yellow':
        return KivooTheme.amberMaterial;
      case 'green':
        return KivooTheme.successMaterial;
      case 'blue':
        return KivooTheme.blueMaterial;
      default:
        return KivooTheme.deepPurple;
    }
  }

  Color _secondaryCardColor(Map<String, dynamic> card) {
    switch (card['color']?.toString()) {
      case 'red':
        return KivooTheme.errorDeep;
      case 'yellow':
        return KivooTheme.goldDark;
      case 'green':
        return KivooTheme.successDeep;
      case 'blue':
        return KivooTheme.blueDeep;
      default:
        return KivooTheme.violetInk;
    }
  }

  Color _cardTextColor(Map<String, dynamic> card) {
    final color = card['color']?.toString() ?? '';
    return color == 'yellow' ? KivooTheme.inkBlack : KivooTheme.inkOnDark;
  }

  Widget _buildTablePile({
    required List<Map<String, dynamic>> discardPile,
    required bool compact,
  }) {
    final visible = discardPile.isNotEmpty
        ? discardPile.take(5).toList()
        : <Map<String, dynamic>>[];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      child: Stack(
        key: ValueKey(
          discardPile.isEmpty ? 'empty' : discardPile.last['id'] ?? 'pile',
        ),
        alignment: Alignment.center,
        children: [
          for (int i = 0; i < visible.length; i++)
            Positioned(
              left: i * 10.0,
              top: i * 8.0,
              child: Transform.rotate(
                angle: (i - (visible.length - 1) / 2) * 0.08,
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 260),
                  scale: i == visible.length - 1 ? 1.0 : 0.96,
                  child: _buildUnoCardVisual(
                    visible[i],
                    playable: false,
                    compact: compact,
                    tableStyle: true,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  Widget _buildUnoCardVisual(
    Map<String, dynamic> card, {
    required bool playable,
    required bool compact,
    bool tableStyle = false,
  }) {
    return UnoCardFace(
      color: card['color']?.toString() ?? 'wild',
      value: card['value']?.toString() ?? '',
      width: compact ? 74.0 : 96.0,
      dimmed: !playable && !tableStyle,
      lifted: playable,
    );
  }

  Widget _miniMark(String label, Color textColor) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: KivooTheme.inkOnDark.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Center(
        child: Text(
          label.length > 2 ? label.substring(0, 1).toUpperCase() : label,
          style: TextStyle(
            color: textColor,
            fontSize: 10,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  Widget _buildDeckButton({
    required bool canAct,
    required int count,
    required VoidCallback? onPressed,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 78,
      height: 112,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: canAct
              ? const [KivooTheme.violet, KivooTheme.violetRoyal]
              : const [UnoPalette.zincStart, UnoPalette.zincEnd],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: (canAct ? KivooTheme.violet : KivooTheme.inkBlack)
                .withValues(alpha: canAct ? 0.38 : 0.2),
            blurRadius: canAct ? 18 : 10,
            offset: const Offset(0, 8),
          ),
        ],
        border: Border.all(
          color: KivooTheme.inkOnDark.withValues(alpha: canAct ? 0.7 : 0.2),
          width: 1.1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onPressed,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: 8,
                top: 8,
                child: Transform.rotate(
                  angle: -0.3,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: KivooTheme.inkOnDark.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.auto_awesome,
                        size: 14,
                        color: KivooTheme.inkOnDark,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.style_rounded,
                        color: KivooTheme.inkOnDark,
                        size: 22,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'DRAW',
                        style: const TextStyle(
                          color: KivooTheme.inkOnDark,
                          fontWeight: FontWeight.w900,
                          fontSize: 11,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$count',
                        style: const TextStyle(
                          color: KivooTheme.inkOnDark,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = widget.currentLanguage != 'English';
    final bg = KivooTheme.backgroundFor(widget.isDarkMode);
    final textColor = widget.isDarkMode
        ? KivooTheme.inkOnDark
        : KivooTheme.inkOnLight87;

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) {
            // The leave starts here, before dispose runs: the transaction is
            // already in flight while the route closes. _leaveRoom is
            // guarded (_leavingRoom/_hasLeftRoom), so the call _confirmLeave
            // already made is a harmless no-op here.
            unawaited(_leaveRoom());
          } else {
            _confirmLeave();
          }
        },
        child: Scaffold(
          backgroundColor: bg,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              'UNO',
              style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
            ),
            centerTitle: true,
            leading: IconButton(
              icon: Icon(Icons.arrow_back, color: textColor),
              onPressed: _confirmLeave,
            ),
          ),
          body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: _roomRef.snapshots(),
            builder: (context, roomSnapshot) {
              if (roomSnapshot.hasError) {
                return _buildRoomFallback(
                  title: isArabic ? 'فشل تحميل الغرفة' : 'Room load failed',
                  message: isArabic
                      ? 'حدثت مشكلة في الاتصال بالغرفة. حاول مرة أخرى.'
                      : 'The room connection failed. Please try again.',
                );
              }
              if (!roomSnapshot.hasData || _initializing) {
                return const Center(
                  child: CircularProgressIndicator(
                    color: KivooTheme.glassViolet,
                  ),
                );
              }
              if (!roomSnapshot.data!.exists) {
                return _buildRoomFallback(
                  title: isArabic ? 'الغرفة غير جاهزة' : 'Room not ready',
                  message: isArabic
                      ? 'الرجاء الانتظار أو العودة إلى القائمة.'
                      : 'Please wait or return to the menu.',
                );
              }

              final room = roomSnapshot.data!.data() ?? <String, dynamic>{};
              final status = room['status']?.toString() ?? 'playing';
              final winnerUid = room['winnerUid']?.toString() ?? '';
              final currentTurnUid = room['currentTurnUid']?.toString() ?? '';
              final currentColor = room['currentColor']?.toString() ?? 'red';
              final currentValue = room['currentValue']?.toString() ?? '';
              final drawPile = List<Map<String, dynamic>>.from(
                (room['drawPile'] ?? const <dynamic>[]).cast<dynamic>(),
              );
              final discardPile = List<Map<String, dynamic>>.from(
                (room['discardPile'] ?? const <dynamic>[]).cast<dynamic>(),
              );
              final topCard = discardPile.isNotEmpty
                  ? discardPile.last
                  : <String, dynamic>{
                      'color': currentColor,
                      'value': currentValue,
                    };

              return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _playersRef.orderBy('joinedAt').snapshots(),
                builder: (context, playersSnapshot) {
                  if (playersSnapshot.hasError) {
                    return _buildRoomFallback(
                      title: isArabic
                          ? 'فشل تحميل اللاعبين'
                          : 'Players failed to load',
                      message: isArabic
                          ? 'لا يمكن تحميل بيانات اللاعبين الآن.'
                          : 'Players data could not be loaded right now.',
                    );
                  }
                  final players =
                      playersSnapshot.data?.docs
                          .map((doc) => {'id': doc.id, ...doc.data()})
                          .toList() ??
                      const [];
                  for (final p in players) {
                    final pid = p['id']?.toString() ?? '';
                    final pname = p['name']?.toString().trim() ?? '';
                    if (pid.isNotEmpty && pname.isNotEmpty) {
                      _knownNames[pid] = pname;
                    }
                  }
                  final myDoc = playersSnapshot.data?.docs
                      .where((doc) => doc.id == _myUid)
                      .toList();
                  final myHand = myDoc != null && myDoc.isNotEmpty
                      ? List<Map<String, dynamic>>.from(
                          (myDoc.first.data()['hand'] ?? const <dynamic>[])
                              .cast<dynamic>(),
                        )
                      : <Map<String, dynamic>>[];

                  // A player who leaves mid-game deletes their own player doc.
                  // The room status can lag, and a guest cannot always write it,
                  // so the remaining player treats "fewer than two players while
                  // the game is playing" as the opponent having resigned.
                  final opponentLeft =
                      status == 'playing' && players.length < 2;
                  // The leaver's own client is not trusted to advance the turn:
                  // a guest cannot always write the room doc. Whoever is still
                  // here repairs a turn that points at a player who is gone, so
                  // a 3- or 4-player room cannot stall whichever seat empties.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    _armOpponentLeftTimer(
                      opponentLeftNow: opponentLeft,
                      sawTwoPlayers: players.length >= 2,
                    );
                    _ensureTurnOwner(
                      players.cast<Map<String, dynamic>>(),
                      status: status,
                      currentTurnUid: currentTurnUid,
                    );
                  });
                  final canAct =
                      status == 'playing' && currentTurnUid == _myUid;
                  final currentTurnName = _playerName(
                    players.cast<Map<String, dynamic>>(),
                    currentTurnUid,
                    isArabic: isArabic,
                  );

                  return SafeArea(
                    child: UnoTable(
                      isArabic: isArabic,
                      isDarkMode: widget.isDarkMode,
                      myName: _playerName(
                        players.cast<Map<String, dynamic>>(),
                        _myUid,
                        isArabic: isArabic,
                      ),
                      opponentName: players
                          .where(
                            (p) => (p['id']?.toString() ?? '') != _myUid,
                          )
                          .map((p) => (p['name'] ?? '').toString())
                          .firstWhere(
                            (n) => n.isNotEmpty,
                            orElse: () => isArabic ? 'Ø§ÙØ®ØµÙ' : 'Opponent',
                          ),
                      opponentCount: players
                          .where(
                            (p) => (p['id']?.toString() ?? '') != _myUid,
                          )
                          .map(
                            (p) => p['hand'] is List
                                ? (p['hand'] as List).length
                                : 0,
                          )
                          .fold<int>(0, (a, b) => a + b),
                      myHand: myHand,
                      topColor: topCard['color']?.toString() ?? currentColor,
                      topValue: topCard['value']?.toString() ?? currentValue,
                      currentColor: currentColor,
                      drawCount: drawPile.length,
                      canAct: canAct,
                      status: status,
                      winnerName: _playerName(
                        players.cast<Map<String, dynamic>>(),
                        winnerUid,
                        isArabic: isArabic,
                      ),
                      opponentLeft: opponentLeft,
                      // The opponent leaving is an end state, not a banner:
                      // confirmed by the grace timer above, or the room was
                      // already marked 'abandoned' by the leaver's client.
                      opponentGone:
                          _opponentLeftConfirmed || status == 'abandoned',
                      onFindNewOpponent: _findNewOpponent,
                      isPlayable: (card) => _isPlayable(card: card, room: room),
                      onPlay: (card) => _playCard(card),
                      onDraw: () => _drawAndEndTurn(
                        room,
                        myDoc?.first.data() ?? <String, dynamic>{},
                      ),
                      onReaction: (emoji) => _sendReaction(emoji),
                      onRematch: _requestRematch,
                      onLeave: _confirmLeave,
                      reactions: _reactionChoices,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildRoomFallback({required String title, required String message}) {
    return SafeArea(
      child: Container(
        width: double.infinity,
        height: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: widget.isDarkMode
                ? [KivooTheme.bgDark, UnoPalette.bgEnd]
                : [UnoPalette.bgLightStart, UnoPalette.bgLightEnd],
          ),
        ),
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: widget.isDarkMode
                  ? KivooTheme.inkOnDark.withValues(alpha: 0.04)
                  : KivooTheme.inkOnDark.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(KivooTheme.rXl),
              border: Border.all(
                color: KivooTheme.inkOnDark.withValues(alpha: 0.12),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.pending_rounded,
                  size: 54,
                  color: KivooTheme.violet,
                ),
                const SizedBox(height: 18),
                Text(
                  title,
                  style: TextStyle(
                    color: widget.isDarkMode
                        ? KivooTheme.inkOnDark
                        : KivooTheme.inkOnLight87,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: widget.isDarkMode
                        ? KivooTheme.inkOnDark70
                        : KivooTheme.inkOnLight54,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: const Text('Back'),
                    ),
                    const SizedBox(width: KivooSpacing.md),
                    OutlinedButton.icon(
                      onPressed: () => setState(() {}),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statCard({
    required String label,
    required String value,
    required Color color,
    required Color textColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(KivooSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(KivooTheme.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: textColor.withValues(alpha: 0.65),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }
}
