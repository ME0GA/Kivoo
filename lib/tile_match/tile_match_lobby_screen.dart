import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../app_theme.dart';

import '../app_links.dart';
import '../firebase_database_service.dart';
import '../game_invite_service.dart';
import '../socket_service.dart';
import '../weplay.dart';
import '../tile_match_game_screen.dart';
import 'tile_match_online.dart';
import '../profile_photo.dart';

/// The screen players sit on before a Tile Match race starts: who is in,
/// how many places are left, and an invite button for friends while the room
/// is not full. The owner starts the race from here.
class TileMatchLobbyScreen extends StatefulWidget {
  final String roomCode;
  final String roomName;
  final String playerName;
  final bool isHost;
  final String currentLanguage;
  final bool isDarkMode;
  final String firebaseUid;

  /// The room members we already know about, shown until the server answers
  /// so the lobby never flashes an empty grid.
  final List<Map<String, dynamic>> initialPlayers;
  final String initialHostId;

  /// How many seats the leader chose for this game (2 to 8). The server sends
  /// the real number with the lobby state; this is only the first frame.
  final int initialMaxPlayers;

  const TileMatchLobbyScreen({
    super.key,
    required this.roomCode,
    this.roomName = '',
    required this.playerName,
    this.isHost = false,
    this.currentLanguage = 'العربية',
    this.isDarkMode = true,
    this.firebaseUid = '',
    this.initialPlayers = const [],
    this.initialHostId = '',
    this.initialMaxPlayers = 4,
  });

  @override
  State<TileMatchLobbyScreen> createState() => _TileMatchLobbyScreenState();
}

class _TileMatchLobbyScreenState extends State<TileMatchLobbyScreen> {
  int _maxPlayers = 4;

  TileMatchOnline? _net;
  Timer? _poll;
  DateTime _pollStartedAt = DateTime.now();
  List<Map<String, dynamic>> _players = <Map<String, dynamic>>[];
  /// The server's team split: [{id: 'A', players: [ids]}, {id: 'B', ...}].
  /// It is the same on every phone in the room.
  List<Map<String, dynamic>> _teams = <Map<String, dynamic>>[];
  String _hostId = '';
  String _status = 'lobby';
  bool _ready = false;
  bool _enteredGame = false;
  bool _sendingInvite = false;

  /// Set while a start request is waiting for the server to answer, so a
  /// "no lobby" error that is harmless background noise during polling still
  /// surfaces when it answers the leader's own start tap.
  bool _startInFlight = false;
  Timer? _startWatchdog;

  bool get _isArabic => widget.currentLanguage == 'العربية';
  bool get _isHost => _hostId.isEmpty
      ? widget.isHost
      : _hostId == SocketService.socket.id;

  String get _uid =>
      widget.firebaseUid.isNotEmpty
      ? widget.firebaseUid
      : (FirebaseAuth.instance.currentUser?.uid ?? '');

  Color get _background =>
      widget.isDarkMode ? KivooTheme.scaffoldDark : KivooTheme.scaffoldLight;
  Color get _textColor =>
      widget.isDarkMode ? Colors.white : KivooTheme.inkLight;
  Color get _mutedColor =>
      widget.isDarkMode ? Colors.white60 : Colors.black54;

  /// A is cyan and B is orange: the same two colours in the lobby and in the
  /// race, so a player reads their side at a glance.
  Color _teamColor(String id) =>
      id == 'B' ? KivooTheme.orangeAccent : KivooTheme.cyanBright;

  String _teamLabel(String id) => _isArabic
      ? (id == 'B' ? 'فريق ب' : 'فريق أ')
      : (id == 'B' ? 'Team B' : 'Team A');

  String get _myLobbyId => SocketService.socket.id ?? '';

  String get _myTeamId {
    for (final p in _players) {
      if (p['id']?.toString() != _myLobbyId) continue;
      return (p['team'] ?? '').toString();
    }
    return '';
  }

