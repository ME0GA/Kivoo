import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../firebase_database_service.dart';
import '../game_invite_service.dart';
import '../socket_service.dart';
import '../tile_match_game_screen.dart';
import 'tile_match_online.dart';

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
  });

  @override
  State<TileMatchLobbyScreen> createState() => _TileMatchLobbyScreenState();
}

class _TileMatchLobbyScreenState extends State<TileMatchLobbyScreen> {
  static const int _maxPlayers = 4;

  TileMatchOnline? _net;
  Timer? _poll;
  List<Map<String, dynamic>> _players = <Map<String, dynamic>>[];
  String _hostId = '';
  String _status = 'lobby';
  bool _ready = false;
  bool _enteredGame = false;
  bool _sendingInvite = false;

  bool get _isArabic => widget.currentLanguage == 'العربية';
  bool get _isHost => _hostId.isEmpty
      ? widget.isHost
      : _hostId == SocketService.socket.id;

  String get _uid =>
      widget.firebaseUid.isNotEmpty
      ? widget.firebaseUid
      : (FirebaseAuth.instance.currentUser?.uid ?? '');

  Color get _background =>
      widget.isDarkMode ? const Color(0xFF090A10) : const Color(0xFFF5F8FB);
  Color get _textColor =>
      widget.isDarkMode ? Colors.white : const Color(0xFF172033);
  Color get _mutedColor =>
      widget.isDarkMode ? Colors.white60 : Colors.black54;

  @override
  void initState() {
    super.initState();
    _hostId = widget.initialHostId;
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
    net.onLobby = _applyLobby;
    net.onStart = _enterGame;
    net.onError = (message) {
      if (!mounted) return;
      if (message == 'no lobby' || message == 'no race') return;
      _toast(message);
    };
    net.attach();
    SocketService.ensureConnected();
    net.lobbyJoin();
    // The start signal is a one-shot event; asking again keeps a player who
    // joined late (or reconnected) from being left behind in the room.
    _poll = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || _enteredGame) return;
      _net?.lobbyJoin();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _net?.detach();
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
    setState(() {
      _players = players;
      _hostId = (data['hostId'] ?? '').toString();
      _status = (data['status'] ?? 'lobby').toString();
      _ready = me.isNotEmpty && me.first['ready'] == true;
    });
    if (_status == 'started') {
      _enterGame(data);
    }
  }

  void _enterGame(Map<String, dynamic> data) {
    if (!mounted || _enteredGame) return;
    _enteredGame = true;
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
    if (_uid.isEmpty) {
      _toast(_isArabic ? 'سجل دخول الأول عشان تبعت دعوات' : 'Sign in to invite friends');
      return;
    }
    final friends = await FirebaseDatabaseService.getFriends(_uid);
    if (!mounted) return;
    if (friends.isEmpty) {
      _toast(
        _isArabic
            ? 'مفيش أصدقاء في القائمة. ضيف صاحبك الأول من تبويب الأصدقاء'
            : 'No friends yet. Add one from the Friends tab first',
      );
      return;
    }
    final myName = await FirebaseDatabaseService.getUsernameForUid(_uid);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? const Color(0xFF151923)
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
                    color: const Color(0xFF8B5CF6),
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
                    ? 'الدعوة هتوصل في رسايل اللعبة بينك وبينه، وأول ما يقبل هيدخل معاكم.'
                    : 'The invite lands in your game messages with them. Once they accept they join the players here.',
                style: TextStyle(color: _mutedColor, fontSize: 12),
              ),
            ),
            const SizedBox(height: 8),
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
                    leading: CircleAvatar(
                      backgroundColor: const Color(
                        0xFF8B5CF6,
                      ).withValues(alpha: 0.2),
                      child: Text(
                        name.isEmpty ? '?' : name[0].toUpperCase(),
                        style: const TextStyle(
                          color: Color(0xFF8B5CF6),
                          fontWeight: FontWeight.bold,
                        ),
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
    return Directionality(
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
                                  ? 'أقل من 4 لاعبين؟ ابعت دعوة لصاحبك وهيدخل مكانه هنا.'
                                  : 'Fewer than 4 players? Invite a friend and they show up here.'),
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
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFF19C5D8).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${_isArabic ? 'كود' : 'Code'} ${widget.roomCode}',
              style: const TextStyle(
                color: Color(0xFF19C5D8),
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
          color: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: const Color(0xFF8B5CF6).withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.grid_view_rounded,
              color: Color(0xFF8B5CF6),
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
                  ? const Color(0xFFE94B4B).withValues(alpha: 0.16)
                  : const Color(0xFF7ED957).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              full
                  ? (_isArabic ? 'مكتملة' : 'Full')
                  : (_isArabic
                        ? '${_maxPlayers - _players.length} أماكن'
                        : '${_maxPlayers - _players.length} left'),
              style: TextStyle(
                color: full ? const Color(0xFFE94B4B) : const Color(0xFF4CAF50),
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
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
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: ready
              ? const Color(0xFF7ED957).withValues(alpha: 0.5)
              : Colors.white.withValues(alpha: widget.isDarkMode ? 0.08 : 0),
        ),
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: const Color(0xFF8B5CF6).withValues(alpha: 0.2),
                child: Text(
                  name.isEmpty ? '?' : name[0].toUpperCase(),
                  style: const TextStyle(
                    color: Color(0xFF8B5CF6),
                    fontWeight: FontWeight.w900,
                  ),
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
                      color: Color(0xFF4A2A10),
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
                        ? const Color(0xFF7ED957)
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
        foregroundColor: const Color(0xFF8B5CF6),
        side: const BorderSide(color: Color(0xFF8B5CF6), width: 1.6),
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
        onPressed: _players.isEmpty ? null : () => _net?.lobbyStart(),
        icon: const Icon(Icons.play_arrow_rounded, size: 24),
        label: Text(
          _isArabic ? 'ابدأ اللعبة' : 'Start the game',
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF7ED957),
          foregroundColor: const Color(0xFF17251A),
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
            : const Color(0xFF8B5CF6),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }
}
