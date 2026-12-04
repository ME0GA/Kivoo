import '../../widgets/uno_table.dart';
import '../../widgets/uno_card_face.dart';
import '../../services/uno_online.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kivoo/services/sound_manager.dart';
import '../../services/firebase_database_service.dart';
import '../../utils/kivoo_log.dart';
import '../../services/weplay.dart';
import '../../services/player_stats.dart';
import '../../services/socket_service.dart';
import '../tile_match/tile_match_lobby_screen.dart';
import '../../widgets/app_banner.dart';
import '../../config/app_theme.dart';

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
  // KIVOO_UNO_SERVER (S3): UNO state is authoritative on Mega_Server
  // (unoOnline.js). This screen holds no deck, no hands and no Firestore
  // room: it renders the per-viewer state the server broadcasts over the
  // socket (UnoOnline) and sends intents only (play / draw / leave /
  // reaction / rematch). No uno_rooms document is created, read or written
  // here any more; the old client-side deal, transactions and cleanup are
  // gone with the Firestore paths.
  UnoOnline? _uno;
  UnoServerState? _state;
  bool _initializing = true;
  bool _leavingRoom = false;
  bool _hasLeftRoom = false;

  /// True while a rematch is taking this player back to the room's waiting
  /// page, so dispose() does not treat it as leaving the room.
  bool _rematchOpening = false;

  /// Quick reactions: whoever reacted last is shown for a couple of seconds
  /// on every screen in the room. Reactions arrive on 'unoReaction' from
  /// the server, so this needs no extra listener and no extra collection.
  String _lastReactionId = '';
  String _reactionEmoji = '';
  String _reactionName = '';
  bool _reactionVisible = false;
  Timer? _reactionTimer;
  String _myName = '';

  /// The finished game is recorded once per game on each device.
  bool _recordedResult = false;

  /// Stored once so removeReconnectListener gets the same closure that
  /// addReconnectListener got.
  late final void Function() _reconnectListener = _syncUno;

  @override
  void initState() {
    super.initState();
    SoundManager.stopMusic();
    // The server dealt the hands when the host started the game
    // (startGame / launchGame); this screen only asks for the state.
    SocketService.ensureConnected();
    final uno = UnoOnline(
      roomCode: widget.roomCode,
      socket: SocketService.socket,
    );
    _uno = uno;
    uno.onState = _handleUnoState;
    uno.onReaction = (id, name, emoji) {
      if (id.isNotEmpty && id != _lastReactionId) {
        _lastReactionId = id;
        _showReaction(emoji, name);
      }
    };
    uno.onRematch = (_) {
      if (!_rematchOpening) _openRoomLobby();
    };
    uno.onError = (message) {
      if (!mounted || _state != null) return;
      if (message == 'no room' || message == 'not in room') {
        // No engine room for this code (old server, or the game was never
        // started): stop spinning and show the not-ready fallback, whose
        // Retry re-syncs.
        setState(() => _initializing = false);
      } else if (message.isNotEmpty) {
        _toast(message);
      }
    };
    uno.attach();
    SocketService.addReconnectListener(_reconnectListener);
    _syncUno();
    // Rematch: any player can send the room back to its waiting page, and
    // everyone still in the game follows them there.
    FirebaseDatabaseService.getUsernameForUid(SocketService.myFirebaseUid).then(
      (name) {
        if (mounted && name.trim().isNotEmpty) _myName = name.trim();
      },
    ).catchError((e) {
      kivooLogError('UnoGameScreen username lookup', e);
    });
  }

  /// (Re-)asks the server for this room's state. The socket may not be
  /// connected yet when the screen opens; the reconnect listener covers
  /// that case, and the not-ready fallback offers a manual Retry.
  void _syncUno() {
    if (!mounted) return;
    _uno?.sync();
  }

  void _handleUnoState(UnoServerState state) {
    if (!mounted) return;
    setState(() {
      _state = state;
      _initializing = false;
    });
    if (state.status == 'finished') {
      final winner = state.winnerUid;
      if (winner.isNotEmpty && !_recordedResult) {
        _recordedResult = true;
        // KIVOO_SECFIX (S1): the win is client-declared from the room
        // state — see PlayerStats.recordCurrentGame. Untrusted until
        // the server verifies UNO outcomes.
        PlayerStats.recordCurrentGame(won: winner == _myKey, game: 'uno');
      }
    }
  }

  @override
  void dispose() {
    // Local resources only. The Firestore leave is started earlier — the
    // AppBar back button awaits it, and the PopScope below fires it on a
    // system back — so dispose must not start async work that may not
    // complete once the widget is gone. (The rematch path sets
    // _hasLeftRoom, so _leaveRoom would have been a no-op here anyway.)
    _uno?.detach();
    SocketService.removeReconnectListener(_reconnectListener);
    _reactionTimer?.cancel();
    // The music stays off here: it only comes back on the home screen, which
    // resumes it when the screens above it have closed.
    super.dispose();
  }

  /// The key the server knows this player by: the verified Firebase uid
  /// when signed in, else the live socket id (the same key the server
  /// deals to a guest). The turn, the order and the winner in the server
  /// state are all keys, so this is what the screen compares against.
  String get _myUid => SocketService.myFirebaseUid;

  String get _myKey {
    if (_myUid.isNotEmpty) return _myUid;
    return SocketService.maybeSocket?.id ?? '';
  }

  bool _isWild(Map<String, dynamic> card) {
    final color = card['color']?.toString() ?? '';
    return color == 'wild';
  }

  /// Local pre-check for dimming the hand: the server re-validates every
  /// play (turn, ownership, colour/value), so this only decides what looks
  /// playable. Wilds are always playable; anything else must match the
  /// colour in play or the value on top.
  bool _isPlayableCard(Map<String, dynamic> card) {
    final state = _state;
    if (state == null) return false;
    final color = card['color']?.toString() ?? '';
    final value = card['value']?.toString() ?? '';
    if (color == 'wild') return true;
    return color == state.currentColor || value == state.currentValue;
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

  /// Draws one card and ends the turn. The server owns the deck, the
  /// reshuffle and the turn advance; this only asks for it. A stale tap
  /// (not my turn any more) is refused by the server with 'unoError'.
  void _drawAndEndTurn() {
    final state = _state;
    if (state == null || state.status != 'playing') return;
    if (state.currentTurnUid != _myKey) return;
    _uno?.draw();
  }

  /// Plays a card. Wilds ask for a colour first; everything else goes
  /// straight to the server, which validates the turn, the ownership and
  /// the play, deals the draw2 / wild_draw4 penalty and decides the win.
  Future<void> _playCard(Map<String, dynamic> card) async {
    final state = _state;
    if (state == null || state.status != 'playing') return;
    if (state.currentTurnUid != _myKey) return;
    if (!_isPlayableCard(card)) return;

    String? chosenColor;
    if (_isWild(card)) {
      chosenColor = await _chooseColor();
      if (chosenColor == null) return;
    }

    // The turn may have moved while the colour picker was open; the
    // server is the final judge either way.
    final fresh = _state;
    if (fresh == null ||
        fresh.status != 'playing' ||
        fresh.currentTurnUid != _myKey) {
      return;
    }
    _uno?.play((card['id'] ?? '').toString(), chosenColor: chosenColor);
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

  /// Sends a quick reaction to everyone in the room. It is a socket
  /// event now, relayed by the server to the whole room, so it needs no
  /// room write. The server only relays the six emojis the table offers
  /// and takes the name from the server-side seat.
  Future<void> _sendReaction(String emoji) async {
    _showReaction(emoji, _myName);
    WePlayService.record('react');
    _uno?.react(emoji);
  }

  // KIVOO_SNACKBAR: user messages use the shared top banner (AppBanner),
  // never a bottom SnackBar.
  void _toast(String message) {
    if (!mounted || message.trim().isEmpty) return;
    AppBanner.auto(context, message);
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

  /// Rematch: asks the server to drop the game, which sends the room
  /// back to its waiting state so the host can press Start again. Nothing
  /// here starts a game; every player's screen returns to the room lobby
  /// and waits for the host. The requester navigates at once; everyone
  /// else follows on the server's 'unoRematch' broadcast.
  Future<void> _requestRematch() async {
    if (_rematchOpening) return;
    _rematchOpening = true;
    _uno?.rematch();
    _openRoomLobby();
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

  /// Leaves the game screen. Leaving mid-game is a resignation: the
  /// server drops the seat, moves the turn and ends the game when fewer
  /// than two players are left. The socket room itself is left too, so
  /// the lobby seat frees. The rematch path sets _hasLeftRoom, so it
  /// never reaches here.
  Future<void> _leaveRoom() async {
    if (_myKey.isEmpty || _leavingRoom || _hasLeftRoom) return;
    _leavingRoom = true;
    try {
      _uno?.leave();
      try {
        SocketService.socket.emit('leaveRoom', {'roomCode': widget.roomCode});
      } catch (_) {
        // The socket may already be gone; the server's disconnect grace
        // resigns the seat instead.
      }
      _hasLeftRoom = true;
    } finally {
      _leavingRoom = false;
    }
  }

  String _playerName(String key, {required bool isArabic}) {
    if (key == _myKey) return isArabic ? 'أنت' : 'You';
    final player = _state?.playerByKey(key);
    final name = player?.name.trim() ?? '';
    if (name.isNotEmpty) return name;
    final known = _knownNames[key];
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
            // The leave starts here, before dispose runs: the socket emits
            // are already out while the route closes. _leaveRoom is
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
          body: Builder(
            builder: (context) {
              if (_initializing) {
                return const Center(
                  child: CircularProgressIndicator(
                    color: KivooTheme.glassViolet,
                  ),
                );
              }
              final state = _state;
              if (state == null) {
                return _buildRoomFallback(
                  title: isArabic ? 'الغرفة غير جاهزة' : 'Room not ready',
                  message: isArabic
                      ? 'الرجاء الانتظار أو العودة إلى القائمة.'
                      : 'Please wait or return to the menu.',
                  onRetry: _syncUno,
                );
              }

              final status = state.status;
              final winnerUid = state.winnerUid;
              final currentTurnUid = state.currentTurnUid;
              final currentColor = state.currentColor;
              final currentValue = state.currentValue;
              final topCard = state.effectiveTopCard;
              final players =
                  state.players.where((p) => !p.gone).toList();
              for (final p in players) {
                if (p.key.isNotEmpty && p.name.isNotEmpty) {
                  _knownNames[p.key] = p.name;
                }
              }
              final myHand =
                  state.playerByKey(_myKey)?.hand ?? <Map<String, dynamic>>[];
              final opponents =
                  players.where((p) => p.key != _myKey).toList();
              final opponentCount =
                  opponents.fold<int>(0, (a, p) => a + p.cards);
              final opponentName = opponents
                  .map((p) => p.name)
                  .firstWhere(
                    (n) => n.isNotEmpty,
                    orElse: () => isArabic ? 'الخصم' : 'Opponent',
                  );
              final canAct =
                  status == 'playing' && currentTurnUid == _myKey;

              return SafeArea(
                child: UnoTable(
                  isArabic: isArabic,
                  isDarkMode: widget.isDarkMode,
                  myName: _playerName(_myKey, isArabic: isArabic),
                  opponentName: opponentName,
                  opponentCount: opponentCount,
                  myHand: myHand,
                  topColor: topCard['color']?.toString() ?? currentColor,
                  topValue: topCard['value']?.toString() ?? currentValue,
                  currentColor: currentColor,
                  drawCount: state.drawPileCount,
                  canAct: canAct,
                  status: status,
                  winnerName: _playerName(winnerUid, isArabic: isArabic),
                  // No transient "opponent left" phase any more: the server
                  // ends the game as 'abandoned' the moment the room drops
                  // below two players, and the overlay below is the end
                  // state for it.
                  opponentLeft: false,
                  opponentGone: status == 'abandoned',
                  onFindNewOpponent: _findNewOpponent,
                  isPlayable: (card) => _isPlayableCard(card),
                  onPlay: (card) => _playCard(card),
                  onDraw: _drawAndEndTurn,
                  onReaction: (emoji) => _sendReaction(emoji),
                  onRematch: _requestRematch,
                  onLeave: _confirmLeave,
                  reactions: _reactionChoices,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildRoomFallback({
    required String title,
    required String message,
    VoidCallback? onRetry,
  }) {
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
                      onPressed: onRetry ?? () => setState(() {}),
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