  List<Map<String, dynamic>> _teamPlayers(String id) {
    for (final t in _teams) {
      if ((t['id'] ?? '').toString() != id) continue;
      final ids = (t['players'] is List)
          ? (t['players'] as List).map((e) => e.toString()).toList()
          : <String>[];
      return _players
          .where((p) => ids.contains(p['id']?.toString()))
          .toList();
    }
    return <Map<String, dynamic>>[];
  }

  @override
  void initState() {
    super.initState();
    _hostId = widget.initialHostId;
    _maxPlayers = widget.initialMaxPlayers.clamp(2, 8);
    _players = widget.initialPlayers
        .take(_maxPlayers)
        .map(
          (m) => <String, dynamic>{
            'id': m['id']?.toString() ?? '',
            'name': (m['name'] ?? 'Player').toString(),
            'ready': m['isHost'] == true,
            'isHost': m['isHost'] == true,
          },
        )
        .toList();
    final net = TileMatchOnline(
      roomCode: widget.roomCode,
      socket: SocketService.socket,
    );
    _net = net;
    if (widget.firebaseUid.isNotEmpty) {
      unawaited(
        Presence.setPlaying(
          uid: widget.firebaseUid,
          game: 'Tile Match',
          roomCode: widget.roomCode,
          name: widget.playerName,
        ),
      );
    }
    net.onLobby = _applyLobby;
    // Everyone hears it when someone walks out, and when the host badge moves
    // to the next player in join order, so nobody sits waiting on a ghost.
    net.onNotice = (m) {
      if (!mounted) return;
      final kind = (m['kind'] ?? '').toString();
      final name = (m['name'] ?? '').toString();
      if (name.isEmpty) return;
      if (kind == 'left') {
        _toast(_isArabic ? '$name خرج من الغرفة' : '$name left the room');
      } else if (kind == 'host') {
        _toast(_isArabic ? '$name بقى هو الهوست' : '$name is now the host');
      }
    };
    net.onStart = _enterGame;
    net.onError = (message) {
      if (!mounted) return;
      if (message == 'no lobby' || message == 'no race') {
        if (_startInFlight) {
          _startInFlight = false;
          _toast(
            _isArabic
                ? 'اللوبي اتقفل من عند السيرفر. ارجع للغرفة وافتح اللعبة تاني.'
                : 'The lobby is gone on the server. Go back to the room and open the game again.',
          );
        }
        return;
      }
      if (message == 'only host') {
        _toast(
          _isArabic
              ? 'بس مالك الغرفة يقدر يبدأ اللعبة'
              : 'Only the room owner can start the game',
        );
        return;
      }
      if (message == 'already started') {
        // The race began while we were looking elsewhere: pull the start
        // signal instead of complaining.
        _net?.lobbyJoin();
        return;
      }
      _toast(message);
    };
    net.attach();
    SocketService.ensureConnected();
    net.lobbyJoin();
    // The start signal is a one-shot event; asking again keeps a player who
    // joined late (or reconnected) from being left behind in the room.
    // Chatty by design at first (4 s), then backs off to 10 s after the
    // first minute: a lobby that has sat for a minute is not about to start
    // without a socket event, and the join is re-issued on reconnect anyway.
    _pollStartedAt = DateTime.now();
    _startLobbyPoll(const Duration(seconds: 4));
  }

  void _startLobbyPoll(Duration interval) {
    _poll?.cancel();
    _poll = Timer.periodic(interval, (_) {
      if (!mounted || _enteredGame) return;
      if (interval.inSeconds < 10 &&
          DateTime.now().difference(_pollStartedAt) >
              const Duration(minutes: 1)) {
        _startLobbyPoll(const Duration(seconds: 10));
        return;
      }
      _net?.lobbyJoin();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _startWatchdog?.cancel();
    _net?.detach();
    if (widget.firebaseUid.isNotEmpty) {
      unawaited(Presence.clear(widget.firebaseUid));
    }
    super.dispose();
  }

  void _applyLobby(Map<String, dynamic> data) {
    if (!mounted || _enteredGame) return;
    final players = (data['players'] is List)
        ? (data['players'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : <Map<String, dynamic>>[];
    final me = players.where(
      (p) => p['id']?.toString() == SocketService.socket.id,
    );
    final teams = (data['teams'] is List)
        ? (data['teams'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : <Map<String, dynamic>>[];
    setState(() {
      _players = players;
      _teams = teams;
      _hostId = (data['hostId'] ?? '').toString();
      _status = (data['status'] ?? 'lobby').toString();
      final seats = (data['maxPlayers'] as num?)?.toInt();
      if (seats != null && seats > 0) _maxPlayers = seats.clamp(2, 8);
      _ready = me.isNotEmpty && me.first['ready'] == true;
    });
    if (_status == 'started') {
      _enterGame(data);
    }
  }

  void _enterGame(Map<String, dynamic> data) {
    if (!mounted || _enteredGame) return;
    _enteredGame = true;
    _startInFlight = false;
    _startWatchdog?.cancel();
    _poll?.cancel();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => TileMatchGameScreen(
          roomCode: widget.roomCode,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  void _toggleReady() {
    final next = !_ready;
    setState(() => _ready = next);
    _net?.lobbyReady(ready: next);
  }

  /// The race is built for a full lobby (4 players), so starting short-handed
  /// asks first. Starting anyway stays allowed, which keeps two-player
  /// testing possible.
  Future<void> _confirmStart() async {
    final fullCount = _maxPlayers < 4 ? _maxPlayers : 4;
    if (_players.length >= fullCount) {
      _sendStart();
      return;
    }
    final startAnyway = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_isArabic ? 'لسه ناقص لاعيبة ⚠️' : 'Players missing ⚠️'),
        content: Text(
          _isArabic
              ? 'انتم ${_players.length} بس من $fullCount. اللعبة أحلى بالعدد كامل، بس تقدر تبدأ دلوقتي لو عايز.'
              : 'Only ${_players.length} of $fullCount players are in. The game is best with a full lobby, but you can start now if you want.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_isArabic ? 'استنى شوية' : 'Not yet'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_isArabic ? 'ابدأ برضو 🚀' : 'Start anyway 🚀'),
          ),
        ],
      ),
    );
    if (startAnyway == true && mounted) {
      _sendStart();
    }
  }

  void _sendStart() {
    _startInFlight = true;
    _startWatchdog?.cancel();
    _startWatchdog = Timer(const Duration(seconds: 6), () {
      _startInFlight = false;
    });
    _net?.lobbyStart();
  }

  void _leave() {
    _net?.lobbyLeave();
    _poll?.cancel();
    Navigator.of(context).pop();
  }

  void _toast(String message) {
    if (!mounted || message.trim().isEmpty) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // ------------------------------------------------------------------ invite

  Future<void> _openInviteSheet() async {
    var friends = const <Map<String, dynamic>>[];
    var myName = widget.playerName;
    if (_uid.isNotEmpty) {
      await FirebaseDatabaseService.refreshBlocked(_uid);
      friends = (await FirebaseDatabaseService.getFriends(_uid))
          .where(
            (f) => !FirebaseDatabaseService.isBlocked(
              (f['uid'] ?? f['id'] ?? '').toString(),
            ),
          )
          .toList();
      if (!mounted) return;
      final name = await FirebaseDatabaseService.getUsernameForUid(_uid);
      if (!mounted) return;
      if (name.isNotEmpty) myName = name;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      isScrollControlled: true,
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
              child: Row(
                children: [
                  Icon(
                    Icons.group_add_rounded,
                    color: KivooTheme.violet,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _isArabic ? 'ابعت دعوة لصاحبك' : 'Invite a friend',
                      style: TextStyle(
                        color: _textColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(
                _isArabic
                    ? 'ابعت اللينك على واتساب أو ماسنجر، أو دعوة جوه التطبيق توصل في رسايل اللعبة.'
                    : 'Share the link on WhatsApp or Messenger, or invite a friend inside the app.',
                style: TextStyle(color: _mutedColor, fontSize: 12),
              ),
            ),
            const SizedBox(height: 10),
            _buildShareRow(),
            const SizedBox(height: 4),
            Divider(color: Colors.white.withValues(alpha: 0.08), height: 18),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
              child: Row(
                children: [
                  Icon(Icons.people_alt_rounded, size: 16, color: _mutedColor),
                  const SizedBox(width: 8),
                  Text(
                    _isArabic ? 'أصدقاؤك في التطبيق' : 'Your friends in the app',
                    style: TextStyle(
                      color: _mutedColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            if (friends.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
                child: Text(
                  _isArabic
                      ? 'مفيش أصدقاء في القائمة. ضيف صاحبك من تبويب الأصدقاء، أو ابعت اللينك فوق.'
                      : 'No friends yet. Add one from the Friends tab, or send the link above.',
                  style: TextStyle(color: _mutedColor, fontSize: 12),
                ),
              )
            else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: friends.length,
                itemBuilder: (context, index) {
                  final friend = friends[index];
                  final name = (friend['username'] ?? 'Player').toString();
                  final friendUid =
                      (friend['uid'] ?? friend['id'] ?? '').toString();
                  return ListTile(
                    leading: UserAvatar(
                      uid: friendUid,
                      name: name,
                      size: 40,
                      background: KivooTheme.violet.withValues(alpha: 0.2),
                      textStyle: const TextStyle(
                        color: KivooTheme.violet,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    title: Text(name, style: TextStyle(color: _textColor)),
                    trailing: TextButton(
                      onPressed: () => _sendInvite(
                        friendUid: friendUid,
                        friendName: name,
                        myName: myName.isNotEmpty ? myName : widget.playerName,
                      ),
                      child: Text(_isArabic ? 'دعوة' : 'Invite'),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// WhatsApp / Messenger / Telegram / copy, all carrying the room link.
  Widget _buildShareRow() {
    final text = AppLinks.shareText(
      roomCode: widget.roomCode,
      roomName: widget.roomName,
      arabic: _isArabic,
    );
    final link = AppLinks.roomLink(
      roomCode: widget.roomCode,
      roomName: widget.roomName,
    ).toString();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          _shareChip(
            _isArabic ? 'واتساب' : 'WhatsApp',
            Icons.chat_rounded,
            KivooTheme.whatsappGreen,
            () => _shareTo(AppLinks.whatsapp(text), text),
          ),
          _shareChip(
            _isArabic ? 'ماسنجر' : 'Messenger',
            Icons.messenger_rounded,
            KivooTheme.messengerBlue,
            () => _shareTo(AppLinks.messenger(link), text),
          ),
          _shareChip(
            _isArabic ? 'تليجرام' : 'Telegram',
            Icons.send_rounded,
            KivooTheme.telegramBlue,
            () => _shareTo(AppLinks.telegram(text, link), text),
          ),
          _shareChip(
            _isArabic ? 'نسخ اللينك' : 'Copy link',
            Icons.copy_rounded,
            KivooTheme.violet,
            () async {
              await AppLinks.copy(text);
              _toast(_isArabic ? 'اللينك اتنسخ' : 'Link copied');
            },
          ),
        ],
      ),
    );
  }

  Future<void> _shareTo(Uri uri, String fallbackText) async {
    final opened = await AppLinks.open(uri);
    if (opened || !mounted) return;
    await AppLinks.copy(fallbackText);
    if (!mounted) return;
    _toast(
      _isArabic
          ? 'التطبيق مفتحش، بس اللينك اتنسخ — ابعته لأي حد'
          : 'That app did not open, so the link is copied - send it anywhere',
    );
  }

  Widget _shareChip(
    String label,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    return Material(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: _textColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendInvite({
    required String friendUid,
    required String friendName,
    required String myName,
  }) async {
    if (_sendingInvite || friendUid.isEmpty) return;
    setState(() => _sendingInvite = true);
    try {
      await GameInviteService.sendInvite(
        fromUid: _uid,
        fromName: myName,
        toUid: friendUid,
        toName: friendName,
        roomCode: widget.roomCode,
        roomName: widget.roomName,
        gameType: 'Tile Match',
      );
      _toast(
        _isArabic
            ? 'اتبعتت الدعوة لـ $friendName'
            : 'Invite sent to $friendName',
      );
    } catch (e) {
      _toast(_isArabic ? 'الدعوة مابعتتش: $e' : 'Could not send the invite: $e');
    } finally {
      if (mounted) setState(() => _sendingInvite = false);
    }
  }

  // --------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final full = _players.length >= _maxPlayers;
    // System back must run the same cleanup as the back button: _leave()
    // sends lobbyLeave() before popping (m4).
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildCountCard(full),
                      if (_teams.length == 2 && _players.length >= 2) ...[
                        const SizedBox(height: 12),
                        _buildTeamHud(),
                      ],
                      const SizedBox(height: 16),
                      _buildPlayerGrid(),
                      const SizedBox(height: 16),
                      if (!full) _buildInviteButton(),
                      if (!full) const SizedBox(height: 10),
                      Text(
                        full
                            ? (_isArabic
                                  ? 'الغرفة كاملة. ابدأ اللعبة لما تكونوا جاهزين.'
                                  : 'The lobby is full. Start when everyone is ready.')
                            : (_isArabic
                                  ? 'أقل من $_maxPlayers لاعبين؟ ابعت دعوة لصاحبك وهيدخل مكانه هنا.'
                                  : 'Fewer than $_maxPlayers players? Invite a friend and they show up here.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _mutedColor, fontSize: 12),
                      ),
                      const SizedBox(height: 22),
                      _buildActionButton(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
      child: Row(
        children: [
          IconButton(
            onPressed: _leave,
            icon: const Icon(Icons.arrow_back_rounded),
            color: _textColor,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tile Match',
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  widget.roomName.isEmpty
                      ? (_isArabic ? 'غرفة صوتية' : 'Voice room')
                      : widget.roomName,
                  style: TextStyle(color: _mutedColor, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _isArabic ? 'ابعت اللينك' : 'Share link',
            onPressed: _sendingInvite ? null : _openInviteSheet,
            icon: const Icon(Icons.ios_share_rounded, size: 20),
            color: KivooTheme.cyanBright,
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: KivooTheme.cyanBright.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${_isArabic ? 'كود' : 'Code'} ${widget.roomCode}',
              style: const TextStyle(
                color: KivooTheme.cyanBright,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCountCard(bool full) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: widget.isDarkMode
              ? const <Color>[Color(0xFF241640), Color(0xFF101C33)]
              : const <Color>[Color(0xFFF3E9FF), Color(0xFFE6F8FF)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: KivooTheme.violet.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: KivooTheme.violet.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.grid_view_rounded,
              color: KivooTheme.violet,
              size: 27,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isArabic ? 'عدد اللاعبين' : 'Players',
                  style: TextStyle(color: _mutedColor, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_players.length} / $_maxPlayers',
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: full
                  ? KivooTheme.error.withValues(alpha: 0.16)
                  : KivooTheme.successBright.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              full
                  ? (_isArabic ? 'مكتملة' : 'Full')
                  : (_isArabic
                        ? '${_maxPlayers - _players.length} أماكن'
                        : '${_maxPlayers - _players.length} left'),
              style: TextStyle(
                color: full ? KivooTheme.error : KivooTheme.successMaterial,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Who is on which side before the race starts. The split is the server's,
  /// so both phones show the same two teams, and my own side is the one with
  /// the gold ring around it.
  Widget _buildTeamHud() {
    final myTeam = _myTeamId;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final id in const <String>['A', 'B']) ...[
          if (id == 'B') const SizedBox(width: 10),
          Expanded(child: _buildTeamCard(id, myTeam)),
        ],
      ],
    );
  }

  Widget _buildTeamCard(String id, String myTeam) {
    final color = _teamColor(id);
    final players = _teamPlayers(id);
    final isMine = myTeam.isNotEmpty && id == myTeam;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: widget.isDarkMode ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isMine ? KivooTheme.goldBright : color.withValues(alpha: 0.5),
          width: isMine ? 2 : 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _teamLabel(id),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '${players.length}',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          if (isMine)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _isArabic ? 'فريقك' : 'Your team',
                style: const TextStyle(
                  color: KivooTheme.goldBright,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          const SizedBox(height: 6),
          if (players.isEmpty)
            Text(
              _isArabic ? 'مكان فاضي' : 'Empty seat',
              style: TextStyle(color: _mutedColor, fontSize: 11),
            )
          else
            for (final p in players)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  _playerLine(p),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p['id']?.toString() == _myLobbyId
                        ? _textColor
                        : _mutedColor,
                    fontSize: 12,
                    fontWeight: p['id']?.toString() == _myLobbyId
                        ? FontWeight.w800
                        : FontWeight.w600,
                  ),
                ),
              ),
        ],
      ),
    );
  }

  String _playerLine(Map<String, dynamic> player) {
    final name = (player['name'] ?? 'Player').toString();
    if (player['id']?.toString() != _myLobbyId) return name;
    return _isArabic ? '$name (أنت)' : '$name (you)';
  }

  Widget _buildPlayerGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: List<Widget>.generate(_maxPlayers, (index) {
            final player = index < _players.length ? _players[index] : null;
            return SizedBox(
              width: width,
              child: player == null
                  ? _buildEmptySlot()
                  : _buildPlayerCard(player),
            );
          }),
        );
      },
    );
  }

  Widget _buildPlayerCard(Map<String, dynamic> player) {
    final name = (player['name'] ?? 'Player').toString();
    final isHost = player['isHost'] == true || player['id']?.toString() == _hostId;
    final ready = player['ready'] == true;
    final team = (player['team'] ?? '').toString();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: team.isNotEmpty
              ? _teamColor(team).withValues(alpha: 0.6)
              : (ready
                    ? KivooTheme.successBright.withValues(alpha: 0.5)
                    : Colors.white.withValues(
                        alpha: widget.isDarkMode ? 0.08 : 0,
                      )),
          width: team.isNotEmpty ? 1.6 : 1,
        ),
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              UserAvatar(
                name: name,
                size: 42,
                background: KivooTheme.violet.withValues(alpha: 0.2),
                textStyle: const TextStyle(
                  color: KivooTheme.violet,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (isHost)
                Positioned(
                  left: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFC93C),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.star_rounded,
                      size: 12,
                      color: TileMatchPalette.woodDeep,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isHost
                      ? (_isArabic ? 'المالك' : 'Owner')
                      : ready
                      ? (_isArabic ? 'جاهز' : 'Ready')
                      : (_isArabic ? 'بيستنى' : 'Waiting'),
                  style: TextStyle(
                    color: ready || isHost
                        ? KivooTheme.successBright
                        : _mutedColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptySlot() {
    return Container(
      height: 68,
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _mutedColor.withValues(alpha: 0.35),
          width: 1.4,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_add_alt_1_rounded, color: _mutedColor, size: 22),
            const SizedBox(height: 4),
            Text(
              _isArabic ? 'مكان فاضي' : 'Empty seat',
              style: TextStyle(color: _mutedColor, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInviteButton() {
    return OutlinedButton.icon(
      onPressed: _sendingInvite ? null : _openInviteSheet,
      icon: const Icon(Icons.person_add_alt_1_rounded),
      label: Text(
        _isArabic ? 'ابعت دعوة لصاحب' : 'Invite a friend',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: KivooTheme.violet,
        side: const BorderSide(color: KivooTheme.violet, width: 1.6),
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  Widget _buildActionButton() {
    if (_isHost) {
      return FilledButton.icon(
        onPressed: _players.isEmpty ? null : _confirmStart,
        icon: const Icon(Icons.play_arrow_rounded, size: 24),
        label: Text(
          _isArabic ? 'ابدأ اللعبة' : 'Start the game',
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: KivooTheme.successBright,
          foregroundColor: ChatPalette.bubbleText,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
    }
    return FilledButton.icon(
      onPressed: _toggleReady,
      icon: Icon(
        _ready ? Icons.check_circle_rounded : Icons.hourglass_bottom_rounded,
      ),
      label: Text(
        _ready
            ? (_isArabic ? 'جاهز — استنى المالك يبدأ' : 'Ready — waiting for the owner')
            : (_isArabic ? 'أنا جاهز' : "I'm ready"),
        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: _ready
            ? const Color(0xFF3F8F3A)
            : KivooTheme.violet,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }
}


